//
//  DesignSelectionController.swift
//  Meigan
//
//  MainActor controller for single-item selection state and tap routing in Design Mode.
//

import Foundation

/// Outcome of tapping the AR scene in Design Mode.
nonisolated enum DesignTapAction: Equatable, Sendable {
    case select(UUID)
    case deselect
    case dismissKeypad
    case none
}

/// Manages single-item selection invariants for placed Design Items.
@MainActor
final class DesignSelectionController {
    private(set) var selectedItemID: UUID?

    var isSelected: Bool {
        selectedItemID != nil
    }

    func select(_ id: UUID) {
        selectedItemID = id
    }

    /// Resolves a tap on a placed item (`hitItemID != nil`) or empty space (`hitItemID == nil`).
    /// When the docked keypad is open, tapping empty space dismisses the keypad without deselecting.
    func resolveTap(hitItemID: UUID?, isKeypadOpen: Bool) -> DesignTapAction {
        if let hitItemID {
            guard hitItemID != selectedItemID else { return .none }
            selectedItemID = hitItemID
            return .select(hitItemID)
        }

        if isKeypadOpen {
            return .dismissKeypad
        }

        guard selectedItemID != nil else { return .none }
        selectedItemID = nil
        return .deselect
    }

    @discardableResult
    func clearSelection() -> Bool {
        guard selectedItemID != nil else { return false }
        selectedItemID = nil
        return true
    }

    @discardableResult
    func clearIfSelected(_ id: UUID) -> Bool {
        guard selectedItemID == id else { return false }
        selectedItemID = nil
        return true
    }
}
