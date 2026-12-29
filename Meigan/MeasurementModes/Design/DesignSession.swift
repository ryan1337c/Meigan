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
    var isAtLimit: Bool { items.count >= maxCount }
    var canPlace: Bool { hasRoom(for: 1) }

    var slotsLeft: Int { max(0, maxCount - items.count) }

    func hasRoom(for itemCount: Int) -> Bool {
        itemCount <= slotsLeft
    }

    func item(withID id: UUID) -> DesignItem? {
        items.first { $0.id == id }
    }

    /// Commits a new Design Item at the given pose if below `maxCount`.
    @discardableResult
    func place(
        shape: DesignShape,
        basePosition: SIMD3<Float>,
        yaw: Float,
        planeNormal: SIMD3<Float>
    ) -> DesignItem? {
        place(DesignItem(shape: shape, basePosition: basePosition, yaw: yaw, planeNormal: planeNormal))
    }

    /// Commits `item` as it is if below `maxCount`.
    @discardableResult
    func place(_ item: DesignItem) -> DesignItem? {
        guard canPlace else { return nil }
        items.append(item)
        return item
    }

    /// Commits every one of `newItems` as they are, or none if they don't all fit under `maxCount`.
    @discardableResult
    func place(_ newItems: [DesignItem]) -> Bool {
        guard hasRoom(for: newItems.count) else { return false }
        items.append(contentsOf: newItems)
        return true
    }

    /// Convenience overload committing a box Design Item from validated dimensions.
    @discardableResult
    func place(
        dimensions: DesignDimensions,
        basePosition: SIMD3<Float>,
        yaw: Float,
        planeNormal: SIMD3<Float>
    ) -> DesignItem? {
        place(
            shape: .box(dimensions),
            basePosition: basePosition,
            yaw: yaw,
            planeNormal: planeNormal
        )
    }

    /// Updates an existing Design Item in place, preserving its `id`.
    @discardableResult
    func update(
        id: UUID,
        shape: DesignShape,
        basePosition: SIMD3<Float>,
        orientation: simd_quatf,
        planeNormal: SIMD3<Float>
    ) -> DesignItem? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        let existing = items[index]
        let updated = DesignItem(
            id: existing.id,
            shape: shape,
            basePosition: basePosition,
            orientation: orientation,
            planeNormal: planeNormal
        )
        items[index] = updated
        return updated
    }

    /// Convenience overload updating an existing Design Item as a box from validated dimensions.
    @discardableResult
    func update(
        id: UUID,
        dimensions: DesignDimensions,
        basePosition: SIMD3<Float>,
        orientation: simd_quatf,
        planeNormal: SIMD3<Float>
    ) -> DesignItem? {
        update(
            id: id,
            shape: .box(dimensions),
            basePosition: basePosition,
            orientation: orientation,
            planeNormal: planeNormal
        )
    }

    /// Replaces a stored item with `item` (matched by `id`), keeping its slot.
    @discardableResult
    func update(_ item: DesignItem) -> DesignItem? {
        update(
            id: item.id,
            shape: item.shape,
            basePosition: item.basePosition,
            orientation: item.orientation,
            planeNormal: item.planeNormal
        )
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
