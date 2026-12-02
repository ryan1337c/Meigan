//
//  DesignManipulationHandler.swift
//  Meigan
//
//  Manages tap selection, one-finger drag, and two-finger vertical-axis twist on
//  `ARView` exclusively while Design Mode is active.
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

    private var tapRecognizer: UITapGestureRecognizer?
    private var panRecognizer: UIPanGestureRecognizer?
    private var rotationRecognizer: UIRotationGestureRecognizer?

    private var isDragging = false
    private var isRotating = false
    private var dragEngine = DesignDragEngine()
    private var rotationStartYaw: Float = 0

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
        isRotating = false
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

        let rotation = UIRotationGestureRecognizer(target: self, action: #selector(handleRotation(_:)))
        rotation.cancelsTouchesInView = false
        rotation.delegate = self

        arView.addGestureRecognizer(tap)
        arView.addGestureRecognizer(pan)
        arView.addGestureRecognizer(rotation)

        self.tapRecognizer = tap
        self.panRecognizer = pan
        self.rotationRecognizer = rotation
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let coordinator, coordinator.isDesignMode, let arView else { return false }
        let state = coordinator.designCoordinatorState
        let renderer = state.renderer

        if gestureRecognizer === tapRecognizer {
            return true
        }

        if gestureRecognizer === panRecognizer {
            guard !isRotating,
                  let selectedID = state.selectionController.selectedItemID
            else { return false }
            return DesignManipulationRaycaster.placedItemID(
                at: gestureRecognizer.location(in: arView),
                in: arView,
                renderer: renderer
            ) == selectedID
        }

        if gestureRecognizer === rotationRecognizer {
            return DesignTwistPolicy.canBegin(
                hasSelection: state.selectionController.selectedItemID != nil,
                isDragging: isDragging
            )
        }

        return false
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        false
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

    // MARK: - One-finger drag

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        guard let coordinator, coordinator.isDesignMode,
              let arView
        else { return }
        let state = coordinator.designCoordinatorState

        switch recognizer.state {
        case .began:
            guard !isRotating,
                  let selectedID = state.selectionController.selectedItemID,
                  let item = state.session.item(withID: selectedID)
            else { return }
            isDragging = true
            let others = state.session.items.filter { $0.id != item.id }
            let frame = arView.session.currentFrame
            let supports = worldSupports(
                for: item,
                others: others,
                footprint: item.shape.footprint(at: item.pose),
                in: arView,
                frame: frame
            )
            let inferred = DesignSupportResolver.inferredSupportID(
                movingFootprint: item.shape.footprint(at: item.pose),
                baseY: item.basePosition.y,
                supports: supports
            )
            let planeY = DesignDragEngine.supportHeight(for: item, supportID: inferred, supports: supports)
            let hit = DesignManipulationRaycaster.intersection(
                at: recognizer.location(in: arView),
                in: arView,
                planeY: planeY
            )
            let camPos = cameraPosition(in: frame)
            let walls = PlaneDesignCollisionChecker.extractVerticalWalls(
                from: frame?.anchors ?? [],
                cameraPosition: camPos
            )
            #if DEBUG
            DesignWallDiagnostics.logDragStart(anchors: frame?.anchors ?? [], cameraPosition: camPos)
            #endif
            let started = dragEngine.begin(
                item: item,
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
            if started.basePosition != item.basePosition || started.planeNormal != item.planeNormal {
                let result = DesignManipulationSolver.acceptedCommit(
                    proposed: DesignDragStepResult(
                        basePosition: started.basePosition,
                        planeNormal: started.planeNormal,
                        wasBlocked: true
                    ),
                    current: item,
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
                commit(result, for: item, state: state, measurementUnitRaw: coordinator.measurementUnitRaw)
                #if DEBUG
                DesignWallDiagnostics.logPenetrationIfNeeded(
                    volume: DesignPlacementVolume(
                        basePosition: result.basePosition,
                        yaw: item.yaw,
                        dimensions: item.dimensions
                    ),
                    walls: walls
                )
                #endif
            }

        case .changed:
            guard isDragging, !isRotating,
                  let selectedID = state.selectionController.selectedItemID,
                  let item = state.session.item(withID: selectedID),
                  let frame = arView.session.currentFrame
            else { return }
            continueDrag(item: item, at: recognizer.location(in: arView), in: arView, frame: frame, state: state)

        case .ended, .cancelled, .failed:
            isDragging = false
            scheduleBlockedTintRevert()
            #if DEBUG
            DesignWallDiagnostics.logDragEnded()
            #endif

        default:
            break
        }
    }

    private func continueDrag(
        item: DesignItem,
        at point: CGPoint,
        in arView: ARView,
        frame: ARFrame,
        state: DesignCoordinatorState
    ) {
        guard let coordinator,
              let planeHit = DesignManipulationRaycaster.intersection(
                at: point,
                in: arView,
                planeY: item.basePosition.y
              )
        else { return }

        let targetXZ = SIMD2<Float>(
            planeHit.x + dragEngine.grabOffsetXZ.x,
            planeHit.z + dragEngine.grabOffsetXZ.y
        )
        let others = state.session.items.filter { $0.id != item.id }
        let movingFootprint = item.shape.footprint(at: item.pose).movedToCenter(targetXZ)
        let supports = worldSupports(
            for: item,
            others: others,
            footprint: movingFootprint,
            in: arView,
            frame: frame
        )
        let camPos = cameraPosition(in: frame)
        let walls = PlaneDesignCollisionChecker.extractVerticalWalls(from: frame.anchors, cameraPosition: camPos)

        let result = dragEngine.step(
            item: item,
            targetXZ: targetXZ,
            worldSupports: supports,
            walls: walls,
            otherItems: others,
            isRoughlyValid: { volume, placed in
                DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                    volume: volume,
                    walls: walls,
                    placedItems: placed
                ).isValid
            },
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
        let guarded = DesignManipulationSolver.acceptedCommit(
            proposed: result,
            current: item,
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
        commit(guarded, for: item, state: state, measurementUnitRaw: coordinator.measurementUnitRaw)
        #if DEBUG
        let proposed = DesignPlacementVolume(
            basePosition: result.basePosition,
            yaw: item.yaw,
            dimensions: item.dimensions
        )
        let committed = DesignPlacementVolume(
            basePosition: guarded.basePosition,
            yaw: item.yaw,
            dimensions: item.dimensions
        )
        DesignWallDiagnostics.logDragStep(candidate: proposed, walls: walls, wasBlocked: result.wasBlocked || guarded.wasBlocked)
        DesignWallDiagnostics.logPenetrationIfNeeded(volume: committed, walls: walls)
        #endif
    }

    private func cameraPosition(in frame: ARFrame?) -> SIMD3<Float> {
        guard let frame else { return .zero }
        let column = frame.camera.transform.columns.3
        return SIMD3<Float>(column.x, column.y, column.z)
    }

    private func worldSupports(
        for item: DesignItem,
        others: [DesignItem],
        footprint: DesignXZPolygon,
        in arView: ARView,
        frame: ARFrame?
    ) -> [DesignSupportSurface] {
        let anchors = frame?.anchors ?? []
        let planeCandidates = DesignManipulationRaycaster.planeSnapCandidates(from: anchors)
        let planes = DesignManipulationRaycaster.horizontalPlaneSupports(from: anchors, atXZ: footprint.centroid)
        let mesh = DesignManipulationRaycaster.meshSupports(
            in: arView,
            under: footprint,
            probeY: item.basePosition.y,
            ignoring: planeCandidates
        )
        let items = others.flatMap(DesignSupportSurface.itemSupports)
        return planes + mesh + items
    }

    // MARK: - Two-finger vertical-axis twist

    @objc private func handleRotation(_ recognizer: UIRotationGestureRecognizer) {
        guard let coordinator, coordinator.isDesignMode,
              let arView
        else { return }
        let state = coordinator.designCoordinatorState

        switch recognizer.state {
        case .began:
            // A drag in progress must not be cancelled or converted into a twist.
            guard !isDragging,
                  let selectedID = state.selectionController.selectedItemID,
                  let item = state.session.item(withID: selectedID)
            else { return }
            isRotating = true
            rotationStartYaw = item.yaw

        case .changed:
            guard isRotating,
                  let selectedID = state.selectionController.selectedItemID,
                  let item = state.session.item(withID: selectedID),
                  let frame = arView.session.currentFrame
            else { return }

            let candidateYaw = DesignTwistPolicy.targetYaw(
                startYaw: rotationStartYaw,
                gestureRotation: Float(recognizer.rotation)
            )
            let camPos = cameraPosition(in: frame)
            let walls = PlaneDesignCollisionChecker.extractVerticalWalls(from: frame.anchors, cameraPosition: camPos)
            let otherItems = state.session.items.filter { $0.id != selectedID }

            let result = DesignManipulationSolver.resolveTwistStep(
                item: item,
                candidateYaw: candidateYaw
            ) { candidate in
                state.collisionChecker.checkFit(
                    volume: candidate,
                    walls: walls,
                    placedItems: otherItems,
                    meshFrame: frame,
                    cameraPosition: camPos
                ).isValid
            }

            if abs(result.yaw - item.yaw) > 1e-5,
               let updated = state.session.update(
                    id: item.id,
                    dimensions: item.dimensions,
                    basePosition: item.basePosition,
                    yaw: result.yaw,
                    planeNormal: item.planeNormal
               ) {
                let unit = MeasurementUnit.from(storage: coordinator.measurementUnitRaw)
                state.renderer?.updatePlacedItem(updated, unit: unit)
            }
            if result.wasBlocked {
                // Rebase from the landed yaw so the remainder of the gesture keeps the gain
                // and does not retry a blocked angle as one skipped jump.
                rotationStartYaw = result.yaw
                recognizer.rotation = 0
                triggerBlockedFeedback(for: selectedID)
            } else {
                clearBlockedTintImmediately()
            }

        case .ended, .cancelled, .failed:
            isRotating = false
            scheduleBlockedTintRevert()

        default:
            break
        }
    }

    // MARK: - Commit & contact feedback

    private func commit(
        _ result: DesignDragStepResult,
        for item: DesignItem,
        state: DesignCoordinatorState,
        measurementUnitRaw: String
    ) {
        if result.basePosition != item.basePosition || result.planeNormal != item.planeNormal {
            if let updated = state.session.update(
                id: item.id,
                dimensions: item.dimensions,
                basePosition: result.basePosition,
                yaw: item.yaw,
                planeNormal: result.planeNormal
            ) {
                let unit = MeasurementUnit.from(storage: measurementUnitRaw)
                state.renderer?.updatePlacedItem(updated, unit: unit)
            }
        }
        if result.wasBlocked {
            triggerBlockedFeedback(for: item.id)
        } else {
            clearBlockedTintImmediately()
        }
    }

    private func triggerBlockedFeedback(for itemID: UUID) {
        blockedTintRevertWorkItem?.cancel()
        coordinator?.designCoordinatorState.renderer?.setSelectedItem(id: itemID, isBlockedTint: true)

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
            state.renderer?.setSelectedItem(id: state.selectionController.selectedItemID, isBlockedTint: false)
        }
        blockedTintRevertWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.blockedTintDuration, execute: work)
    }

    private func clearBlockedTintImmediately() {
        blockedTintRevertWorkItem?.cancel()
        blockedTintRevertWorkItem = nil
        if let state = coordinator?.designCoordinatorState {
            state.renderer?.setSelectedItem(id: state.selectionController.selectedItemID, isBlockedTint: false)
        }
    }
}
