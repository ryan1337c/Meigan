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

    /// Builds a hull whose axes are already unit length and deduplicated (for example, a
    /// translated, inset, or rotated copy of a deduplicated hull), skipping the O(n²) dedupe.
    init(
        vertices: [SIMD3<Float>],
        uniqueFaceNormals: [SIMD3<Float>],
        uniqueEdgeDirections: [SIMD3<Float>]
    ) {
        self.vertices = vertices
        self.faceNormals = uniqueFaceNormals
        self.edgeDirections = uniqueEdgeDirections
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
            uniqueFaceNormals: faceNormals,
            uniqueEdgeDirections: edgeDirections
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
            uniqueFaceNormals: faceNormals,
            uniqueEdgeDirections: edgeDirections
        )
    }
}

nonisolated enum DesignConvexSAT {
    private static let parallelAxisDotThreshold: Float = 0.999
    private static let minAxisLengthSquared: Float = 1e-6

    /// Normalizes and deduplicates near-parallel (or anti-parallel) axes.
    static func deduplicatedUnitAxes(_ rawAxes: [SIMD3<Float>]) -> [SIMD3<Float>] {
        var unique = UniqueAxisSet(capacity: rawAxes.count)
        for axis in rawAxes {
            _ = unique.insert(axis)
        }
        return unique.axes
    }

    /// Deduplicated SAT candidate axes for two hulls, in test order: `a`'s face normals,
    /// `b`'s face normals, then edge-direction cross products.
    static func candidateAxes(_ a: DesignConvexHull, _ b: DesignConvexHull) -> [SIMD3<Float>] {
        var unique = UniqueAxisSet(
            capacity: a.faceNormals.count + b.faceNormals.count
                + a.edgeDirections.count * b.edgeDirections.count
        )
        forEachRawAxis(a, b) { raw in
            _ = unique.insert(raw)
            return true
        }
        return unique.axes
    }

    /// Exact 3D SAT overlap test for two convex hulls.
    /// Returns `nil` when separated (touching faces count as separated), or the smallest
    /// positive overlap depth across all candidate axes. Axes are generated lazily, so a
    /// separated pair returns on its first separating axis.
    static func overlapDepth(_ a: DesignConvexHull, _ b: DesignConvexHull) -> Float? {
        guard !a.vertices.isEmpty, !b.vertices.isEmpty else { return nil }

        var unique = UniqueAxisSet(capacity: a.faceNormals.count + b.faceNormals.count)
        var minOverlap = Float.greatestFiniteMagnitude
        let separated = !forEachRawAxis(a, b) { raw in
            guard let axis = unique.insert(raw) else { return true }
            let intervalA = a.projectedInterval(onto: axis)
            let intervalB = b.projectedInterval(onto: axis)
            let overlap = min(intervalA.max, intervalB.max) - max(intervalA.min, intervalB.min)
            if overlap <= 0 { return false }
            minOverlap = min(minOverlap, overlap)
            return true
        }
        guard !separated, !unique.axes.isEmpty else { return nil }
        return minOverlap.isFinite ? minOverlap : nil
    }

    static func overlaps(_ a: DesignConvexHull, _ b: DesignConvexHull) -> Bool {
        overlapDepth(a, b) != nil
    }

    /// Visits raw candidate axes in SAT order until `visit` returns `false`.
    /// Returns `false` if the visit stopped early.
    @discardableResult
    private static func forEachRawAxis(
        _ a: DesignConvexHull,
        _ b: DesignConvexHull,
        _ visit: (SIMD3<Float>) -> Bool
    ) -> Bool {
        for normal in a.faceNormals where !visit(normal) { return false }
        for normal in b.faceNormals where !visit(normal) { return false }
        for edgeA in a.edgeDirections {
            for edgeB in b.edgeDirections where !visit(simd_cross(edgeA, edgeB)) {
                return false
            }
        }
        return true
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

        var unique = UniqueAxisSet(capacity: hull.faceNormals.count + 1 + hull.edgeDirections.count * 3)
        func separates(_ raw: SIMD3<Float>) -> Bool {
            guard let axis = unique.insert(raw) else { return false }
            let hullInterval = hull.projectedInterval(onto: axis)
            let p0 = simd_dot(v0, axis)
            let p1 = simd_dot(v1, axis)
            let p2 = simd_dot(v2, axis)
            let triMin = min(p0, min(p1, p2))
            let triMax = max(p0, max(p1, p2))
            return triMax < hullInterval.min || triMin > hullInterval.max
        }

        for normal in hull.faceNormals where separates(normal) { return false }
        if separates(triNormal) { return false }
        for edge in hull.edgeDirections {
            if separates(simd_cross(edge, e0)) { return false }
            if separates(simd_cross(edge, e1)) { return false }
            if separates(simd_cross(edge, e2)) { return false }
        }
        return true
    }

    /// Ordered set of unit axes where near-parallel or anti-parallel axes count as one.
    private nonisolated struct UniqueAxisSet {
        private(set) var axes: [SIMD3<Float>] = []

        init(capacity: Int) {
            axes.reserveCapacity(capacity)
        }

        /// Returns the unit axis if it was added, or `nil` if it is degenerate or a duplicate.
        mutating func insert(_ raw: SIMD3<Float>) -> SIMD3<Float>? {
            let lenSq = simd_length_squared(raw)
            guard lenSq > minAxisLengthSquared else { return nil }
            let unit = raw / sqrtf(lenSq)
            for existing in axes where abs(simd_dot(existing, unit)) > parallelAxisDotThreshold {
                return nil
            }
            axes.append(unit)
            return unit
        }
    }
}
