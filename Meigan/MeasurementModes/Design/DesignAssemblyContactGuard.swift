//
//  DesignAssemblyContactGuard.swift
//  Meigan
//
//  Checks that resizing a Design Assembly pulls no touching parts apart and pushes no part into
//  another. Works for any change to the parts, whichever dimension it comes from.
//

import Foundation
import simd

nonisolated struct DesignAssemblyContactGuard {
    /// Gaps a touching pair is held to: the tightest one it meets before the change. The first is
    /// too small to see; the second is for parts that only just count as touching.
    private static let gapLimitsMeters: [Float] = [
        DesignPlacementVolume.placedItemOverlapToleranceMeters, DesignAssemblyConnections.connectionToleranceMeters
    ]
    /// Overlap beyond the normal tolerance that is only rounding.
    private static let overlapNoiseMeters: Float = 0.00002
    /// Two parts that moved this equally have not moved relative to each other.
    private static let sameMoveMeters: Float = 0.000001

    private struct Pair {
        let first: Int
        let second: Int
        /// `nil` when the pair doesn't have to stay in touch.
        let gapLimit: Float?
        let overlapLimit: Float
    }

    private let start: [DesignItem]
    private let pairs: [Pair]

    init(parts: [DesignItem], contacts: DesignAssemblyContacts) {
        start = parts
        pairs = parts.indices.flatMap { first in
            parts.indices.dropFirst(first + 1).map { second in
                let (a, b) = (parts[first], parts[second])
                return Pair(
                    first: first,
                    second: second,
                    gapLimit: contacts.areTouching(a.id, b.id)
                        ? Self.gapLimitsMeters.first { DesignAssemblyConnections.areWithin($0, a, b) }
                        : nil,
                    overlapLimit: max(Self.overlapNoiseMeters, Self.excessOverlap(a, b))
                )
            }
        }
    }

    /// - Parameters:
    ///   - candidate: The parts after the change, in the same order as before it.
    ///   - ignoringResizedParts: Pass `true` to check only parts that moved without changing size.
    func allows(_ candidate: [DesignItem], ignoringResizedParts: Bool = false) -> Bool {
        pairs.allSatisfy { pair in
            if ignoringResizedParts, isResized(pair, in: candidate) { return true }
            guard changesRelatively(pair, in: candidate) else { return true }
            let (a, b) = (candidate[pair.first], candidate[pair.second])
            guard Self.excessOverlap(a, b) <= pair.overlapLimit else { return false }
            return pair.gapLimit.map { DesignAssemblyConnections.areWithin($0, a, b) } ?? true
        }
    }

    /// False when neither part changed shape and both moved together.
    private func changesRelatively(_ pair: Pair, in candidate: [DesignItem]) -> Bool {
        guard !isResized(pair, in: candidate) else { return true }
        let (first, second) = (pair.first, pair.second)
        let firstMove = candidate[first].basePosition - start[first].basePosition
        let secondMove = candidate[second].basePosition - start[second].basePosition
        return simd_distance(firstMove, secondMove) > Self.sameMoveMeters
    }

    private func isResized(_ pair: Pair, in candidate: [DesignItem]) -> Bool {
        candidate[pair.first].shape != start[pair.first].shape || candidate[pair.second].shape != start[pair.second].shape
    }

    /// Overlap beyond the tolerance that placed items are normally allowed.
    private static func excessOverlap(_ a: DesignItem, _ b: DesignItem) -> Float {
        // Most pairs of a large assembly are nowhere near each other.
        let (boundsA, boundsB) = (DesignPlacementVolume(item: a).worldAABB, DesignPlacementVolume(item: b).worldAABB)
        guard DesignCollisionGeometry.aabbsOverlap(
            minA: boundsA.min, maxA: boundsA.max, minB: boundsB.min, maxB: boundsB.max
        ) else { return 0 }
        let depth = DesignPlacedItemOverlap.penetrationDepth(DesignPlacementVolume(item: a), b)
        // The depth between two boxes includes the tolerance; for other shapes it is already taken off.
        let includesTolerance = a.shape.collidesAsOrientedBox && b.shape.collidesAsOrientedBox
        return includesTolerance ? depth - DesignPlacementVolume.placedItemOverlapToleranceMeters : depth
    }
}
