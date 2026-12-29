//
//  DesignCoordinatorState+Changes.swift
//  Meigan
//
//  Reads the selection as one draggable body, and applies a change to several placed Design
//  Items at once: every item changes, in the session and on screen, or none does.
//

import Foundation

extension DesignCoordinatorState {
    /// Everything selected, led by the touched item. `nil` when nothing is selected or a
    /// selected item is no longer placed.
    func selectedDragBody() -> DesignDragBody? {
        guard let selection = selectionController.selection else { return nil }
        let parts = session.items.filter { selection.itemIDs.contains($0.id) }
        guard parts.count == selection.itemIDs.count else { return nil }
        return DesignDragBody(parts: parts, leadID: selection.touchedItemID)
    }

    /// Placed items that can be obstacles or supports for the selection.
    var unselectedItems: [DesignItem] {
        session.items.filter { !selectionController.selectedItemIDs.contains($0.id) }
    }

    /// Stores and redraws every item in `changed`, or leaves all of them as they were if any is
    /// no longer placed.
    @discardableResult
    func applyChanges(to changed: [DesignItem]) -> Bool {
        guard session.updateAll(changed) else { return false }
        for item in changed {
            renderer?.updatePlacedItem(item)
        }
        updateAssemblyLabels()
        return true
    }

    /// Matches the overall labels to the selection. The AR update loop can't be relied on for this,
    /// because it skips labels while a tracking guide or coaching shows.
    func updateAssemblyLabels() {
        renderer?.setAssemblyBounds(selectedAssemblyBounds())
    }
}
