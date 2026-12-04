//
//  DesignMergedEdgeMesh.swift
//  Meigan
//
//  One RealityKit mesh holding every edge of a shape, each edge drawn as the same thin
//  square bar the pooled edge entities use. Curved shapes have dozens of rim segments, so a
//  single merged entity replaces one entity (and one draw call) per segment.
//

import Foundation
import RealityKit
import simd

final class DesignMergedEdgeMeshCache {
    private struct Key: Hashable {
        let shape: DesignShape
        let thickness: Float
    }

    private static let capacity = 16
    private var meshes: [Key: MeshResource] = [:]

    /// Merged edge mesh for `shape` at `thickness`, built once per pair.
    func mesh(for shape: DesignShape, thickness: Float) -> MeshResource? {
        let key = Key(shape: shape, thickness: thickness)
        if let cached = meshes[key] { return cached }
        guard let mesh = Self.makeMesh(segments: shape.localEdgeSegments, thickness: thickness) else { return nil }
        if meshes.count >= Self.capacity {
            meshes.removeAll(keepingCapacity: true)
        }
        meshes[key] = mesh
        return mesh
    }

    /// Unit-cube corners (`index = x * 4 + y * 2 + z`) and outward counter-clockwise triangles.
    private static let cubeCorners: [SIMD3<Float>] = (0..<8).map { index in
        SIMD3<Float>(Float((index >> 2) & 1), Float((index >> 1) & 1), Float(index & 1)) - 0.5
    }
    private static let cubeIndices: [UInt32] = [
        4, 6, 7, 4, 7, 5, 0, 1, 3, 0, 3, 2, 2, 3, 7, 2, 7, 6,
        0, 4, 5, 0, 5, 1, 1, 5, 7, 1, 7, 3, 0, 2, 6, 0, 6, 4
    ]

    /// Each segment becomes a bar centered on its midpoint, aligned to it, sized
    /// `thickness × (length + thickness) × thickness`, matching a scaled pooled edge.
    private static func makeMesh(segments: [DesignEdgeSegment], thickness: Float) -> MeshResource? {
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        positions.reserveCapacity(segments.count * cubeCorners.count)
        indices.reserveCapacity(segments.count * cubeIndices.count)

        for segment in segments {
            let delta = segment.end - segment.start
            let length = simd_length(delta)
            guard length > 1e-5 else { continue }
            let center = (segment.start + segment.end) * 0.5
            let rotation = ARSceneView.Coordinator.quatAligningPositiveY(to: delta / length)
            let size = SIMD3<Float>(thickness, length + thickness, thickness)
            let base = UInt32(positions.count)
            positions.append(contentsOf: cubeCorners.map { center + simd_act(rotation, $0 * size) })
            indices.append(contentsOf: cubeIndices.map { base + $0 })
        }
        guard !positions.isEmpty else { return nil }

        var descriptor = MeshDescriptor(name: "DesignMergedEdges")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [descriptor])
    }
}
