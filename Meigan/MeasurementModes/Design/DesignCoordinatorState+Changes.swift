//
//  DesignCoordinatorState+Changes.swift
//  Meigan
//
//  Applies a change to several placed Design Items at once: every item changes, in the session
//  and on screen, or none does.
//

import Foundation

extension DesignCoordinatorState {
    /// Stores and redraws every item in `changed`, or leaves all of them as they were if any is
    /// no longer placed.
    @discardableResult
    func applyChanges(to changed: [DesignItem]) -> Bool {
        guard session.updateAll(changed) else { return false }
        for item in changed {
            renderer?.updatePlacedItem(item)
        }
        return true
    }
}
