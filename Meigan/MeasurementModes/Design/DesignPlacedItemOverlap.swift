//
//  DesignPlacedItemOverlap.swift
//  Meigan
//
//  Overlap and penetration depth between a candidate volume and one placed Design Item.
//  Box vs box keeps the exact 15-axis OBB path. Every other pair memoizes its SAT axes and
//  projections per (moving shape, orientation, placed item): during a drag the candidate only
//  translates, so each check is an interval shift instead of a full SAT.
//

import Foundation
import simd

nonisolated enum DesignPlacedItemOverlap {
    /// True if `volume`, inset by the 0.5 mm skin, overlaps `item`'s collision volume.
    static func overlaps(_ volume: DesignPlacementVolume, _ item: DesignItem) -> Bool {
        if volume.shape.collidesAsOrientedBox && item.shape.collidesAsOrientedBox {
            return DesignCollisionGeometry.volumesOverlap(insetCollisionVolume(of: volume), collisionVolume(of: item))
        }
        return translatedPair(volume, item).overlaps(at: volume.basePosition)
    }

    /// Placed-item term of `DesignWallCollision.penetrationDepth`, or `0` when clear.
    /// Box vs box uses the shallowest bounding-OBB face-axis overlap; other pairs the deepest
    /// part-pair minimum SAT overlap.
    static func penetrationDepth(_ volume: DesignPlacementVolume, _ item: DesignItem) -> Float {
        guard volume.shape.collidesAsOrientedBox && item.shape.collidesAsOrientedBox else {
            return translatedPair(volume, item).overlapDepth(at: volume.basePosition)
        }
        guard DesignCollisionGeometry.volumesOverlap(insetCollisionVolume(of: volume), collisionVolume(of: item)) else {
            return 0
        }
        let mine = volume.obb
        let other = DesignPlacementVolume(item: item).obb
        let delta = mine.center - other.center
        let overlaps = [mine.axisX, mine.axisY, mine.axisZ].map { axis in
            mine.projectedRadius(onto: axis) + other.projectedRadius(onto: axis) - abs(simd_dot(delta, axis))
        }
        guard let shallowest = overlaps.min(), shallowest > 0 else { return 0 }
        return shallowest
    }

    // MARK: - Private

    private nonisolated struct PairKey: Hashable, Sendable {
        let movingShape: DesignShape
        let movingOrientation: SIMD4<Float>
        let otherShape: DesignShape
        let otherBase: SIMD3<Float>
        let otherOrientation: SIMD4<Float>
    }

    private static let pairCache = DesignGeometryCache<PairKey, DesignTranslatedOverlap>(capacity: 64)

    private static func insetCollisionVolume(of volume: DesignPlacementVolume) -> DesignCollisionVolume {
        volume.shape
            .collisionVolume(at: volume.pose)
            .inset(by: DesignPlacementVolume.placedItemOverlapToleranceMeters)
    }

    private static func collisionVolume(of item: DesignItem) -> DesignCollisionVolume {
        item.shape.collisionVolume(at: item.pose)
    }

    private static func translatedPair(_ volume: DesignPlacementVolume, _ item: DesignItem) -> DesignTranslatedOverlap {
        let key = PairKey(
            movingShape: volume.shape,
            movingOrientation: volume.orientation.vector,
            otherShape: item.shape,
            otherBase: item.basePosition,
            otherOrientation: item.orientation.vector
        )
        return pairCache.value(for: key) {
            let atOrigin = DesignPlacementVolume(basePosition: .zero, orientation: volume.orientation, shape: volume.shape)
            return DesignTranslatedOverlap(
                movingAtOrigin: atOrigin.shape.collisionVolume(at: atOrigin.pose),
                other: collisionVolume(of: item),
                tolerance: DesignPlacementVolume.placedItemOverlapToleranceMeters
            )
        }
    }
}

/// SAT data for a moving collision volume that only translates against a fixed one.
/// Mirrors `DesignCollisionGeometry.volumesOverlap` / `volumeOverlapDepth` (AABB check, then
/// any convex part pair), with each projection shifted by `dot(offset, axis)`.
/// The tolerance comes off each projected overlap rather than insetting the hull: a hull inset
/// scales the whole shape, which would let a long thin one sink in by several millimetres.
nonisolated struct DesignTranslatedOverlap: Sendable {
    private nonisolated struct PartPair: Sendable {
        let axes: [SIMD3<Float>]
        /// Moving part's `(min, max)` projection per axis at zero offset.
        let moving: [SIMD2<Float>]
        let other: [SIMD2<Float>]
    }

    private let movingMin: SIMD3<Float>
    private let movingMax: SIMD3<Float>
    private let otherMin: SIMD3<Float>
    private let otherMax: SIMD3<Float>
    private let pairs: [PartPair]
    private let tolerance: Float

    init(movingAtOrigin: DesignCollisionVolume, other: DesignCollisionVolume, tolerance: Float) {
        self.tolerance = tolerance
        let movingBounds = movingAtOrigin.worldAABB
        let otherBounds = other.worldAABB
        movingMin = movingBounds.min
        movingMax = movingBounds.max
        otherMin = otherBounds.min
        otherMax = otherBounds.max

        var pairs: [PartPair] = []
        for movingPart in movingAtOrigin.convexParts {
            for otherPart in other.convexParts {
                guard !movingPart.vertices.isEmpty, !otherPart.vertices.isEmpty else { continue }
                let axes = DesignConvexSAT.candidateAxes(movingPart, otherPart)
                pairs.append(PartPair(
                    axes: axes,
                    moving: axes.map { Self.interval(movingPart, $0) },
                    other: axes.map { Self.interval(otherPart, $0) }
                ))
            }
        }
        self.pairs = pairs
    }

    func overlaps(at offset: SIMD3<Float>) -> Bool {
        guard aabbsOverlap(at: offset) else { return false }
        return pairs.contains { minimumOverlap($0, at: offset) != nil }
    }

    /// Deepest part-pair minimum overlap at `offset`, or `0` if separated.
    func overlapDepth(at offset: SIMD3<Float>) -> Float {
        guard aabbsOverlap(at: offset) else { return 0 }
        var deepest: Float = 0
        for pair in pairs {
            if let depth = minimumOverlap(pair, at: offset), depth > deepest {
                deepest = depth
            }
        }
        return deepest
    }

    private func aabbsOverlap(at offset: SIMD3<Float>) -> Bool {
        DesignCollisionGeometry.aabbsOverlap(
            minA: movingMin + offset, maxA: movingMax + offset,
            minB: otherMin, maxB: otherMax
        )
    }

    /// Smallest positive overlap across the pair's axes, or `nil` on the first separating axis.
    private func minimumOverlap(_ pair: PartPair, at offset: SIMD3<Float>) -> Float? {
        guard !pair.axes.isEmpty else { return nil }
        var minOverlap = Float.greatestFiniteMagnitude
        for index in pair.axes.indices {
            let shift = simd_dot(offset, pair.axes[index])
            let moving = pair.moving[index]
            let other = pair.other[index]
            let overlap = min(moving.y + shift, other.y) - max(moving.x + shift, other.x) - tolerance
            if overlap <= 0 { return nil }
            minOverlap = min(minOverlap, overlap)
        }
        return minOverlap.isFinite ? minOverlap : nil
    }

    private static func interval(_ hull: DesignConvexHull, _ axis: SIMD3<Float>) -> SIMD2<Float> {
        let projected = hull.projectedInterval(onto: axis)
        return SIMD2<Float>(projected.min, projected.max)
    }
}
