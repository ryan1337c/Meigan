//
//  DesignSpacingContact.swift
//  Meigan
//
//  One place where two parts of a Design Assembly touch, and how far apart or into each other
//  the parts may be there once the assembly is scaled.
//

import Foundation
import simd

nonisolated struct DesignSpacingContact {
    /// How far inside a limit parts are kept, so rounding can't carry them over it.
    private static let marginMeters: Float = 0.00005
    /// The same for a pair that starts at its limit or past it, where any margin moves it at once.
    private static let smallMarginMeters: Float = 0.000002
    /// Nearest points closer than this don't give a reliable direction.
    private static let smallestMeasurableGapMeters: Float = 0.00001

    /// Indices of the two parts.
    let first: Int
    let second: Int
    /// Unit direction from the first part to the second.
    let direction: SIMD3<Float>
    /// Gap along `direction` before scaling; negative when the parts overlap.
    let gap: Float
    /// `nil` where another contact already holds the two parts together.
    let largestGap: Float?
    /// Negative: the overlap allowed. Tilted boxes can start with more than the usual tolerance,
    /// and then keep what they have.
    let smallestGap: Float

    /// Every contact between two touching parts; compound shapes can have several.
    static func all(between first: Int, and second: Int, in parts: [DesignPartHulls]) -> [DesignSpacingContact] {
        let connection = DesignAssemblyConnections.connectionToleranceMeters
        let overlap = DesignPlacementVolume.placedItemOverlapToleranceMeters
        let separations = parts[first].pairs(with: parts[second], within: connection)
            .compactMap { separation(from: $0, to: $1, within: connection) }
        guard let nearest = separations.indices.min(by: { separations[$0].gap < separations[$1].gap }) else { return [] }
        return separations.enumerated().map { index, separation in
            // A gap too small to see stays that small.
            let limit = separation.gap <= overlap ? overlap : connection
            return DesignSpacingContact(
                first: first,
                second: second,
                direction: separation.direction,
                gap: separation.gap,
                largestGap: index == nearest ? max(limit - marginMeters, separation.gap - smallMarginMeters) : nil,
                smallestGap: min(marginMeters - overlap, separation.gap + smallMarginMeters)
            )
        }
    }

    private static func separation(
        from a: DesignConvexHull,
        to b: DesignConvexHull,
        within distance: Float
    ) -> (direction: SIMD3<Float>, gap: Float)? {
        // Between two corners or edges only the nearest points give the true gap; for parts that
        // meet or overlap there are none.
        let offset = DesignHullDistance.nearestOffset(from: a, to: b)
        let length = simd_length(offset)
        if length > smallestMeasurableGapMeters {
            return length <= distance ? (offset / length, length) : nil
        }
        var best: (direction: SIMD3<Float>, gap: Float)?
        for axis in DesignConvexSAT.candidateAxes(a, b) {
            let (intervalA, intervalB) = (a.projectedInterval(onto: axis), b.projectedInterval(onto: axis))
            for (direction, gap) in [(axis, intervalB.min - intervalA.max), (-axis, intervalA.min - intervalB.max)]
            where gap > best?.gap ?? -.greatestFiniteMagnitude {
                best = (direction, gap)
            }
        }
        return best
    }
}
