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
    /// Overlap any two placed items may have.
    private static let normalOverlapMeters = DesignPlacementVolume.placedItemOverlapToleranceMeters
    /// Further overlap that is only rounding.
    private static let overlapNoiseMeters: Float = 0.00002
    /// Two parts that moved this equally have not moved relative to each other.
    private static let sameMoveMeters: Float = 0.000001

    private struct Pair {
        let first: Int
        let second: Int
        /// `nil` when the pair doesn't have to stay in touch.
        let gapLimit: Float?
        /// The normal tolerance, or the overlap before the change if that was more.
        let overlapLimit: Float
    }

    private let start: [DesignItem]
    private let pairs: [Pair]

    init(parts: [DesignItem], contacts: DesignAssemblyContacts) {
        start = parts
        let hulls = parts.map(DesignPartHulls.init)
        pairs = parts.indices.flatMap { first in
            parts.indices.dropFirst(first + 1).map { second in
                let (a, b) = (hulls[first], hulls[second])
                return Pair(
                    first: first,
                    second: second,
                    gapLimit: contacts.areTouching(parts[first].id, parts[second].id)
                        ? Self.gapLimitsMeters.first { a.isWithin($0, of: b) }
                        : nil,
                    // Nothing is added to an overlap that is already there, or repeated changes would deepen it.
                    overlapLimit: max(Self.normalOverlapMeters + Self.overlapNoiseMeters, a.overlapDepth(with: b))
                )
            }
        }
    }

    /// - Parameters:
    ///   - candidate: The parts after the change, in the same order as before it.
    ///   - ignoringResizedParts: Pass `true` to check only parts that moved without changing size.
    func allows(_ candidate: [DesignItem], ignoringResizedParts: Bool = false) -> Bool {
        let hulls = candidate.map(DesignPartHulls.init)
        return pairs.allSatisfy { pair in
            if ignoringResizedParts, isResized(pair, in: candidate) { return true }
            guard changesRelatively(pair, in: candidate) else { return true }
            let (a, b) = (hulls[pair.first], hulls[pair.second])
            guard a.overlapDepth(with: b) <= pair.overlapLimit else { return false }
            return pair.gapLimit.map { a.isWithin($0, of: b) } ?? true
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
}
