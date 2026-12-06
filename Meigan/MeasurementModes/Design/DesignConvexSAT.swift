//
//  DesignConvexSAT.swift
//  Meigan
//
//  Convex hull collision primitive and general 3D Separating Axis Theorem (SAT)
//  checks for convex-vs-convex and convex-vs-triangle overlap.
//

import Foundation
import simd

/// World-space convex hull backed by a shared `DesignLocalHull` and rigid-plus-scale
/// transform (`v_world = effectiveOrigin + simd_act(orientation, v_local) * scale`).
/// Placing, translating, insetting, computing bounds, and testing triangles or walls
/// all run directly in local space with zero per-check array allocations.
nonisolated struct DesignConvexHull: Equatable, Sendable {
    let local: DesignLocalHull
    let effectiveOrigin: SIMD3<Float>
    let orientation: simd_quatf
    let invOrientation: simd_quatf
    let scale: Float
    let invScale: Float

    var isEmpty: Bool { local.vertices.isEmpty }

    var vertices: [SIMD3<Float>] {
        let origin = effectiveOrigin
        let rot = orientation
        let s = scale
        if s == 1, origin == .zero, rot == simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) {
            return local.vertices
        }
        return local.vertices.map { origin + simd_act(rot, $0) * s }
    }

    var faceNormals: [SIMD3<Float>] {
        let rot = orientation
        if rot == simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) {
            return local.faceNormals
        }
        return local.faceNormals.map { simd_act(rot, $0) }
    }

    var edgeDirections: [SIMD3<Float>] {
        let rot = orientation
        if rot == simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) {
            return local.edgeDirections
        }
        return local.edgeDirections.map { simd_act(rot, $0) }
    }

    init(
        local: DesignLocalHull,
        effectiveOrigin: SIMD3<Float>,
        orientation: simd_quatf,
        scale: Float
    ) {
        self.local = local
        self.effectiveOrigin = effectiveOrigin
        self.orientation = orientation
        self.invOrientation = orientation.inverse
        self.scale = scale
        self.invScale = scale > 1e-8 ? 1 / scale : 1
    }

    init(
        vertices: [SIMD3<Float>],
        faceNormals: [SIMD3<Float>],
        edgeDirections: [SIMD3<Float>]
    ) {
        let identity = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        self.init(
            local: DesignLocalHull(
                vertices: vertices,
                faceNormals: faceNormals,
                edgeDirections: edgeDirections
            ),
            effectiveOrigin: .zero,
            orientation: identity,
            scale: 1
        )
    }

    /// Builds a hull whose axes are already unit length and deduplicated, skipping the O(n²) dedupe.
    init(
        vertices: [SIMD3<Float>],
        uniqueFaceNormals: [SIMD3<Float>],
        uniqueEdgeDirections: [SIMD3<Float>]
    ) {
        let identity = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        self.init(
            local: DesignLocalHull(
                vertices: vertices,
                uniqueFaceNormals: uniqueFaceNormals,
                uniqueEdgeDirections: uniqueEdgeDirections
            ),
            effectiveOrigin: .zero,
            orientation: identity,
            scale: 1
        )
    }

    /// Converts an oriented bounding box into its equivalent 8-corner, 3-axis convex hull.
    init(obb: DesignOBB) {
        self.init(
            vertices: obb.corners,
            uniqueFaceNormals: [obb.axisX, obb.axisY, obb.axisZ],
            uniqueEdgeDirections: [obb.axisX, obb.axisY, obb.axisZ]
        )
    }

    var centroid: SIMD3<Float> {
        guard !local.vertices.isEmpty else { return .zero }
        return effectiveOrigin + simd_act(orientation, local.centroid) * scale
    }

    /// O(1) world-space AABB derived from the rotated local bounds (same fast path as `DesignOBB`).
    var worldAABB: (min: SIMD3<Float>, max: SIMD3<Float>) {
        guard !local.vertices.isEmpty else { return (.zero, .zero) }
        let localCenter = (local.localMin + local.localMax) * 0.5
        let half = (local.localMax - local.localMin) * (0.5 * scale)
        let worldCenter = effectiveOrigin + simd_act(orientation, localCenter) * scale
        let ax = simd_act(orientation, SIMD3<Float>(1, 0, 0))
        let ay = simd_act(orientation, SIMD3<Float>(0, 1, 0))
        let az = simd_act(orientation, SIMD3<Float>(0, 0, 1))
        let ext = SIMD3<Float>(
            abs(ax.x) * half.x + abs(ay.x) * half.y + abs(az.x) * half.z,
            abs(ax.y) * half.x + abs(ay.y) * half.y + abs(az.y) * half.z,
            abs(ax.z) * half.x + abs(ay.z) * half.y + abs(az.z) * half.z
        )
        return (worldCenter - ext, worldCenter + ext)
    }

    /// Projection interval `(min, max)` of all world vertices onto `direction` with zero allocations.
    func projectedInterval(onto direction: SIMD3<Float>) -> (min: Float, max: Float) {
        guard !local.vertices.isEmpty else { return (0, 0) }
        let localDir = simd_act(invOrientation, direction)
        let interval = local.projectedInterval(onto: localDir)
        let shift = simd_dot(effectiveOrigin, direction)
        return (interval.min * scale + shift, interval.max * scale + shift)
    }

    /// O(1) translation with zero allocations.
    func translated(by offset: SIMD3<Float>) -> DesignConvexHull {
        DesignConvexHull(
            local: local,
            effectiveOrigin: effectiveOrigin + offset,
            orientation: orientation,
            scale: scale
        )
    }

    /// Uniformly scales the hull about its centroid so every face moves inward by at least
    /// `tolerance`, preserving all face normals and edge directions. O(1) with zero allocations.
    func inset(by tolerance: Float) -> DesignConvexHull {
        guard tolerance > 0, !local.vertices.isEmpty else { return self }
        let currentMinFaceDist = local.minFaceDistance * scale
        guard currentMinFaceDist > 1e-6 else { return self }
        let factor = max(1e-4, 1 - tolerance / max(currentMinFaceDist, 1e-4))
        let newScale = scale * factor
        let worldCentroid = centroid
        let newOrigin = worldCentroid - simd_act(orientation, local.centroid) * newScale
        return DesignConvexHull(
            local: local,
            effectiveOrigin: newOrigin,
            orientation: orientation,
            scale: newScale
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
        let aFaces = a.faceNormals
        let bFaces = b.faceNormals
        let aEdges = a.edgeDirections
        let bEdges = b.edgeDirections
        var unique = UniqueAxisSet(
            capacity: aFaces.count + bFaces.count + aEdges.count * bEdges.count
        )
        for normal in aFaces { _ = unique.insert(normal) }
        for normal in bFaces { _ = unique.insert(normal) }
        for edgeA in aEdges {
            for edgeB in bEdges {
                _ = unique.insert(simd_cross(edgeA, edgeB))
            }
        }
        return unique.axes
    }

    /// Exact 3D SAT overlap test for two convex hulls.
    /// Returns `nil` when separated (touching faces count as separated), or the smallest
    /// positive overlap depth across all candidate axes. Axes are generated lazily, so a
    /// separated pair returns on its first separating axis.
    static func overlapDepth(_ a: DesignConvexHull, _ b: DesignConvexHull) -> Float? {
        guard !a.isEmpty, !b.isEmpty else { return nil }

        let aFaces = a.faceNormals
        let bFaces = b.faceNormals
        var unique = UniqueAxisSet(capacity: aFaces.count + bFaces.count)
        var minOverlap = Float.greatestFiniteMagnitude

        func test(_ raw: SIMD3<Float>) -> Bool {
            guard let axis = unique.insert(raw) else { return true }
            let intervalA = a.projectedInterval(onto: axis)
            let intervalB = b.projectedInterval(onto: axis)
            let overlap = min(intervalA.max, intervalB.max) - max(intervalA.min, intervalB.min)
            if overlap <= 0 { return false }
            minOverlap = min(minOverlap, overlap)
            return true
        }

        for normal in aFaces where !test(normal) { return nil }
        for normal in bFaces where !test(normal) { return nil }
        let aEdges = a.edgeDirections
        let bEdges = b.edgeDirections
        for edgeA in aEdges {
            for edgeB in bEdges where !test(simd_cross(edgeA, edgeB)) {
                return nil
            }
        }
        guard !unique.axes.isEmpty else { return nil }
        return minOverlap.isFinite ? minOverlap : nil
    }

    static func overlaps(_ a: DesignConvexHull, _ b: DesignConvexHull) -> Bool {
        overlapDepth(a, b) != nil
    }

    /// Exact 3D SAT intersection test between a convex hull and a world-space triangle.
    /// Runs completely in the hull's local space with zero heap allocations:
    /// 1) O(1) local AABB (= exact OBB) rejection,
    /// 2) triangle plane normal test,
    /// 3) O(F) precomputed face-normal interval tests (no vertex loops),
    /// 4) scale-invariant edge cross-product tests without normalization or deduplication.
    static func intersectsTriangle(
        _ hull: DesignConvexHull,
        _ v0: SIMD3<Float>,
        _ v1: SIMD3<Float>,
        _ v2: SIMD3<Float>
    ) -> Bool {
        let local = hull.local
        guard !local.vertices.isEmpty else { return false }

        let origin = hull.effectiveOrigin
        let invRot = hull.invOrientation
        let invScale = hull.invScale
        let l0 = simd_act(invRot, v0 - origin) * invScale
        let l1 = simd_act(invRot, v1 - origin) * invScale
        let l2 = simd_act(invRot, v2 - origin) * invScale

        // 1. Local AABB (= oriented bounding box) rejection
        let lo = local.localMin
        let hi = local.localMax
        if max(l0.x, max(l1.x, l2.x)) < lo.x || min(l0.x, min(l1.x, l2.x)) > hi.x { return false }
        if max(l0.y, max(l1.y, l2.y)) < lo.y || min(l0.y, min(l1.y, l2.y)) > hi.y { return false }
        if max(l0.z, max(l1.z, l2.z)) < lo.z || min(l0.z, min(l1.z, l2.z)) > hi.z { return false }

        // 2. Precomputed face normals (O(F), zero vertex loops)
        let faceNormals = local.faceNormals
        let faceIntervals = local.faceIntervals
        for i in 0..<faceNormals.count {
            let n = faceNormals[i]
            let p0 = simd_dot(l0, n)
            let p1 = simd_dot(l1, n)
            let p2 = simd_dot(l2, n)
            let interval = faceIntervals[i]
            if max(p0, max(p1, p2)) < interval.x || min(p0, min(p1, p2)) > interval.y {
                return false
            }
        }

        // 3. Triangle plane normal
        let e0 = l1 - l0
        let e1 = l2 - l1
        let e2 = l0 - l2
        let triNormal = simd_cross(e0, l2 - l0)
        if simd_length_squared(triNormal) > 1e-10 {
            let hullInterval = local.projectedInterval(onto: triNormal)
            let d = simd_dot(triNormal, l0)
            if d < hullInterval.min || d > hullInterval.max { return false }
        }

        // 4. Edge-edge cross products (scale-invariant, zero heap allocations, no sqrt)
        func separated(on axis: SIMD3<Float>) -> Bool {
            guard simd_length_squared(axis) > 1e-10 else { return false }
            let p0 = simd_dot(l0, axis)
            let p1 = simd_dot(l1, axis)
            let p2 = simd_dot(l2, axis)
            let hullInterval = local.projectedInterval(onto: axis)
            return max(p0, max(p1, p2)) < hullInterval.min || min(p0, min(p1, p2)) > hullInterval.max
        }

        let edges = local.edgeDirections
        for i in 0..<edges.count {
            let edge = edges[i]
            if separated(on: simd_cross(edge, e0)) { return false }
            if separated(on: simd_cross(edge, e1)) { return false }
            if separated(on: simd_cross(edge, e2)) { return false }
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
