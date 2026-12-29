//
//  DesignRotationController.swift
//  Meigan
//
//  Applies free-form rotation to the selected Design Item from any input (the
//  joystick or the edit panel). While rotating, the item follows the requested pose
//  even into a collision and is tinted coral; on release it reverts to the last pose
//  that fit. Rotation pivots about the item's center and keeps its contact height.
//

import ARKit
import Foundation
import RealityKit
import UIKit
import simd

@MainActor
final class DesignRotationController {
    private struct Session {
        let itemID: UUID
        /// Height of the lowest point when the rotation began (the support it rests on).
        let contactY: Float
        var lastValid: DesignItem
        var isBlocked = false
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
    func begin(itemID: UUID) -> Bool {
        if session?.itemID == itemID { return true }
        cancel()
        guard let item = coordinator?.designCoordinatorState.session.item(withID: itemID) else { return false }
        flashWorkItem?.cancel()
        session = Session(itemID: itemID, contactY: item.lowestY, lastValid: item)
        return true
    }

    /// Orientation currently shown, including a blocked one (`nil` when not rotating).
    var currentOrientation: simd_quatf? { rotatingItem?.orientation }

    /// Shows the item at `orientation`; tints it coral if that pose collides.
    func update(to orientation: simd_quatf) {
        guard var current = session, let item = rotatingItem else { return }
        let candidate = item.reoriented(to: orientation, contactY: current.contactY)
        let fits = fits(candidate)
        if fits { current.lastValid = candidate }
        current.isBlocked = !fits
        session = current
        show(candidate, isBlockedTint: !fits)
    }

    /// Ends the rotation; a colliding pose reverts to the last one that fit, with a short coral flash.
    /// - Parameter settlingTilt: also pulls the tilt onto a nearby 15° step, if that pose fits.
    func finish(settlingTilt: Bool = false) {
        guard let ended = session else { return }
        session = nil
        guard ended.isBlocked else {
            show(settlingTilt ? settledItem(from: ended) : nil, isBlockedTint: false)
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
        guard let ended = session else { return }
        session = nil
        if ended.isBlocked {
            commit(ended.lastValid)
        }
        publishStatus()
    }

    /// One panel change: live edits behave like a gesture in progress; a final edit releases it.
    func apply(_ edit: DesignRotationEdit) {
        guard begin(itemID: edit.itemID) else { return }
        update(to: DesignOrientation.quaternion(from: edit.degrees.euler))
        if edit.isFinal { finish() }
    }

    // MARK: - Private

    /// The stored item being rotated, so a size change made meanwhile is kept.
    private var rotatingItem: DesignItem? {
        session.flatMap { coordinator?.designCoordinatorState.session.item(withID: $0.itemID) }
    }

    private func settledItem(from ended: Session) -> DesignItem? {
        let item = ended.lastValid
        let settled = item.reoriented(
            to: DesignOrientation.settledTilt(item.orientation),
            contactY: ended.contactY
        )
        return fits(settled) ? settled : nil
    }

    private func fits(_ item: DesignItem) -> Bool {
        guard let coordinator else { return true }
        let state = coordinator.designCoordinatorState
        let others = state.session.items.filter { $0.id != item.id }
        let volume = DesignPlacementVolume(item: item)
        guard let frame = coordinator.arView?.session.currentFrame else {
            return DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                volume: volume,
                walls: [],
                placedItems: others
            ).isValid
        }
        let column = frame.camera.transform.columns.3
        return state.collisionChecker.checkFit(
            volume: volume,
            in: frame,
            cameraPosition: SIMD3<Float>(column.x, column.y, column.z),
            placedItems: others
        ).isValid
    }

    /// Commits `item` (if given), sets the selection tint, and republishes the panel status.
    private func show(_ item: DesignItem?, isBlockedTint: Bool) {
        if let item { commit(item) }
        flashWorkItem?.cancel()
        let state = coordinator?.designCoordinatorState
        state?.renderer?.setSelectedItems(state?.selectionController.selectedItemIDs ?? [], isBlockedTint: isBlockedTint)
        publishStatus()
    }

    private func commit(_ item: DesignItem) {
        guard let coordinator else { return }
        let state = coordinator.designCoordinatorState
        guard let stored = state.session.item(withID: item.id), stored != item,
              let updated = state.session.update(item)
        else { return }
        state.renderer?.updatePlacedItem(updated)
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
