//
//  DesignFloorFallback.swift
//  Meigan
//
//  When an item slides off a support and nothing is scanned below it, it falls to the
//  lowest known floor height: the lowest tracked horizontal plane, LiDAR band, or base of
//  another placed item. Returns a synthetic support that covers any footprint.
//

import Foundation
import simd

nonisolated enum DesignFloorFallback {
    static func lowestKnownFloorY(
        supports: [DesignSupportSurface],
        otherItems: [DesignItem]
    ) -> Float? {
        let surfaceHeights = supports.compactMap { support -> Float? in
            if case .item = support.id { return nil }
            if case .floorFallback = support.id { return nil }
            return support.heightY
        }
        let itemBases = otherItems.map(\.lowestY)
        return (surfaceHeights + itemBases).min()
    }

    static func surface(atY heightY: Float) -> DesignSupportSurface {
        DesignSupportSurface(
            id: .floorFallback,
            heightY: heightY,
            normal: SIMD3<Float>(0, 1, 0),
            footprint: nil,
            coverageOverride: 1
        )
    }

    /// Fallback floor strictly below `currentHeight`, or nil when nothing lower is known.
    static func surface(
        below currentHeight: Float,
        supports: [DesignSupportSurface],
        otherItems: [DesignItem]
    ) -> DesignSupportSurface? {
        guard let floorY = lowestKnownFloorY(supports: supports, otherItems: otherItems),
              floorY < currentHeight - DesignSupportResolver.heightMatchToleranceMeters
        else { return nil }
        return surface(atY: floorY)
    }
}
