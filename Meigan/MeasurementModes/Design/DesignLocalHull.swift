//
//  DesignLocalHull.swift
//  Meigan
//
//  Pose-independent convex hull in a shape's local frame, plus a small thread-safe
//  memo so each shape value builds its local geometry once and only transforms it per pose.
//

import Foundation
import simd

/// Convex hull in a shape's local frame. Face normals and edge directions are unit length
/// and deduplicated once, so placing the hull at a pose only rotates and translates.
nonisolated struct DesignLocalHull: Equatable, Sendable {
    let vertices: [SIMD3<Float>]
    let faceNormals: [SIMD3<Float>]
    let edgeDirections: [SIMD3<Float>]

    init(vertices: [SIMD3<Float>], faceNormals: [SIMD3<Float>], edgeDirections: [SIMD3<Float>]) {
        self.vertices = vertices
        self.faceNormals = DesignConvexSAT.deduplicatedUnitAxes(faceNormals)
        self.edgeDirections = DesignConvexSAT.deduplicatedUnitAxes(edgeDirections)
    }

    /// World hull for local geometry rotated by `orientation` and offset by `origin`.
    /// A rotation keeps the axes unique, so they are not deduplicated again.
    func placed(origin: SIMD3<Float>, orientation: simd_quatf) -> DesignConvexHull {
        DesignConvexHull(
            vertices: vertices.map { origin + simd_act(orientation, $0) },
            uniqueFaceNormals: faceNormals.map { simd_act(orientation, $0) },
            uniqueEdgeDirections: edgeDirections.map { simd_act(orientation, $0) }
        )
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
