//
//  DesignConvexSAT.swift
//  Meigan
//
//  Convex hull collision primitive and general 3D Separating Axis Theorem (SAT)
//  checks for convex-vs-convex and convex-vs-triangle overlap.
//

import Foundation
import simd

/// World-space convex hull carrying the vertices, face normals, and edge directions
/// required by 3D Separating Axis Theorem (SAT) collision checks.
nonisolated struct DesignConvexHull: Equatable, Sendable {
    let vertices: [SIMD3<Float>]
    let faceNormals: [SIMD3<Float>]
    let edgeDirections: [SIMD3<Float>]

    init(
        vertices: [SIMD3<Float>],
        faceNormals: [SIMD3<Float>],
        edgeDirections: [SIMD3<Float>]
    ) {
        self.vertices = vertices
        self.faceNormals = DesignConvexSAT.deduplicatedUnitAxes(faceNormals)
        self.edgeDirections = DesignConvexSAT.deduplicatedUnitAxes(edgeDirections)
    }

    /// Converts an oriented bounding box into its equivalent 8-corner, 3-axis convex hull.
    init(obb: DesignOBB) {
        self.vertices = obb.corners
        self.faceNormals = [obb.axisX, obb.axisY, obb.axisZ]
        self.edgeDirections = [obb.axisX, obb.axisY, obb.axisZ]
    }

    var centroid: SIMD3<Float> {
        guard !vertices.isEmpty else { return .zero }
        return vertices.reduce(.zero, +) / Float(vertices.count)
    }

    var worldAABB: (min: SIMD3<Float>, max: SIMD3<Float>) {
        guard let first = vertices.first else {
            return (.zero, .zero)
        }
        var lo = first
        var hi = first
        for v in vertices.dropFirst() {
            lo = simd_min(lo, v)
            hi = simd_max(hi, v)
        }
        return (lo, hi)
    }

    /// Projection interval `(min, max)` of all vertices onto `direction`.
    func projectedInterval(onto direction: SIMD3<Float>) -> (min: Float, max: Float) {
        guard let first = vertices.first else { return (0, 0) }
        var lo = simd_dot(first, direction)
        var hi = lo
        for v in vertices.dropFirst() {
            let p = simd_dot(v, direction)
            if p < lo { lo = p }
            if p > hi { hi = p }
        }
        return (lo, hi)
    }

    func translated(by offset: SIMD3<Float>) -> DesignConvexHull {
        DesignConvexHull(
            vertices: vertices.map { $0 + offset },
            faceNormals: faceNormals,
            edgeDirections: edgeDirections
        )
    }

    /// Uniformly scales the hull about its centroid so every face moves inward by at least
    /// `tolerance`, preserving all face normals and edge directions.
    func inset(by tolerance: Float) -> DesignConvexHull {
        guard tolerance > 0, !vertices.isEmpty else { return self }
        let center = centroid
        var minFaceDistance = Float.greatestFiniteMagnitude
        for normal in faceNormals {
            let interval = projectedInterval(onto: normal)
            let centerProj = simd_dot(center, normal)
            let posDist = interval.max - centerProj
            let negDist = centerProj - interval.min
            if posDist > 1e-6 { minFaceDistance = min(minFaceDistance, posDist) }
            if negDist > 1e-6 { minFaceDistance = min(minFaceDistance, negDist) }
        }
        if !minFaceDistance.isFinite || minFaceDistance <= 1e-6 {
            minFaceDistance = vertices.reduce(Float.greatestFiniteMagnitude) { current, v in
                let d = simd_distance(v, center)
                return d > 1e-6 ? min(current, d) : current
            }
        }
        guard minFaceDistance.isFinite, minFaceDistance > 1e-6 else { return self }
        let scale = max(1e-4, 1 - tolerance / max(minFaceDistance, 1e-4))
        return DesignConvexHull(
            vertices: vertices.map { center + ($0 - center) * scale },
            faceNormals: faceNormals,
            edgeDirections: edgeDirections
        )
    }
}

nonisolated enum DesignConvexSAT {
    private static let parallelAxisDotThreshold: Float = 0.999
    private static let minAxisLengthSquared: Float = 1e-6

    /// Normalizes and deduplicates near-parallel (or anti-parallel) axes.
    static func deduplicatedUnitAxes(_ rawAxes: [SIMD3<Float>]) -> [SIMD3<Float>] {
        var unique: [SIMD3<Float>] = []
        unique.reserveCapacity(rawAxes.count)
        for axis in rawAxes {
            appendUniqueAxis(axis, to: &unique)
        }
        return unique
    }

    /// Exact 3D SAT overlap test for two convex hulls.
    /// Returns `nil` when separated (touching faces count as separated), or the smallest
    /// positive overlap depth across all candidate axes.
    static func overlapDepth(_ a: DesignConvexHull, _ b: DesignConvexHull) -> Float? {
        guard !a.vertices.isEmpty, !b.vertices.isEmpty else { return nil }

        var axes: [SIMD3<Float>] = []
        axes.reserveCapacity(
            a.faceNormals.count + b.faceNormals.count
                + a.edgeDirections.count * b.edgeDirections.count
        )
        for normal in a.faceNormals {
            appendUniqueAxis(normal, to: &axes)
        }
        for normal in b.faceNormals {
            appendUniqueAxis(normal, to: &axes)
        }
        for edgeA in a.edgeDirections {
            for edgeB in b.edgeDirections {
                appendUniqueAxis(simd_cross(edgeA, edgeB), to: &axes)
            }
        }

        guard !axes.isEmpty else { return nil }
        var minOverlap = Float.greatestFiniteMagnitude
        for axis in axes {
            let intervalA = a.projectedInterval(onto: axis)
            let intervalB = b.projectedInterval(onto: axis)
            let overlap = min(intervalA.max, intervalB.max) - max(intervalA.min, intervalB.min)
            if overlap <= 0 {
                return nil
            }
            if overlap < minOverlap {
                minOverlap = overlap
            }
        }
        return minOverlap.isFinite ? minOverlap : nil
    }

    static func overlaps(_ a: DesignConvexHull, _ b: DesignConvexHull) -> Bool {
        overlapDepth(a, b) != nil
    }

    /// Exact 3D SAT intersection test between a convex hull and a world-space triangle.
    static func intersectsTriangle(
        _ hull: DesignConvexHull,
        _ v0: SIMD3<Float>,
        _ v1: SIMD3<Float>,
        _ v2: SIMD3<Float>
    ) -> Bool {
        guard !hull.vertices.isEmpty else { return false }

        let e0 = v1 - v0
        let e1 = v2 - v1
        let e2 = v0 - v2
        let triNormal = simd_cross(e0, v2 - v0)

        var axes: [SIMD3<Float>] = []
        axes.reserveCapacity(hull.faceNormals.count + 1 + hull.edgeDirections.count * 3)
        for normal in hull.faceNormals {
            appendUniqueAxis(normal, to: &axes)
        }
        appendUniqueAxis(triNormal, to: &axes)
        for edge in hull.edgeDirections {
            appendUniqueAxis(simd_cross(edge, e0), to: &axes)
            appendUniqueAxis(simd_cross(edge, e1), to: &axes)
            appendUniqueAxis(simd_cross(edge, e2), to: &axes)
        }

        for axis in axes {
            let hullInterval = hull.projectedInterval(onto: axis)
            let p0 = simd_dot(v0, axis)
            let p1 = simd_dot(v1, axis)
            let p2 = simd_dot(v2, axis)
            let triMin = min(p0, min(p1, p2))
            let triMax = max(p0, max(p1, p2))
            if triMax < hullInterval.min || triMin > hullInterval.max {
                return false
            }
        }
        return true
    }

    private static func appendUniqueAxis(_ raw: SIMD3<Float>, to axes: inout [SIMD3<Float>]) {
        let lenSq = simd_length_squared(raw)
        guard lenSq > minAxisLengthSquared else { return }
        let unit = raw / sqrtf(lenSq)
        for existing in axes where abs(simd_dot(existing, unit)) > parallelAxisDotThreshold {
            return
        }
        axes.append(unit)
    }
}
