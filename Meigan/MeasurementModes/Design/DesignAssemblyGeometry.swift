//
//  DesignAssemblyGeometry.swift
//  Meigan
//
//  Pure geometry for changing placed Design Items: given items, a requested change, and a
//  fit check, returns the resulting items. No RealityKit or ARKit; the caller supplies the scene.
//

import Foundation
import simd

/// How a candidate pose or size sits in the scene, supplied by the caller.
nonisolated struct DesignAssemblyFit {
    /// True when the item is clear of every obstacle (touching counts as clear).
    let isClear: (DesignItem) -> Bool
    /// Depth inside each measurable obstacle (0 when clear), always in the same order.
    /// Only consulted when an item already overlaps something before the change.
    let overlapDepths: (DesignItem) -> [Float]
}

nonisolated enum DesignAssemblyGeometry {
    /// Contact is located to within this distance, well inside the 0.5 mm overlap tolerance.
    static let contactResolutionMeters: Double = 0.00001
    /// Longest stretch of a change left unchecked. Half the thinnest possible part (1 cm),
    /// so a change cannot step over an obstacle.
    static let maxUncheckedChangeMeters: Double = 0.005

    /// Furthest fraction (0...1) of a change that can be reached without passing a blocked point.
    /// Fraction 0 is assumed to be allowed.
    /// - Parameters:
    ///   - lengthMeters: Size of the whole change.
    ///   - checksAlongTheWay: Pass `false` only if a blocked point means all later ones are blocked.
    static func reachableFraction(
        lengthMeters: Double,
        checksAlongTheWay: Bool,
        isAllowed: (Double) -> Bool
    ) -> Double {
        let steps = checksAlongTheWay ? max(1, Int((lengthMeters / maxUncheckedChangeMeters).rounded(.up))) : 1
        var reached = 0.0
        for step in 1...steps {
            let next = Double(step) / Double(steps)
            if isAllowed(next) {
                reached = next
                continue
            }
            var blocked = next
            while (blocked - reached) * lengthMeters > contactResolutionMeters {
                let middle = (reached + blocked) * 0.5
                if isAllowed(middle) { reached = middle } else { blocked = middle }
            }
            return reached
        }
        return reached
    }
}
