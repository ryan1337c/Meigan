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
        private(set) var start: DesignRigidBody
        private(set) var pivot: SIMD3<Float>
        /// Height of the lowest point when the rotation began (the support it rests on).
        let contactY: Float
        /// Parts as last shown, which may be a blocked pose.
        var shown: [DesignItem]
        var lastValid: [DesignItem]
        var isBlocked = false
        private(set) var push: DesignRotationPush

        init(_ body: DesignRigidBody) {
            start = body
            pivot = DesignAssemblyGeometry.rotationPivot(of: body)
            contactY = body.lowestY
            shown = body.parts
            lastValid = body.parts
            push = DesignRotationPush(from: body.lead.orientation)
        }

        /// Measures the push from here on, when new input takes over a rotation in progress.
        mutating func restartPush() {
            if let lead = shown.first { push = DesignRotationPush(from: lead.orientation) }
        }

        mutating func addToPush(_ leadOrientation: simd_quatf) {
            push.add(leadOrientation)
        }

        var partIDs: [UUID] { start.parts.map(\.id) }

        /// Measures later steps from `body`, after something else changed the parts.
        mutating func restart(from body: DesignRigidBody) {
            start = body
            pivot = DesignAssemblyGeometry.rotationPivot(of: body)
        }

        func parts(turnedTo leadOrientation: simd_quatf) -> [DesignItem] {
            DesignAssemblyGeometry.rotate(start, toLeadOrientation: leadOrientation, about: pivot, contactY: contactY)
        }
    }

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
    func begin(_ body: DesignRigidBody) -> Bool {
        if session?.partIDs == body.parts.map(\.id) {
            session?.restartPush()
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
        current.addToPush(orientation)
        let candidate = current.parts(turnedTo: orientation)
        let fits = fits(candidate)
        if fits { current.lastValid = candidate }
        current.isBlocked = !fits
        current.shown = candidate
        session = current
        show(candidate, isBlockedTint: !fits)
    }

    /// Ends the rotation; a colliding pose reverts to the last one that fit, with a short coral flash.
    /// - Parameter settlingTilt: also undoes a tilt too small to be meant, or pulls the tilt onto a
    ///   nearby 15° step, if that pose fits.
    func finish(settlingTilt: Bool = false) {
        adoptChangesMadeElsewhere()
        guard let ended = session else { return }
        session = nil
        guard ended.isBlocked else {
            show(settlingTilt ? partsWithoutDrift(from: ended) ?? settledParts(from: ended) : nil, isBlockedTint: false)
            return
        }
        show((settlingTilt ? partsWithoutDrift(from: ended) : nil) ?? ended.lastValid, isBlockedTint: true)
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
              begin(DesignRigidBody(item))
        else { return }
        update(to: DesignOrientation.quaternion(from: edit.degrees.euler))
        if edit.isFinal { finish() }
    }

    // MARK: - Private

    /// The stored parts being rotated, so a size change made meanwhile is kept.
    private var rotatingBody: DesignRigidBody? {
        guard let session, let store = coordinator?.designCoordinatorState.session else { return nil }
        let parts = session.partIDs.compactMap(store.item(withID:))
        guard parts.count == session.partIDs.count else { return nil }
        return DesignRigidBody(parts: parts, leadID: session.start.lead.id)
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

    /// The selection turned as far as it fitted, with the tilt it had before a sideways push. `nil`
    /// if it was tilted on purpose, or if that pose doesn't fit.
    private func partsWithoutDrift(from ended: Session) -> [DesignItem]? {
        guard let undrifted = ended.push.withoutDrift(ended.lastValid[0].orientation) else { return nil }
        let parts = ended.parts(turnedTo: undrifted)
        return fits(parts) ? parts : nil
    }

    /// The selection with its own tilt on nearby 15° steps, or `nil` if that doesn't fit.
    private func settledParts(from ended: Session) -> [DesignItem]? {
        let lead = ended.lastValid[0]
        let settledLead: simd_quatf
        if let level = coordinator?.designCoordinatorState.selectionController.assemblyLevel,
           let part = ended.lastValid.first(where: { $0.id == level.partID }) {
            let correction = level.settledTilt(part.orientation) * part.orientation.inverse
            settledLead = simd_normalize(correction * lead.orientation)
        } else {
            settledLead = DesignOrientation.settledTilt(lead.orientation)
        }
        let settled = ended.parts(turnedTo: settledLead)
        return fits(settled) ? settled : nil
    }

    /// True when every part is clear of everything outside the selection.
    private func fits(_ parts: [DesignItem]) -> Bool {
        guard let coordinator else { return true }
        let fit = coordinator.currentDesignFit(excluding: Set(parts.map(\.id)))
        return parts.allSatisfy(fit.isClear)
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
