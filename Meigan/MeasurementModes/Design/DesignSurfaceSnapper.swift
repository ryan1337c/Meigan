//
//  DesignSurfaceSnapper.swift
//  Meigan
//
//  Design-mode only: snap a nearly-horizontal hit down onto a tracked plane when
//  the plane is the same surface (LiDAR / scene-understanding inflation) rather
//  than a different shelf or table. Pure math, no ARKit.
//

import Foundation
import simd

/// Maps a Design-mode raycast hit onto a refined horizontal plane when they
/// describe the same physical surface.
nonisolated enum DesignSurfaceSnapper {
    /// A tracked plane may sit this far below a hit and still be the same surface (6 cm).
    /// Covers typical LiDAR scene-understanding inflation above a refined plane.
    static let maxPlaneBelowHitMeters: Float = 0.06
    /// A tracked plane may sit this far above a hit and still be the same surface (1 cm).
    static let maxPlaneAboveHitMeters: Float = 0.01

    /// One horizontal support plane, described without ARKit types so the math is testable.
    nonisolated struct PlaneCandidate: Equatable, Sendable {
        var pointOnPlane: SIMD3<Float>
        var normal: SIMD3<Float>
        var footprint: DesignXZPolygon
    }

    /// World `+Y` of the plane at `(x, z)`, accounting for slight tilt.
    /// Returns `nil` if the normal is missing or not a nearly-horizontal upward surface.
    static func planeHeightY(
        atXZ xz: SIMD2<Float>,
        planePoint: SIMD3<Float>,
        normal rawNormal: SIMD3<Float>
    ) -> Float? {
        let length = simd_length(rawNormal)
        guard length > 1e-6,
              rawNormal.x.isFinite, rawNormal.y.isFinite, rawNormal.z.isFinite
        else { return nil }
        var normal = rawNormal / length
        if normal.y < 0 { normal = -normal }
        guard DesignItem.isHorizontalUpwardSurface(normal: normal) else { return nil }
        // n · (p - p0) = 0  =>  y = p0.y - (n.x * (x - p0.x) + n.z * (z - p0.z)) / n.y
        return planePoint.y - (normal.x * (xz.x - planePoint.x) + normal.z * (xz.y - planePoint.z)) / normal.y
    }

    /// `true` when `planeY` is in the same-surface band around `hitY`.
    static func isSameSurface(planeY: Float, hitY: Float) -> Bool {
        let planeMinusHit = planeY - hitY
        return planeMinusHit >= -maxPlaneBelowHitMeters && planeMinusHit <= maxPlaneAboveHitMeters
    }

    /// Height of the best containing in-band plane, or `nil` if none match.
    static func matchingHeightY(
        hitY: Float,
        atXZ xz: SIMD2<Float>,
        planes: [PlaneCandidate]
    ) -> Float? {
        var bestY: Float?
        var bestDelta = Float.greatestFiniteMagnitude
        for plane in planes {
            guard contains(plane.footprint, point: xz) else { continue }
            guard let planeY = planeHeightY(atXZ: xz, planePoint: plane.pointOnPlane, normal: plane.normal) else {
                continue
            }
            guard isSameSurface(planeY: planeY, hitY: hitY) else { continue }
            let delta = abs(planeY - hitY)
            if delta < bestDelta {
                bestDelta = delta
                bestY = planeY
            }
        }
        return bestY
    }

    /// Plane height if a containing plane is in-band, otherwise the original hit height.
    static func snappedHeightY(
        hitY: Float,
        atXZ xz: SIMD2<Float>,
        planes: [PlaneCandidate]
    ) -> Float {
        matchingHeightY(hitY: hitY, atXZ: xz, planes: planes) ?? hitY
    }

    /// `hit` with Y replaced by `snappedHeightY`.
    static func snappedBasePosition(
        hit: SIMD3<Float>,
        planes: [PlaneCandidate]
    ) -> SIMD3<Float> {
        let y = snappedHeightY(hitY: hit.y, atXZ: SIMD2<Float>(hit.x, hit.z), planes: planes)
        return SIMD3<Float>(hit.x, y, hit.z)
    }

    /// Convex XZ containment, inclusive of edges.
    static func contains(
        _ polygon: DesignXZPolygon,
        point: SIMD2<Float>,
        edgeTolerance: Float = 1e-4
    ) -> Bool {
        let vertices = polygon.vertices
        guard vertices.count >= 3 else { return false }
        var sign: Float = 0
        let count = vertices.count
        for index in 0..<count {
            let a = vertices[index]
            let b = vertices[(index + 1) % count]
            let cross = (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x)
            if abs(cross) <= edgeTolerance { continue }
            if sign == 0 {
                sign = cross
            } else if cross * sign < 0 {
                return false
            }
        }
        return true
    }
}
