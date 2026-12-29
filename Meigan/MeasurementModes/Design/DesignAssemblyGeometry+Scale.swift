//
//  DesignAssemblyGeometry+Scale.swift
//  Meigan
//
//  Even scaling: every parameter grows or shrinks by one factor about a fixed point on the
//  support, stopping at contact or at the first parameter to reach its limit. Touching parts of an
//  assembly are kept in touch, which can take a move of a millimetre or so.
//

import Foundation
import simd

/// A selection scaled to `factor` times the size it had when the scaling began.
nonisolated struct DesignScaledBody: Equatable, Sendable {
    let factor: Double
    let body: DesignRigidBody
}

nonisolated extension DesignAssemblyGeometry {
    /// Scales every part of `start`, and the spacing between them, towards `requested` times their
    /// size, as far as all of them fit. The parts are never obstacles for each other: `fit` must
    /// leave them out.
    ///
    /// The result is always worked out from `start`, so repeated calls during one gesture don't
    /// build up rounding.
    /// - Parameters:
    ///   - reached: Factor the body is at now; the change is checked from there on.
    ///   - spacing: Spacing of `start`'s parts. Pass it when scaling the same `start` repeatedly.
    static func scale(
        _ start: DesignRigidBody,
        from reached: Double = 1,
        to requested: Double,
        spacing: DesignAssemblySpacing? = nil,
        fit: DesignAssemblyFit
    ) -> DesignScaledBody {
        let center = start.baseCenter
        let spacing = spacing ?? DesignAssemblySpacing(parts: start.parts)
        func scaled(_ factor: Double) -> DesignRigidBody? {
            start.evenlyScaled(by: factor, about: center).flatMap { spacing.settled($0, factor: Float(factor)) }
        }

        guard let current = scaled(reached) else { return DesignScaledBody(factor: 1, body: start) }
        guard requested.isFinite else { return DesignScaledBody(factor: reached, body: current) }
        let limits = start.evenScaleLimits
        let target = min(limits.upperBound, max(limits.lowerBound, requested))
        guard target != reached else { return DesignScaledBody(factor: reached, body: current) }

        // Exactly `target` at the end, so an unblocked request is stored unrounded.
        func factor(at fraction: Double) -> Double {
            fraction == 1 ? target : reached + (target - reached) * fraction
        }
        // One upright item only grows outwards from its base, but the parts of an assembly also
        // travel, and could otherwise jump over an obstacle.
        let onlyGrowsInPlace = start.parts.count == 1
            && start.lead.isUpright && start.lead.shape.containsItsSmallerSizes
        let fraction = furthestFraction(
            changing: current.parts,
            lengthMeters: start.reach(from: center) * abs(target - reached),
            isShrinking: target < reached,
            checksAlongTheWay: !onlyGrowsInPlace,
            fit: fit,
            candidate: { scaled(factor(at: $0))?.parts }
        )
        let final = factor(at: fraction)
        return scaled(final).map { DesignScaledBody(factor: final, body: $0) }
            ?? DesignScaledBody(factor: reached, body: current)
    }
}

private nonisolated extension DesignRigidBody {
    /// Factors every part can be scaled by: the tightest of their own limits. Always includes 1.
    var evenScaleLimits: ClosedRange<Double> {
        parts.map(\.shape.evenScaleLimits).reduce(0...Double.infinity) { $0.clamped(to: $1) }
    }

    /// No point of any part is further from `point` than this.
    func reach(from point: SIMD3<Float>) -> Double {
        parts.reduce(0) { furthest, part in
            let halfDiagonal = simd_length(part.shape.localBounds.halfExtents)
            return max(furthest, Double(simd_distance(part.centerPosition, point) + halfDiagonal))
        }
    }

    /// Multiplies every part's size and its offset from `fixedPoint` by `factor`, or returns `nil`
    /// if that is outside any part's limits.
    func evenlyScaled(by factor: Double, about fixedPoint: SIMD3<Float>) -> DesignRigidBody? {
        // Taking offsets and adding them back would round the positions.
        guard factor != 1 else { return self }
        return replacingParts { part in
            part.shape.evenlyScaled(by: factor).map {
                part.with(shape: $0, basePosition: fixedPoint + (part.basePosition - fixedPoint) * Float(factor))
            }
        }
    }
}
