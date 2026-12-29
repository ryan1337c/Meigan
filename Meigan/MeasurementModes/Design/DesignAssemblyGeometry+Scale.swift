//
//  DesignAssemblyGeometry+Scale.swift
//  Meigan
//
//  Even scaling: every parameter grows or shrinks by one factor about a fixed point on the
//  support, stopping at contact or at the first parameter to reach its limit.
//

import Foundation
import simd

/// An item scaled to `factor` times the size it had when the scaling began.
nonisolated struct DesignScaledItem: Equatable, Sendable {
    let factor: Double
    let item: DesignItem
}

nonisolated extension DesignAssemblyGeometry {
    /// Scales `start` towards `requested` times its size, as far as it fits.
    ///
    /// The result is always worked out from `start`, so repeated calls during one gesture don't
    /// build up rounding.
    /// - Parameter reached: Factor the item is at now; the change is checked from there on.
    static func scale(
        _ start: DesignItem,
        from reached: Double = 1,
        to requested: Double,
        fit: DesignAssemblyFit
    ) -> DesignScaledItem {
        let base = SIMD3<Float>(start.basePosition.x, start.lowestY, start.basePosition.z)
        func scaled(_ factor: Double) -> DesignItem? { start.evenlyScaled(by: factor, about: base) }

        guard let current = scaled(reached) else { return DesignScaledItem(factor: 1, item: start) }
        guard requested.isFinite else { return DesignScaledItem(factor: reached, item: current) }
        let limits = start.shape.evenScaleLimits
        let target = min(limits.upperBound, max(limits.lowerBound, requested))
        guard target != reached else { return DesignScaledItem(factor: reached, item: current) }

        // Exactly `target` at the end, so an unblocked request is stored unrounded.
        func factor(at fraction: Double) -> Double {
            fraction == 1 ? target : reached + (target - reached) * fraction
        }
        // No point of the item is further from `base` than its diagonal, so none moves further than this.
        let diagonal = Double(simd_length(start.shape.localBounds.extents))
        let fraction = furthestFraction(
            changing: [current],
            lengthMeters: diagonal * abs(target - reached),
            isShrinking: target < reached,
            checksAlongTheWay: !(start.isUpright && start.shape.containsItsSmallerSizes),
            fit: fit,
            candidate: { scaled(factor(at: $0)).map { [$0] } }
        )
        let final = factor(at: fraction)
        return scaled(final).map { DesignScaledItem(factor: final, item: $0) }
            ?? DesignScaledItem(factor: reached, item: current)
    }
}

private nonisolated extension DesignItem {
    /// Multiplies the item's size and its offset from `fixedPoint` by `factor`.
    func evenlyScaled(by factor: Double, about fixedPoint: SIMD3<Float>) -> DesignItem? {
        shape.evenlyScaled(by: factor).map {
            with(shape: $0, basePosition: fixedPoint + (basePosition - fixedPoint) * Float(factor))
        }
    }
}
