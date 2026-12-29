//
//  DesignSelectionController.swift
//  Meigan
//
//  MainActor controller for the selected set of Design Items and tap routing in Design Mode.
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

/// The selected Design Items plus the one that was touched. One ID means single-item behaviour.
nonisolated struct DesignSelection: Equatable, Sendable {
    let touchedItemID: UUID
    /// Always contains `touchedItemID`.
    let itemIDs: Set<UUID>

    init(itemID: UUID) {
        self.init(touchedItemID: itemID, itemIDs: [itemID])
    }

    init(touchedItemID: UUID, itemIDs: Set<UUID>) {
        self.touchedItemID = touchedItemID
        self.itemIDs = itemIDs.union([touchedItemID])
    }

    /// The selected item when exactly one is selected, otherwise `nil`.
    var singleItemID: UUID? {
        itemIDs.count == 1 ? touchedItemID : nil
    }
}

/// Owns which placed Design Items are selected.
@MainActor
final class DesignSelectionController {
    private(set) var selection: DesignSelection? {
        didSet { assemblyContacts = nil }
    }

    /// How the parts of the held assembly touched at the hold, and which holds up which since it
    /// was last rotated; `nil` for one item or no selection.
    private(set) var assemblyContacts: DesignAssemblyContacts?

    /// Every selected item; empty when nothing is selected.
    var selectedItemIDs: Set<UUID> {
        selection?.itemIDs ?? []
    }

    /// The selected item when exactly one is selected. `nil` for several items, so an action
    /// that only handles one item can never apply to just part of the selection.
    var selectedItemID: UUID? {
        selection?.singleItemID
    }

    var isSelected: Bool {
        selection != nil
    }

    func select(_ id: UUID) {
        selection = DesignSelection(itemID: id)
    }

    /// Selects everything connected to `id`, or just `id` if nothing touches it. Membership is
    /// worked out only here and stays fixed until the selection changes.
    @discardableResult
    func selectAssembly(touching id: UUID, in items: [DesignItem]) -> DesignSelection {
        let selected = DesignSelection(
            touchedItemID: id,
            itemIDs: DesignAssemblyConnections.assembly(containing: id, in: items)
        )
        selection = selected
        if selected.singleItemID == nil {
            assemblyContacts = DesignAssemblyContacts(parts: items.filter { selected.itemIDs.contains($0.id) })
        }
        return selected
    }

    /// Call after rotating the held assembly, since that changes which part holds up which.
    func updateAssemblySupport(in items: [DesignItem]) {
        assemblyContacts = assemblyContacts?.updatingSupport(for: items.filter { selectedItemIDs.contains($0.id) })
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
            select(hitItemID)
            return .select(hitItemID)
        }

        if isKeypadOpen {
            return .dismissKeypad
        }

        if isSelected {
            selection = nil
            return .deselect
        }

        return isPanelExpanded ? .collapsePanel : .none
    }

    @discardableResult
    func clearSelection() -> Bool {
        guard isSelected else { return false }
        selection = nil
        return true
    }

    @discardableResult
    func clearIfSelected(_ id: UUID) -> Bool {
        guard selectedItemIDs.contains(id) else { return false }
        selection = nil
        return true
    }
}
