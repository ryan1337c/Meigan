//
//  DesignSupportResolver.swift
//  Meigan
//
//  Coverage + hysteresis for which support a dragged Design Item rests on:
//  a real AR plane, a LiDAR mesh band, or another item's support face.
//

import Foundation
import simd

/// Identity of a support surface. Stable for the duration of a drag.
nonisolated enum DesignSupportID: Equatable, Hashable, Sendable {
    case plane(UUID)
    case item(UUID, face: Int)
    /// A mesh (or estimated-plane) height band, quantized in millimetres.
    case meshSurface(bandMillimetres: Int)
    /// Synthetic floor at the lowest known height, used when nothing is scanned below a drop.
    case floorFallback
}

/// A candidate horizontal support with a world-space outline (or a coverage override).
nonisolated struct DesignSupportSurface: Equatable, Sendable {
    let id: DesignSupportID
    let heightY: Float
    let normal: SIMD3<Float>
    let footprint: DesignXZPolygon?
    /// When set (LiDAR hit fraction), used instead of polygon coverage.
    let coverageOverride: Float?

    init(
        id: DesignSupportID,
        heightY: Float,
        normal: SIMD3<Float>,
        footprint: DesignXZPolygon?,
        coverageOverride: Float? = nil
    ) {
        self.id = id
        self.heightY = heightY
        self.normal = normal
        self.footprint = footprint
        self.coverageOverride = coverageOverride
    }

    func coverage(of moving: some DesignMovingFootprint, supportOutset: Float = DesignSupportResolver.overlapToleranceMeters) -> Float {
        if let coverageOverride { return coverageOverride }
        guard let footprint else { return 0 }
        return DesignPolygonGeometry.coverage(moving: moving, over: footprint, supportOutset: supportOutset)
    }

    /// One surface per upward support face of a placed item (a box contributes its top).
    static func itemSupports(_ item: DesignItem) -> [DesignSupportSurface] {
        item.shape.supportFaces(at: item.pose).enumerated().map { index, face in
            DesignSupportSurface(
                id: .item(item.id, face: index),
                heightY: face.heightY,
                normal: face.normal,
                footprint: face.outline
            )
        }
    }
}

/// Geometry-only support decision. Fit / collision is applied by the caller.
nonisolated enum DesignSupportDecision: Equatable, Sendable {
    /// Stay on the current support at the candidate XZ.
    case remain(DesignSupportSurface)
    /// Climb (or drop) onto this support; it meets the enter rule and is a different height.
    case moveTo(DesignSupportSurface)
    /// Coverage of the current support is below exit, and nothing is below. Stay clamped at the exit edge.
    case holdAtExit(DesignSupportSurface)
}

nonisolated enum DesignSupportResolver {
    static let stackEnterOverlap: Float = 0.60
    static let stackExitOverlap: Float = 0.05
    static let overlapToleranceMeters: Float = 0.01

    /// Slightly above `stackExitOverlap` so a clamped pose does not immediately drop again.
    private static let exitClampOverlap: Float = 0.055
    static let heightMatchToleranceMeters: Float = 0.02
    private static let searchSteps = 14

    static func coverage(
        moving: some DesignMovingFootprint,
        over support: DesignXZPolygon,
        supportOutset: Float = overlapToleranceMeters
    ) -> Float {
        DesignPolygonGeometry.coverage(moving: moving, over: support, supportOutset: supportOutset)
    }

    /// Picks a support for `movingFootprint` using enter/exit hysteresis on `current`.
    static func preferredSupport(
        movingFootprint: some DesignMovingFootprint,
        current: DesignSupportID?,
        supports: [DesignSupportSurface],
        restingY: Float? = nil,
        pointedTop: DesignSupportID? = nil
    ) -> DesignSupportDecision? {
        preferredSupport(
            footprintOn: { _ in movingFootprint },
            current: current,
            supports: supports,
            restingY: restingY,
            pointedTop: pointedTop
        )
    }

    /// Same hysteresis, with the moving footprint placed per candidate surface (under the
    /// finger at that surface's height). Enter (60%) > stay (5%) > drop (below 5%), all
    /// judged against one stable footprint per surface, so one finger position gives one answer.
    ///
    /// The top of a placed item is climbed only when it is `pointedTop`, whatever the overlap,
    /// so an item can be dragged underneath it. `restingY` is the moving item's own base height,
    /// used to tell a climb from a landing when it has no current support.
    static func preferredSupport(
        footprintOn: (DesignSupportSurface) -> some DesignMovingFootprint,
        current: DesignSupportID?,
        supports: [DesignSupportSurface],
        restingY: Float?,
        pointedTop: DesignSupportID?
    ) -> DesignSupportDecision? {
        let currentSurface = current.flatMap { id in supports.first(where: { $0.id == id }) }

        if let currentSurface {
            let fraction = currentSurface.coverage(of: footprintOn(currentSurface))
            if fraction >= stackExitOverlap {
                if let higher = bestEnterCandidate(
                    footprintOn: footprintOn,
                    in: supports,
                    higherThan: currentSurface.heightY,
                    climbingFrom: currentSurface.heightY,
                    pointedTop: pointedTop
                ) {
                    return .moveTo(higher)
                }
                return .remain(currentSurface)
            }

            if let lower = nextSurfaceBelow(
                footprintOn: footprintOn,
                in: supports,
                below: currentSurface.heightY
            ) {
                return .moveTo(lower)
            }
            return .holdAtExit(currentSurface)
        }

        if let best = bestEnterCandidate(
            footprintOn: footprintOn,
            in: supports,
            climbingFrom: restingY,
            pointedTop: pointedTop
        ) {
            return .moveTo(best)
        }
        return nil
    }

    /// How strongly the moving item may enter `surface`, or nil when it may not.
    /// Real surfaces, and item tops at or below `climbingFrom`, need 60% overlap. A higher item
    /// top needs the finger on it instead, and then counts as fully covered.
    static func enterStrength(
        of moving: some DesignMovingFootprint,
        on surface: DesignSupportSurface,
        climbingFrom: Float?,
        pointedTop: DesignSupportID?
    ) -> Float? {
        if case .item = surface.id, let climbingFrom,
           surface.heightY > climbingFrom + heightMatchToleranceMeters {
            return surface.id == pointedTop ? 1 : nil
        }
        let fraction = surface.coverage(of: moving)
        return fraction >= stackEnterOverlap ? fraction : nil
    }

    /// Infers the current support from pose: a surface within 2 cm of the base with any overlap.
    /// An item parked at the exit edge is re-acquired on the support it already rests on,
    /// so the next drag continues instead of needing the 60% enter rule again.
    static func inferredSupportID(
        movingFootprint: some DesignMovingFootprint,
        baseY: Float,
        supports: [DesignSupportSurface]
    ) -> DesignSupportID? {
        var bestID: DesignSupportID?
        var bestFraction: Float = 0
        for support in supports {
            guard abs(support.heightY - baseY) <= heightMatchToleranceMeters else { continue }
            let fraction = support.coverage(of: movingFootprint)
            if fraction > 0, fraction > bestFraction {
                bestFraction = fraction
                bestID = support.id
            }
        }
        return bestID
    }

    /// XZ centre that places `moving` just off `support`, plus `clearance` along the exit direction.
    static func flushPositionOffSupport(
        moving: some DesignMovingFootprint,
        support: DesignXZPolygon,
        direction: SIMD2<Float>,
        clearance: Float = DesignPlacementVolume.placedItemOverlapToleranceMeters
    ) -> SIMD2<Float> {
        let dir = normalizedOrFallback(direction)
        let zeroOverlap = slide(moving: moving, along: dir) { candidate in
            coverage(moving: candidate, over: support, supportOutset: 0) <= 1e-4
        }
        return zeroOverlap.centroid + dir * clearance
    }

    /// XZ centre on `support` whose coverage is just above the exit threshold.
    static func clampedToExitOverlap(
        moving: some DesignMovingFootprint,
        support: DesignXZPolygon,
        direction: SIMD2<Float>
    ) -> SIMD2<Float> {
        let start = coverage(moving: moving, over: support)
        if start <= exitClampOverlap { return moving.centroid }
        let dir = normalizedOrFallback(direction)
        return slide(moving: moving, along: dir) { candidate in
            coverage(moving: candidate, over: support) <= exitClampOverlap
        }.centroid
    }

    // MARK: - Private

    /// After leaving a support, the item falls onto the highest lower surface it still
    /// overlaps by at least the exit fraction (the next surface down), not only a 60% one.
    private static func nextSurfaceBelow(
        footprintOn: (DesignSupportSurface) -> some DesignMovingFootprint,
        in supports: [DesignSupportSurface],
        below maxHeight: Float
    ) -> DesignSupportSurface? {
        var best: DesignSupportSurface?
        for surface in supports where surface.heightY < maxHeight - heightMatchToleranceMeters {
            guard surface.coverage(of: footprintOn(surface)) >= stackExitOverlap else { continue }
            if surface.heightY > (best?.heightY ?? -.greatestFiniteMagnitude) {
                best = surface
            }
        }
        return best
    }

    private static func bestEnterCandidate(
        footprintOn: (DesignSupportSurface) -> some DesignMovingFootprint,
        in supports: [DesignSupportSurface],
        higherThan: Float? = nil,
        climbingFrom: Float?,
        pointedTop: DesignSupportID?
    ) -> DesignSupportSurface? {
        var best: DesignSupportSurface?
        var bestFraction: Float = 0
        for surface in supports {
            if let minHeight = higherThan, surface.heightY <= minHeight + heightMatchToleranceMeters {
                continue
            }
            guard let fraction = enterStrength(
                of: footprintOn(surface),
                on: surface,
                climbingFrom: climbingFrom,
                pointedTop: pointedTop
            ) else { continue }
            if fraction > bestFraction + 1e-4
                || (abs(fraction - bestFraction) <= 1e-4 && surface.heightY > (best?.heightY ?? -.greatestFiniteMagnitude)) {
                bestFraction = fraction
                best = surface
            }
        }
        return best
    }

    private static func slide<Footprint: DesignMovingFootprint>(
        moving: Footprint,
        along direction: SIMD2<Float>,
        until condition: (Footprint) -> Bool
    ) -> Footprint {
        let centre = moving.centroid
        let span = moving.outlines.flatMap(\.vertices).reduce(Float(0)) { max($0, simd_length($1 - centre)) }
        let maxDistance = span * 2 + 4
        if condition(moving) { return moving }

        var lo: Float = 0
        var hi = maxDistance
        var best = moving.movedBy(direction * maxDistance)
        if !condition(best) { return best }

        for _ in 0..<searchSteps {
            let mid = (lo + hi) * 0.5
            let candidate = moving.movedBy(direction * mid)
            if condition(candidate) {
                best = candidate
                hi = mid
            } else {
                lo = mid
            }
        }
        return best
    }

    private static func normalizedOrFallback(_ direction: SIMD2<Float>) -> SIMD2<Float> {
        let length = simd_length(direction)
        if length > 1e-5 { return direction / length }
        return SIMD2<Float>(1, 0)
    }
}
