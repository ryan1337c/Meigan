//
//  DesignMeshTriangleCache.swift
//  Meigan
//
//  World-space triangles of each LiDAR mesh anchor update, transformed once and grouped into
//  small chunks with bounds, so a fit check only visits triangles near the candidate instead
//  of re-reading and re-transforming the whole anchor every time.
//

import ARKit
import Foundation
import simd

/// World-space triangles of one `ARMeshGeometry` under one anchor transform, in original order.
struct DesignMeshTriangles {
    private struct Chunk {
        let min: SIMD3<Float>
        let max: SIMD3<Float>
        let triangles: Range<Int>
    }

    private static let trianglesPerChunk = 64

    /// Face count of the source geometry (including any skipped invalid faces).
    let sourceFaceCount: Int
    /// Three world-space vertices per triangle.
    private let vertices: [SIMD3<Float>]
    private let chunks: [Chunk]

    init?(geometry: ARMeshGeometry, transform t: simd_float4x4) {
        let faces = geometry.faces
        let source = geometry.vertices
        guard faces.primitiveType == .triangle,
              faces.indexCountPerPrimitive == 3,
              faces.count > 0,
              source.count > 0
        else { return nil }

        let vBase = source.buffer.contents().advanced(by: source.offset)
        let fBase = faces.buffer.contents()
        let bytesPerIndex = faces.bytesPerIndex
        func faceIndex(_ offset: Int) -> Int {
            bytesPerIndex == 4
                ? Int(fBase.loadUnaligned(fromByteOffset: offset * 4, as: UInt32.self))
                : Int(fBase.loadUnaligned(fromByteOffset: offset * 2, as: UInt16.self))
        }
        func vertexWorld(_ index: Int) -> SIMD3<Float> {
            let local = Self.readFloat3(from: vBase, byteOffset: index * source.stride)
            let w = t * SIMD4<Float>(local.x, local.y, local.z, 1)
            return SIMD3<Float>(w.x, w.y, w.z)
        }

        var vertices: [SIMD3<Float>] = []
        vertices.reserveCapacity(faces.count * 3)
        for face in 0..<faces.count {
            let i0 = faceIndex(face * 3)
            let i1 = faceIndex(face * 3 + 1)
            let i2 = faceIndex(face * 3 + 2)
            guard i0 < source.count, i1 < source.count, i2 < source.count else { continue }
            vertices.append(vertexWorld(i0))
            vertices.append(vertexWorld(i1))
            vertices.append(vertexWorld(i2))
        }

        self.init(vertices: vertices, sourceFaceCount: faces.count)
    }

    /// - Parameter vertices: Three world-space vertices per triangle.
    init(vertices: [SIMD3<Float>], sourceFaceCount: Int) {
        var chunks: [Chunk] = []
        let triangleCount = vertices.count / 3
        var start = 0
        while start < triangleCount {
            let end = min(start + Self.trianglesPerChunk, triangleCount)
            var lo = vertices[start * 3]
            var hi = lo
            for v in vertices[(start * 3)..<(end * 3)] {
                lo = simd_min(lo, v)
                hi = simd_max(hi, v)
            }
            chunks.append(Chunk(min: lo, max: hi, triangles: start..<end))
            start = end
        }

        self.sourceFaceCount = sourceFaceCount
        self.vertices = vertices
        self.chunks = chunks
    }

    /// Visits triangles in chunks whose bounds overlap `[boundsMin, boundsMax]`, in original
    /// order, and returns `true` as soon as `matches` does.
    func containsTriangle(
        overlappingMin boundsMin: SIMD3<Float>,
        max boundsMax: SIMD3<Float>,
        where matches: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>) -> Bool
    ) -> Bool {
        for chunk in chunks
        where DesignCollisionGeometry.aabbsOverlap(minA: chunk.min, maxA: chunk.max, minB: boundsMin, maxB: boundsMax) {
            for triangle in chunk.triangles {
                let base = triangle * 3
                if matches(vertices[base], vertices[base + 1], vertices[base + 2]) { return true }
            }
        }
        return false
    }

    @inline(__always)
    static func readFloat3(from base: UnsafeRawPointer, byteOffset: Int) -> SIMD3<Float> {
        let x = base.loadUnaligned(fromByteOffset: byteOffset, as: Float.self)
        let y = base.loadUnaligned(fromByteOffset: byteOffset + 4, as: Float.self)
        let z = base.loadUnaligned(fromByteOffset: byteOffset + 8, as: Float.self)
        return SIMD3<Float>(x, y, z)
    }
}

/// Per-anchor cache of `DesignMeshTriangles`. ARKit replaces `ARMeshGeometry` on every anchor
/// update, so holding the instance (plus the transform) keys an entry to that exact update.
final class DesignMeshTriangleCache {
    private struct Entry {
        let geometry: ARMeshGeometry
        let transform: simd_float4x4
        let triangles: DesignMeshTriangles?
    }

    private var entries: [UUID: Entry] = [:]

    func triangles(for anchor: ARMeshAnchor) -> DesignMeshTriangles? {
        let geometry = anchor.geometry
        let transform = anchor.transform
        if let cached = entries[anchor.identifier], cached.geometry === geometry, cached.transform == transform {
            return cached.triangles
        }
        let built = DesignMeshTriangles(geometry: geometry, transform: transform)
        entries[anchor.identifier] = Entry(geometry: geometry, transform: transform, triangles: built)
        return built
    }

    /// Drops entries for anchors no longer in the session.
    func prune(keeping activeIDs: Set<UUID>) {
        guard entries.count > activeIDs.count else { return }
        entries = entries.filter { activeIDs.contains($0.key) }
    }
}
