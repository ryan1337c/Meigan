//
//  DesignSession.swift
//  Meigan
//
//  MainActor store for placed Design Items in the current AR session (no RealityKit).
//

import Foundation
import simd

/// Holds the active collection of placed Design Items for Design Mode.
@MainActor
final class DesignSession {
    /// Counts individual parts, so a five-part table uses five. Provisional until frame rate has been
    /// checked on the oldest supported device.
    nonisolated static let defaultMaxCount = 30

    let maxCount: Int
    private(set) var items: [DesignItem] = []

    init(maxCount: Int = DesignSession.defaultMaxCount) {
        self.maxCount = max(1, maxCount)
    }

    var count: Int { items.count }
    var isEmpty: Bool { items.isEmpty }

    var slotsLeft: Int { max(0, maxCount - items.count) }

    func hasRoom(for itemCount: Int) -> Bool {
        itemCount <= slotsLeft
    }

    func item(withID id: UUID) -> DesignItem? {
        items.first { $0.id == id }
    }

    /// Placed items with these IDs, in the order they were placed.
    func items(withIDs ids: Set<UUID>) -> [DesignItem] {
        items.filter { ids.contains($0.id) }
    }

    /// Commits every one of `newItems` as they are, or none if they don't all fit under `maxCount`.
    @discardableResult
    func place(_ newItems: [DesignItem]) -> Bool {
        guard hasRoom(for: newItems.count) else { return false }
        items.append(contentsOf: newItems)
        return true
    }

    /// Replaces a stored item with `item` (matched by `id`), keeping its slot.
    @discardableResult
    func update(_ item: DesignItem) -> DesignItem? {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return nil }
        items[index] = item
        return item
    }

    /// Replaces every stored item in `changed` (matched by `id`), or none of them if any is missing.
    @discardableResult
    func updateAll(_ changed: [DesignItem]) -> Bool {
        let storedIDs = Set(items.map(\.id))
        guard changed.allSatisfy({ storedIDs.contains($0.id) }) else { return false }
        for item in changed {
            update(item)
        }
        return true
    }

    /// Removes a single Design Item by `id`, freeing a slot under `maxCount`.
    @discardableResult
    func remove(id: UUID) -> DesignItem? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        return items.remove(at: index)
    }

    func clear() {
        items.removeAll()
    }
}

/// Why a placement of several parts can't be added: it needs more slots than are left.
nonisolated struct DesignSlotShortage: Equatable, Sendable {
    let needed: Int
    let left: Int

    /// `nil` when there are enough slots.
    init?(needed: Int, left: Int) {
        guard needed > left else { return nil }
        self.needed = needed
        self.left = left
    }

    var message: String { "Needs \(needed) slots, \(left) left" }
}
