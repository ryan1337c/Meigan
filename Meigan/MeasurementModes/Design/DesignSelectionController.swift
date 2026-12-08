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
    /// Empty-scene tap while the panel is expanded and nothing is selected.
    case collapsePanel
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
    /// Empty space with the keypad open dismisses the keypad only (selection and panel stay).
    /// Empty space with the keypad closed deselects if needed and collapses an expanded panel.
    /// Tapping a (different) item selects it and leaves the panel expanded.
    func resolveTap(
        hitItemID: UUID?,
        isKeypadOpen: Bool,
        isPanelExpanded: Bool = false
    ) -> DesignTapAction {
        if let hitItemID {
            guard hitItemID != selectedItemID else { return .none }
            selectedItemID = hitItemID
            return .select(hitItemID)
        }

        if isKeypadOpen {
            return .dismissKeypad
        }

        if selectedItemID != nil {
            selectedItemID = nil
            return .deselect
        }

        return isPanelExpanded ? .collapsePanel : .none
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
