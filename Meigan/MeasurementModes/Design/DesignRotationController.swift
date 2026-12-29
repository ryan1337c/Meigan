//
//  DesignRotationController.swift
//  Meigan
//
//  Applies free-form rotation to the selection from any input (the joystick or the edit
//  panel). A Design Assembly rotates as one rigid body, led by the touched item. While
//  rotating, the selection follows the requested pose even into a collision and is tinted
//  coral; on release every part reverts to the last pose that fit. Rotation pivots about
//  the item's or assembly's center and keeps its contact height.
//

import ARKit
import Foundation
import RealityKit
import UIKit
import simd

@MainActor
final class DesignRotationController {
    private struct Session {
        /// Pose every step is measured from.
        private(set) var start: DesignDragBody
        private(set) var pivot: SIMD3<Float>
        /// Height of the lowest point when the rotation began (the support it rests on).
        let contactY: Float
        /// Parts as last shown, which may be a blocked pose.
        var shown: [DesignItem]
        var lastValid: [DesignItem]
        var isBlocked = false
        /// Whether any step leaned the selection over, rather than only turning it.
        private(set) var hasTilted = false
        private var untiltedLeadOrientation: simd_quatf

        init(_ body: DesignDragBody) {
            start = body
            pivot = DesignAssemblyGeometry.rotationPivot(of: body)
            contactY = body.lowestY
            shown = body.parts
            lastValid = body.parts
            untiltedLeadOrientation = body.lead.orientation
        }

        /// Counts only tilting from here on, when new input takes over a rotation in progress.
        mutating func restartTiltTracking() {
            hasTilted = false
            if let lead = shown.first { untiltedLeadOrientation = lead.orientation }
        }

        mutating func noteTilt(to leadOrientation: simd_quatf) {
            let rotation = leadOrientation * untiltedLeadOrientation.inverse
            let up = simd_act(rotation, SIMD3<Float>(0, 1, 0))
            if simd_length(SIMD2(up.x, up.z)) > DesignRotationController.tiltTolerance { hasTilted = true }
        }

        var partIDs: [UUID] { start.parts.map(\.id) }

        /// Measures later steps from `body`, after something else changed the parts.
        mutating func restart(from body: DesignDragBody) {
            start = body
            pivot = DesignAssemblyGeometry.rotationPivot(of: body)
        }

        func parts(turnedTo leadOrientation: simd_quatf) -> [DesignItem] {
            DesignAssemblyGeometry.rotate(start, toLeadOrientation: leadOrientation, about: pivot, contactY: contactY)
        }
    }

    /// Sine of the lean (about 0.05°) put down to rounding, which builds up over a long turn.
    private static let tiltTolerance: Float = 0.001
    private static let revertFlashDuration: TimeInterval = 0.3

    private weak var coordinator: ARSceneView.Coordinator?
    private var session: Session?
    private var flashWorkItem: DispatchWorkItem?

    init(coordinator: ARSceneView.Coordinator) {
        self.coordinator = coordinator
    }

    var isActive: Bool { session != nil }

    /// True while the live rotated pose collides (drives the panel's "Doesn't fit here").
    var isShowingBlocked: Bool { session?.isBlocked ?? false }

    @discardableResult
    func begin(_ body: DesignDragBody) -> Bool {
        if session?.partIDs == body.parts.map(\.id) {
            session?.restartTiltTracking()
            return true
        }
        cancel()
        flashWorkItem?.cancel()
        session = Session(body)
        return true
    }

    /// Orientation currently shown, including a blocked one (`nil` when not rotating). For an
    /// assembly this is the touched item's.
    var currentOrientation: simd_quatf? { rotatingBody?.lead.orientation }

    /// Shows the selection turned to `orientation`; tints it coral if any part then collides.
    func update(to orientation: simd_quatf) {
        adoptChangesMadeElsewhere()
        guard var current = session, rotatingBody != nil else { return }
        current.noteTilt(to: orientation)
        let candidate = current.parts(turnedTo: orientation)
        let fits = fits(candidate)
        if fits { current.lastValid = candidate }
        current.isBlocked = !fits
        session = current
        show(candidate, isBlockedTint: !fits)
        // Storing can round the parts slightly, which mustn't count as a change made elsewhere.
        if let stored = rotatingBody?.parts { session?.shown = stored }
    }

    /// Ends the rotation; a colliding pose reverts to the last one that fit, with a short coral flash.
    /// - Parameter settlingTilt: also pulls the tilt onto a nearby 15° step, if the selection was
    ///   tilted and that pose fits.
    func finish(settlingTilt: Bool = false) {
        adoptChangesMadeElsewhere()
        guard let ended = session else { return }
        session = nil
        guard ended.isBlocked else {
            show(settlingTilt ? settledParts(from: ended) : nil, isBlockedTint: false)
            return
        }
        show(ended.lastValid, isBlockedTint: true)
        if coordinator?.hapticFeedbackEnabled == true {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        scheduleTintClear()
    }

    /// Abandons the rotation (selection change, delete, mode switch) without leaving a colliding pose.
    func cancel() {
        adoptChangesMadeElsewhere()
        guard let ended = session else { return }
        session = nil
        if ended.isBlocked {
            commit(ended.lastValid)
        }
        updateAssemblySupport()
        publishStatus()
    }

    /// Ends an angle still being typed and closes its keypad. Call before a drag reads the
    /// selection's pose: the rotation remembers where the selection was and would put it back.
    func handOverToDrag() {
        guard isActive else { return }
        if let state = coordinator?.designCoordinatorState, state.isKeypadOpen { state.dismissKeypadToken += 1 }
        finish()
    }

    /// One panel change: live edits behave like a gesture in progress; a final edit releases it.
    func apply(_ edit: DesignRotationEdit) {
        guard let item = coordinator?.designCoordinatorState.session.item(withID: edit.itemID),
              begin(DesignDragBody(item))
        else { return }
        update(to: DesignOrientation.quaternion(from: edit.degrees.euler))
        if edit.isFinal { finish() }
    }

    // MARK: - Private

    /// The stored parts being rotated, so a size change made meanwhile is kept.
    private var rotatingBody: DesignDragBody? {
        guard let session, let store = coordinator?.designCoordinatorState.session else { return nil }
        let parts = session.partIDs.compactMap(store.item(withID:))
        guard parts.count == session.partIDs.count else { return nil }
        return DesignDragBody(parts: parts, leadID: session.start.lead.id)
    }

    /// Measures from the parts as they are now if a size changed since the last step, and carries
    /// the change into the pose to go back to, unless it doesn't fit there.
    private func adoptChangesMadeElsewhere() {
        guard var current = session, let body = rotatingBody, body.parts != current.shown else { return }
        current.restart(from: body)
        current.shown = body.parts
        let changed = current.parts(turnedTo: current.lastValid[0].orientation)
        if fits(changed) { current.lastValid = changed }
        session = current
    }

    /// The selection with its own tilt on nearby 15° steps. `nil` if it was only turned, so an
    /// exact angle survives, or if the settled pose doesn't fit.
    private func settledParts(from ended: Session) -> [DesignItem]? {
        guard ended.hasTilted else { return nil }
        let levelPartID = coordinator?.designCoordinatorState.selectionController.assemblyLevelPartID
        let lead = ended.lastValid[0]
        let level = ended.lastValid.first { $0.id == levelPartID } ?? lead
        let settledLevel = DesignOrientation.settledTilt(level.orientation)
        let settledLead = level.id == lead.id
            ? settledLevel
            : simd_normalize(settledLevel * level.orientation.inverse * lead.orientation)
        let settled = ended.parts(turnedTo: settledLead)
        return fits(settled) ? settled : nil
    }

    /// True when every part is clear of everything outside the selection.
    private func fits(_ parts: [DesignItem]) -> Bool {
        guard let coordinator else { return true }
        let state = coordinator.designCoordinatorState
        let partIDs = Set(parts.map(\.id))
        let others = state.session.items.filter { !partIDs.contains($0.id) }
        let volumes = parts.map(DesignPlacementVolume.init(item:))
        guard let frame = coordinator.arView?.session.currentFrame else {
            return volumes.allSatisfy {
                DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: $0, walls: [], placedItems: others).isValid
            }
        }
        let column = frame.camera.transform.columns.3
        return state.collisionChecker.checkFit(
            volumes: volumes,
            in: frame,
            cameraPosition: SIMD3<Float>(column.x, column.y, column.z),
            placedItems: others
        ).isValid
    }

    /// Commits `parts` (if given), sets the selection tint, and republishes the panel status.
    private func show(_ parts: [DesignItem]?, isBlockedTint: Bool) {
        if let parts { commit(parts) }
        if !isActive { updateAssemblySupport() }
        flashWorkItem?.cancel()
        let state = coordinator?.designCoordinatorState
        state?.renderer?.setSelectedItems(state?.selectionController.selectedItemIDs ?? [], isBlockedTint: isBlockedTint)
        publishStatus()
    }

    private func commit(_ parts: [DesignItem]) {
        guard let state = coordinator?.designCoordinatorState,
              parts.contains(where: { state.session.item(withID: $0.id) != $0 })
        else { return }
        state.applyChanges(to: parts)
    }

    private func updateAssemblySupport() {
        guard let state = coordinator?.designCoordinatorState else { return }
        state.selectionController.updateAssemblySupport(in: state.session.items)
    }

    private func scheduleTintClear() {
        flashWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isActive, let state = self.coordinator?.designCoordinatorState else { return }
            state.renderer?.setSelectedItems(state.selectionController.selectedItemIDs, isBlockedTint: false)
        }
        flashWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.revertFlashDuration, execute: work)
    }

    private func publishStatus() {
        guard let coordinator else { return }
        coordinator.publishDesignSceneStatus(
            hasValidSurface: coordinator.hasHorizontalDesignSurface,
            isValidPlacement: true
        )
    }
}
