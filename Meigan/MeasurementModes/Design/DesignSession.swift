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

    func clear() {
        items.removeAll()
    }
}
