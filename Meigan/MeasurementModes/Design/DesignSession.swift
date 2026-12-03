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
    nonisolated static let defaultMaxCount = 10

    let maxCount: Int
    private(set) var items: [DesignItem] = []

    init(maxCount: Int = DesignSession.defaultMaxCount) {
        self.maxCount = max(1, maxCount)
    }

    var count: Int { items.count }
    var isEmpty: Bool { items.isEmpty }
    var isAtLimit: Bool { items.count >= maxCount }
    var canPlace: Bool { !isAtLimit }

    func item(withID id: UUID) -> DesignItem? {
        items.first { $0.id == id }
    }

    /// Commits a new Design Item at the given pose if below `maxCount`.
    @discardableResult
    func place(
        kind: DesignItemKind = .box,
        dimensions: DesignDimensions,
        basePosition: SIMD3<Float>,
        yaw: Float,
        planeNormal: SIMD3<Float>
    ) -> DesignItem? {
        guard canPlace else { return nil }
        let item = DesignItem(
            kind: kind,
            dimensions: dimensions,
            basePosition: basePosition,
            yaw: yaw,
            planeNormal: planeNormal
        )
        items.append(item)
        return item
    }

    /// Updates an existing Design Item in place, preserving its `id` and `kind`.
    @discardableResult
    func update(
        id: UUID,
        dimensions: DesignDimensions,
        basePosition: SIMD3<Float>,
        orientation: simd_quatf,
        planeNormal: SIMD3<Float>
    ) -> DesignItem? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        let existing = items[index]
        let updated = DesignItem(
            id: existing.id,
            kind: existing.kind,
            dimensions: dimensions,
            basePosition: basePosition,
            orientation: orientation,
            planeNormal: planeNormal
        )
        items[index] = updated
        return updated
    }

    /// Replaces a stored item with `item` (matched by `id`), keeping its slot.
    @discardableResult
    func update(_ item: DesignItem) -> DesignItem? {
        update(
            id: item.id,
            dimensions: item.dimensions,
            basePosition: item.basePosition,
            orientation: item.orientation,
            planeNormal: item.planeNormal
        )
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
