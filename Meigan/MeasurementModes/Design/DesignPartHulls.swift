//
//  DesignPartHulls.swift
//  Meigan
//
//  One item's collision hulls with their bounds worked out once, for comparing many items with
//  each other. Bounds only rule out hulls that are nowhere near; the hulls themselves decide.
//

import Foundation
import simd

nonisolated struct DesignPartHulls {
    typealias Bounds = (min: SIMD3<Float>, max: SIMD3<Float>)

    private let hulls: [(hull: DesignConvexHull, bounds: Bounds)]
    private let bounds: Bounds

    init(_ item: DesignItem) {
        let volume = item.shape.collisionVolume(at: item.pose)
        hulls = volume.convexParts.map { ($0, $0.worldAABB) }
        bounds = volume.worldAABB
    }

    /// True if the items overlap, touch, or are at most `distance` apart.
    func isWithin(_ distance: Float, of other: DesignPartHulls) -> Bool {
        guard Self.areClose(bounds, other.bounds, within: distance) else { return false }
        return hulls.contains { a in
            other.hulls.contains { b in
                Self.areClose(a.bounds, b.bounds, within: distance) && DesignHullDistance.isWithin(distance, a.hull, b.hull)
            }
        }
    }

    /// Deepest overlap between any two of the items' hulls, or 0 if none overlap.
    func overlapDepth(with other: DesignPartHulls) -> Float {
        pairs(with: other, within: 0).reduce(0) { max($0, DesignConvexSAT.overlapDepth($1.0, $1.1) ?? 0) }
    }

    /// Pairs of hulls, one from each item, whose bounds are at most `distance` apart.
    func pairs(with other: DesignPartHulls, within distance: Float) -> [(DesignConvexHull, DesignConvexHull)] {
        guard Self.areClose(bounds, other.bounds, within: distance) else { return [] }
        return hulls.flatMap { a in
            other.hulls.compactMap { b in
                Self.areClose(a.bounds, b.bounds, within: distance) ? (a.hull, b.hull) : nil
            }
        }
    }

    private static func areClose(_ a: Bounds, _ b: Bounds, within distance: Float) -> Bool {
        DesignCollisionGeometry.aabbsOverlap(minA: a.min - distance, maxA: a.max + distance, minB: b.min, maxB: b.max)
    }
}
