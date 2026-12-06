//
//  DesignLocalHull.swift
//  Meigan
//
//  Pose-independent convex hull in a shape's local frame, plus a small thread-safe
//  memo so each shape value builds its local geometry once and places it in O(1)
//  without copying or rotating vertex arrays per collision check.
//

import Foundation
import simd

/// Convex hull in a shape's local frame. Face normals, precomputed face intervals,
/// edge directions, local bounds, and inset scale factor are computed once and shared
/// via immutable reference storage so placing, translating, or insetting a hull is O(1).
nonisolated struct DesignLocalHull: Equatable, Sendable {
    private final class Storage: Equatable, Sendable {
        let vertices: [SIMD3<Float>]
        let faceNormals: [SIMD3<Float>]
        /// `(min, max)` projection of `vertices` onto each corresponding normal in `faceNormals`.
        let faceIntervals: [SIMD2<Float>]
        let edgeDirections: [SIMD3<Float>]
        /// Deduplicated unit 2D normals of the hull's XZ silhouette edges (derived once from
        /// `edgeDirections`) and their precomputed `(min, max)` vertex projection intervals.
        let xzEdgeNormals: [SIMD2<Float>]
        let xzEdgeIntervals: [SIMD2<Float>]
        let centroid: SIMD3<Float>
        let minFaceDistance: Float
        let localMin: SIMD3<Float>
        let localMax: SIMD3<Float>

        init(
            vertices: [SIMD3<Float>],
            uniqueFaceNormals: [SIMD3<Float>],
            uniqueEdgeDirections: [SIMD3<Float>]
        ) {
            self.vertices = vertices
            self.faceNormals = uniqueFaceNormals
            self.edgeDirections = uniqueEdgeDirections

            if let first = vertices.first {
                var lo = first
                var hi = first
                var sum = first
                for v in vertices.dropFirst() {
                    lo = simd_min(lo, v)
                    hi = simd_max(hi, v)
                    sum += v
                }
                self.localMin = lo
                self.localMax = hi
                self.centroid = sum / Float(vertices.count)
            } else {
                self.localMin = .zero
                self.localMax = .zero
                self.centroid = .zero
            }

            var intervals: [SIMD2<Float>] = []
            intervals.reserveCapacity(uniqueFaceNormals.count)
            var minDist = Float.greatestFiniteMagnitude
            let c = self.centroid
            for normal in uniqueFaceNormals {
                let interval = Self.project(vertices, onto: normal)
                intervals.append(SIMD2<Float>(interval.min, interval.max))
                let centerProj = simd_dot(c, normal)
                let posDist = interval.max - centerProj
                let negDist = centerProj - interval.min
                if posDist > 1e-6 { minDist = min(minDist, posDist) }
                if negDist > 1e-6 { minDist = min(minDist, negDist) }
            }
            if !minDist.isFinite || minDist <= 1e-6 {
                for v in vertices {
                    let d = simd_distance(v, c)
                    if d > 1e-6 { minDist = min(minDist, d) }
                }
            }
            self.faceIntervals = intervals
            self.minFaceDistance = minDist.isFinite && minDist > 1e-6 ? minDist : 0

            var xzNormals: [SIMD2<Float>] = []
            xzNormals.reserveCapacity(uniqueEdgeDirections.count)
            for edge in uniqueEdgeDirections {
                let lenSq = edge.x * edge.x + edge.z * edge.z
                guard lenSq > 1e-8 else { continue }
                let invLen = 1 / sqrtf(lenSq)
                let normal = SIMD2<Float>(-edge.z * invLen, edge.x * invLen)
                if !xzNormals.contains(where: { abs(simd_dot($0, normal)) > 0.999 }) {
                    xzNormals.append(normal)
                }
            }
            var xzIntervals: [SIMD2<Float>] = []
            xzIntervals.reserveCapacity(xzNormals.count)
            for normal in xzNormals {
                let interval = Self.project(vertices, onto: SIMD3<Float>(normal.x, 0, normal.y))
                xzIntervals.append(SIMD2<Float>(interval.min, interval.max))
            }
            self.xzEdgeNormals = xzNormals
            self.xzEdgeIntervals = xzIntervals
        }

        private static func project(_ vertices: [SIMD3<Float>], onto direction: SIMD3<Float>) -> (min: Float, max: Float) {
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

        static func == (lhs: Storage, rhs: Storage) -> Bool {
            if lhs === rhs { return true }
            return lhs.vertices == rhs.vertices
                && lhs.faceNormals == rhs.faceNormals
                && lhs.edgeDirections == rhs.edgeDirections
        }
    }

    private let storage: Storage

    var vertices: [SIMD3<Float>] { storage.vertices }
    var faceNormals: [SIMD3<Float>] { storage.faceNormals }
    var faceIntervals: [SIMD2<Float>] { storage.faceIntervals }
    var edgeDirections: [SIMD3<Float>] { storage.edgeDirections }
    var xzEdgeNormals: [SIMD2<Float>] { storage.xzEdgeNormals }
    var xzEdgeIntervals: [SIMD2<Float>] { storage.xzEdgeIntervals }
    var centroid: SIMD3<Float> { storage.centroid }
    var minFaceDistance: Float { storage.minFaceDistance }
    var localMin: SIMD3<Float> { storage.localMin }
    var localMax: SIMD3<Float> { storage.localMax }

    init(vertices: [SIMD3<Float>], faceNormals: [SIMD3<Float>], edgeDirections: [SIMD3<Float>]) {
        self.storage = Storage(
            vertices: vertices,
            uniqueFaceNormals: DesignConvexSAT.deduplicatedUnitAxes(faceNormals),
            uniqueEdgeDirections: DesignConvexSAT.deduplicatedUnitAxes(edgeDirections)
        )
    }

    init(vertices: [SIMD3<Float>], uniqueFaceNormals: [SIMD3<Float>], uniqueEdgeDirections: [SIMD3<Float>]) {
        self.storage = Storage(
            vertices: vertices,
            uniqueFaceNormals: uniqueFaceNormals,
            uniqueEdgeDirections: uniqueEdgeDirections
        )
    }

    /// Projection interval `(min, max)` of local vertices onto `direction`.
    func projectedInterval(onto direction: SIMD3<Float>) -> (min: Float, max: Float) {
        let verts = storage.vertices
        guard let first = verts.first else { return (0, 0) }
        var lo = simd_dot(first, direction)
        var hi = lo
        for i in 1..<verts.count {
            let p = simd_dot(verts[i], direction)
            if p < lo { lo = p }
            if p > hi { hi = p }
        }
        return (lo, hi)
    }

    /// World hull for local geometry rotated by `orientation` and offset by `origin`.
    /// O(1) with zero heap allocations: stores the shared local hull plus pose transform.
    func placed(origin: SIMD3<Float>, orientation: simd_quatf) -> DesignConvexHull {
        DesignConvexHull(local: self, effectiveOrigin: origin, orientation: orientation, scale: 1)
    }
}

/// Bounded, thread-safe memo for pure geometry derived from a hashable key.
/// When full it is simply cleared; entries are cheap to rebuild.
nonisolated final class DesignGeometryCache<Key: Hashable & Sendable, Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private let capacity: Int
    private var storage: [Key: Value] = [:]

    init(capacity: Int) {
        self.capacity = capacity
    }

    func value(for key: Key, make: () -> Value) -> Value {
        lock.lock()
        let cached = storage[key]
        lock.unlock()
        if let cached { return cached }

        let made = make()
        lock.lock()
        if storage.count >= capacity {
            storage.removeAll(keepingCapacity: true)
        }
        storage[key] = made
        lock.unlock()
        return made
    }
}
