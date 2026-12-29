//
//  DesignManipulationHandler.swift
//  Meigan
//
//  Manages tap and hold selection, one-finger drag and two-finger pinch on `ARView` exclusively
//  while Design Mode is active. Only one of dragging, pinching (`DesignPinchController`) and the
//  joystick (`DesignJoystickController`) runs at a time, and holding waits for all three.
//

import ARKit
import Foundation
import RealityKit
import UIKit
import simd

@MainActor
final class DesignManipulationHandler: NSObject, UIGestureRecognizerDelegate {
    private weak var coordinator: ARSceneView.Coordinator?
    private weak var arView: ARView?

    private static let holdDuration: TimeInterval = 0.5

    private var tapRecognizer: UITapGestureRecognizer?
    private var holdRecognizer: UILongPressGestureRecognizer?
    private var panRecognizer: UIPanGestureRecognizer?
    private var pinchRecognizer: UIPinchGestureRecognizer?

    private(set) var isDragging = false
    private var isRotating: Bool {
        coordinator?.designCoordinatorState.joystickController?.isRotating ?? false
    }
    var pinchController: DesignPinchController? {
        coordinator?.designCoordinatorState.pinchController
    }
    private var allowsOneFingerGestures: Bool {
        pinchController?.allowsOneFingerGestures(fingersDown: pinchRecognizer?.numberOfTouches ?? 0) ?? true
    }
    private var dragEngine = DesignDragEngine()

    private var blockedTintRevertWorkItem: DispatchWorkItem?
    private var lastBlockedHapticTime: TimeInterval = 0
    private static let blockedTintDuration: TimeInterval = 0.3
    private static let blockedHapticCooldown: TimeInterval = 0.25

    init(coordinator: ARSceneView.Coordinator, arView: ARView) {
        self.coordinator = coordinator
        self.arView = arView
        super.init()
        installGestures(on: arView)
    }

    func cancelActiveManipulation() {
        isDragging = false
        pinchController?.end()
        coordinator?.designCoordinatorState.rotationController?.cancel()
        clearBlockedTintImmediately()
    }

    private func installGestures(on arView: ARView) {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = self

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = false
        pan.delegate = self

        let hold = UILongPressGestureRecognizer(target: self, action: #selector(handleHold(_:)))
        hold.minimumPressDuration = Self.holdDuration
        hold.cancelsTouchesInView = false
        hold.delegate = self

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinch.cancelsTouchesInView = false
        pinch.delegate = self

        arView.addGestureRecognizer(tap)
        arView.addGestureRecognizer(hold)
        arView.addGestureRecognizer(pan)
        arView.addGestureRecognizer(pinch)

        self.tapRecognizer = tap
        self.holdRecognizer = hold
        self.panRecognizer = pan
        self.pinchRecognizer = pinch
    }

    // MARK: - UIGestureRecognizerDelegate

    /// Fingers landing during a drag are left out, so they can't move, end or replace it.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !isDragging
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let coordinator, coordinator.isDesignMode, let arView else { return false }
        let state = coordinator.designCoordinatorState
        let renderer = state.renderer

        if gestureRecognizer === tapRecognizer {
            return true
        }

        if gestureRecognizer === holdRecognizer {
            guard !isDragging, !isRotating, allowsOneFingerGestures, gestureRecognizer.numberOfTouches == 1 else { return false }
            return DesignManipulationRaycaster.placedItemID(
                at: gestureRecognizer.location(in: arView),
                in: arView,
                renderer: renderer
            ) != nil
        }

        if gestureRecognizer === panRecognizer {
            return !isRotating && allowsOneFingerGestures && grabbedPartHit(in: arView, state: state) != nil
        }

        if gestureRecognizer === pinchRecognizer {
            return pinchController?.canBegin ?? false
        }

        return false
    }

    /// The hold only selects, so it must not block what follows it: the same finger can slide on
    /// into a drag. It does replace the tap, which would narrow the new selection to one item.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer === holdRecognizer && otherGestureRecognizer !== tapRecognizer
    }

    // MARK: - Tap selection

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended,
              let coordinator, coordinator.isDesignMode,
              let arView
        else { return }

        let hitID = DesignManipulationRaycaster.placedItemID(
            at: recognizer.location(in: arView),
            in: arView,
            renderer: coordinator.designCoordinatorState.renderer
        )
        coordinator.handleDesignSceneTap(hitItemID: hitID)
    }

    // MARK: - Hold selection

    @objc private func handleHold(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began,
              let coordinator, coordinator.isDesignMode,
              let arView,
              let hitID = DesignManipulationRaycaster.placedItemID(
                at: recognizer.location(in: arView),
                in: arView,
                renderer: coordinator.designCoordinatorState.renderer
              )
        else { return }
        coordinator.handleDesignSceneHold(hitItemID: hitID)
    }

    // MARK: - One-finger drag

    /// Takes over the selection for a drag, ending an angle still being set. `nil` if the joystick
    /// is rotating it or nothing is selected.
    func startDragging() -> DesignRigidBody? {
        guard !isRotating, let state = coordinator?.designCoordinatorState else { return nil }
        state.rotationController?.handOverToDrag()
        guard let body = state.selectedBody() else { return nil }
        isDragging = true
        return body
    }

    func stopDragging() {
        isDragging = false
        scheduleBlockedTintRevert()
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        guard let coordinator, coordinator.isDesignMode,
              let arView
        else { return }
        let state = coordinator.designCoordinatorState

        switch recognizer.state {
        case .began:
            guard let body = startDragging() else { return }
            let others = state.unselectedItems
            let frame = arView.session.currentFrame
            let supports = worldSupports(
                others: others,
                footprint: body.supportFootprint,
                probeY: body.lowestY,
                in: arView,
                frame: frame
            )
            let inferred = DesignSupportResolver.inferredSupportID(
                movingFootprint: body.supportFootprint,
                baseY: body.lowestY,
                supports: supports
            )
            let planeY = DesignDragEngine.supportHeight(for: body, supportID: inferred, supports: supports)
            let location = recognizer.location(in: arView)
            let grabPoint = grabbedPartHit(in: arView, state: state)?.position
            let hit = grabPoint == nil
                ? DesignManipulationRaycaster.intersection(
                    at: location,
                    in: arView,
                    planeY: planeY
                )
                : nil
            let camPos = cameraPosition(in: frame)
            let walls = PlaneDesignCollisionChecker.extractVerticalWalls(
                from: frame?.anchors ?? [],
                cameraPosition: camPos
            )
            #if DEBUG
            DesignWallDiagnostics.logDragStart(anchors: frame?.anchors ?? [], cameraPosition: camPos)
            #endif
            let started = dragEngine.begin(
                body: body,
                grabPoint: grabPoint,
                planeHit: hit,
                worldSupports: supports,
                walls: walls,
                otherItems: others,
                isFullyValid: { volume, placed in
                    state.collisionChecker.checkFit(
                        volume: volume,
                        walls: walls,
                        placedItems: placed,
                        meshFrame: frame,
                        cameraPosition: camPos
                    ).isValid
                }
            )
            if started != body {
                let result = DesignManipulationSolver.acceptedCommit(
                    proposed: DesignDragStepResult(
                        basePosition: started.basePosition,
                        planeNormal: started.planeNormal,
                        wasBlocked: true
                    ),
                    current: body,
                    walls: walls,
                    otherItems: others,
                    isFullyValid: { volume in
                        state.collisionChecker.checkFit(
                            volume: volume,
                            walls: walls,
                            placedItems: others,
                            meshFrame: frame,
                            cameraPosition: camPos
                        ).isValid
                    }
                )
                commit(result, for: body, state: state)
                #if DEBUG
                DesignWallDiagnostics.logPenetrationIfNeeded(
                    volume: Self.deepestInWall(body, movedTo: result, walls: walls),
                    walls: walls
                )
                #endif
            }

        case .changed:
            guard isDragging, !isRotating,
                  let body = state.selectedBody(),
                  let frame = arView.session.currentFrame
            else { return }
            continueDrag(body: body, at: recognizer.location(in: arView), in: arView, frame: frame, state: state)

        case .ended, .cancelled, .failed:
            stopDragging()
            #if DEBUG
            DesignWallDiagnostics.logDragEnded()
            #endif

        default:
            break
        }
    }

    private func continueDrag(
        body: DesignRigidBody,
        at point: CGPoint,
        in arView: ARView,
        frame: ARFrame,
        state: DesignCoordinatorState
    ) {
        let dragPlaneY = dragEngine.activeGrabPlaneY(fallback: body.lowestY)
        guard let coordinator,
              let planeHit = DesignManipulationRaycaster.intersection(
                at: point,
                in: arView,
                planeY: dragPlaneY
              ) ?? DesignManipulationRaycaster.intersection(
                at: point,
                in: arView,
                planeY: body.lowestY
              )
        else { return }

        let targetXZ = SIMD2<Float>(
            planeHit.x + dragEngine.grabOffsetXZ.x,
            planeHit.z + dragEngine.grabOffsetXZ.y
        )
        let target = dragTarget(through: point, in: arView, fallbackXZ: targetXZ)
        let others = state.unselectedItems
        let supports = worldSupports(
            others: others,
            footprint: body.supportFootprint(at: targetXZ),
            probeY: body.lowestY,
            in: arView,
            frame: frame
        )
        let camPos = cameraPosition(in: frame)
        let walls = PlaneDesignCollisionChecker.extractVerticalWalls(from: frame.anchors, cameraPosition: camPos)

        let memo = DesignFitMemo()
        let isFullyValid: (DesignPlacementVolume, [DesignItem]) -> Bool = { volume, placed in
            memo.isFullyValid(volume, placed) {
                state.collisionChecker.checkFit(
                    volume: volume,
                    walls: walls,
                    placedItems: placed,
                    meshFrame: frame,
                    cameraPosition: camPos
                ).isValid
            }
        }
        let supportBefore = dragEngine.supportID
        let result = dragEngine.step(
            body: body,
            target: target,
            worldSupports: supports,
            walls: walls,
            otherItems: others,
            isRoughlyValid: { volume, placed in
                memo.isRoughlyValid(volume, placed) {
                    DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                        volume: volume,
                        walls: walls,
                        placedItems: placed
                    ).isValid
                }
            },
            isFullyValid: isFullyValid
        )
        if dragEngine.supportID != supportBefore { memo.invalidate() }
        let guarded = DesignManipulationSolver.acceptedCommit(
            proposed: result,
            current: body,
            walls: walls,
            otherItems: others,
            isFullyValid: { isFullyValid($0, others) }
        )
        commit(guarded, for: body, state: state)
        #if DEBUG
        let proposed = Self.deepestInWall(body, movedTo: result, walls: walls)
        let committed = Self.deepestInWall(body, movedTo: guarded, walls: walls)
        DesignWallDiagnostics.logDragStep(candidate: proposed, walls: walls, wasBlocked: result.wasBlocked || guarded.wasBlocked)
        DesignWallDiagnostics.logPenetrationIfNeeded(volume: committed, walls: walls)
        #endif
    }

    #if DEBUG
    /// The part worth logging: the one deepest inside a wall, or the lead when all are clear.
    private static func deepestInWall(
        _ body: DesignRigidBody,
        movedTo result: DesignDragStepResult,
        walls: [DesignWallPlane]
    ) -> DesignPlacementVolume {
        let moved = body.moved(to: result.basePosition, planeNormal: result.planeNormal)
        var deepest = (volume: DesignPlacementVolume(item: moved.lead), depth: Float(0))
        for volume in moved.volumes {
            let depth = DesignWallCollision.penetrationDepth(volume: volume, walls: walls, placedItems: [])
            if depth > deepest.depth { deepest = (volume, depth) }
        }
        return deepest.volume
    }
    #endif

    /// The selected part under the panning finger. While the finger is still down from a hold,
    /// where it was held also counts: it may have slid off a thin leg before the pan begins.
    private func grabbedPartHit(
        in arView: ARView,
        state: DesignCoordinatorState
    ) -> (id: UUID, position: SIMD3<Float>)? {
        guard let panRecognizer else { return nil }
        let location = panRecognizer.location(in: arView)
        var points = [location]
        if holdRecognizer?.state == .began || holdRecognizer?.state == .changed {
            let slid = panRecognizer.translation(in: arView)
            points.append(CGPoint(x: location.x - slid.x, y: location.y - slid.y))
        }
        for point in points {
            if let hit = DesignManipulationRaycaster.placedItemHit(at: point, in: arView, renderer: state.renderer),
               state.selectionController.selectedItemIDs.contains(hit.id) {
                return hit
            }
        }
        return nil
    }

    /// Finger ray + grab offset, so each support height gets its own under-the-finger target.
    private func dragTarget(through point: CGPoint, in arView: ARView, fallbackXZ: SIMD2<Float>) -> DesignDragTarget {
        guard let ray = arView.ray(through: point) else { return DesignDragTarget(fixedXZ: fallbackXZ) }
        return DesignDragTarget(
            rayOrigin: ray.origin,
            rayDirection: ray.direction,
            grabOffsetXZ: dragEngine.grabOffsetXZ,
            fallbackXZ: fallbackXZ
        )
    }

    private func cameraPosition(in frame: ARFrame?) -> SIMD3<Float> {
        guard let frame else { return .zero }
        let column = frame.camera.transform.columns.3
        return SIMD3<Float>(column.x, column.y, column.z)
    }

    private func worldSupports(
        others: [DesignItem],
        footprint: DesignContactFootprint,
        probeY: Float,
        in arView: ARView,
        frame: ARFrame?
    ) -> [DesignSupportSurface] {
        let anchors = frame?.anchors ?? []
        let planeCandidates = DesignManipulationRaycaster.planeSnapCandidates(from: anchors)
        let planes = DesignManipulationRaycaster.horizontalPlaneSupports(from: anchors, atXZ: footprint.centroid)
        let mesh = DesignManipulationRaycaster.meshSupports(
            in: arView,
            under: footprint,
            probeY: probeY,
            ignoring: planeCandidates
        )
        let items = others.flatMap(DesignSupportSurface.itemSupports)
        return planes + mesh + items
    }

    // MARK: - Commit & contact feedback

    private func commit(
        _ result: DesignDragStepResult,
        for body: DesignRigidBody,
        state: DesignCoordinatorState
    ) {
        if result.basePosition != body.basePosition || result.planeNormal != body.planeNormal {
            state.applyChanges(to: body.moved(to: result.basePosition, planeNormal: result.planeNormal).parts)
        }
        if result.wasBlocked {
            triggerBlockedFeedback(for: Set(body.parts.map(\.id)))
        } else {
            clearBlockedTintImmediately()
        }
    }

    private func triggerBlockedFeedback(for itemIDs: Set<UUID>) {
        blockedTintRevertWorkItem?.cancel()
        coordinator?.designCoordinatorState.renderer?.setSelectedItems(itemIDs, isBlockedTint: true)

        let now = CACurrentMediaTime()
        if (now - lastBlockedHapticTime) >= Self.blockedHapticCooldown {
            lastBlockedHapticTime = now
            if coordinator?.hapticFeedbackEnabled == true {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }

        scheduleBlockedTintRevert()
    }

    private func scheduleBlockedTintRevert() {
        blockedTintRevertWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self,
                  let state = self.coordinator?.designCoordinatorState
            else { return }
            state.renderer?.setSelectedItems(state.selectionController.selectedItemIDs, isBlockedTint: false)
        }
        blockedTintRevertWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.blockedTintDuration, execute: work)
    }

    private func clearBlockedTintImmediately() {
        blockedTintRevertWorkItem?.cancel()
        blockedTintRevertWorkItem = nil
        if let state = coordinator?.designCoordinatorState {
            state.renderer?.setSelectedItems(state.selectionController.selectedItemIDs, isBlockedTint: false)
        }
    }
}
