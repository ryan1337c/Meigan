//
//  DesignPinchController.swift
//  Meigan
//
//  Scales the selected Design Item evenly while two fingers pinch, stopping at contact or at a
//  size limit. Every step is measured from the item as it was when the pinch began.
//

import Foundation

@MainActor
final class DesignPinchController {
    private struct Session {
        let start: DesignItem
        /// Factor the item is shown at, which stays behind the fingers once something is in the way.
        var factor = 1.0
    }

    private weak var coordinator: ARSceneView.Coordinator?
    private var session: Session?

    init(coordinator: ARSceneView.Coordinator) {
        self.coordinator = coordinator
    }

    var isPinching: Bool { session != nil }

    /// False unless exactly one item is selected and nothing else is moving it.
    var canBegin: Bool {
        guard !isPinching, let state = coordinator?.designCoordinatorState else { return false }
        return state.manipulationHandler?.isDragging != true
            && state.joystickController?.isTouched != true
            && state.selectionController.selectedItemID != nil
    }

    /// Holding and dragging wait while a pinch runs, or while a second finger may be about to start one.
    func allowsOneFingerGestures(fingersDown: Int) -> Bool {
        !isPinching && fingersDown < 2
    }

    /// Starts scaling the selected item, if `canBegin`.
    @discardableResult
    func begin() -> Bool {
        guard canBegin,
              let state = coordinator?.designCoordinatorState,
              let selectedID = state.selectionController.selectedItemID
        else { return false }
        // A rotation still being typed may be showing a blocked pose; go back to one that fits.
        state.rotationController?.cancel()
        guard let item = state.session.item(withID: selectedID) else { return false }
        session = Session(start: item)
        if state.isKeypadOpen { state.dismissKeypadToken += 1 }
        state.editDimensionsBlocked = false
        state.handledResize = nil
        publishSize()
        return true
    }

    /// - Parameter scale: Finger spread relative to when the pinch began.
    func update(scale: Double) {
        guard var current = session, let coordinator else { return }
        let state = coordinator.designCoordinatorState
        let itemID = current.start.id
        guard state.selectionController.selectedItemID == itemID,
              let shown = state.session.item(withID: itemID)
        else {
            end()
            return
        }
        let scaled = DesignAssemblyGeometry.scale(
            current.start,
            from: current.factor,
            to: scale,
            fit: coordinator.currentDesignFit(excluding: [itemID])
        )
        current.factor = scaled.factor
        session = current
        guard scaled.item != shown, let updated = state.session.update(scaled.item) else { return }
        state.renderer?.updatePlacedItem(updated)
        publishSize()
    }

    /// Ends the pinch. The item keeps the size it reached, which always fits.
    func end() {
        guard isPinching else { return }
        session = nil
        // Also replaces anything entered in the panel meanwhile.
        publishSize()
    }

    /// Makes the panel show the item's real size, and ignores the panel's size until it does.
    private func publishSize() {
        guard let coordinator else { return }
        coordinator.designCoordinatorState.sceneResizeSerial += 1
        coordinator.publishDesignSceneStatus(
            hasValidSurface: coordinator.hasHorizontalDesignSurface,
            isValidPlacement: true
        )
    }
}
