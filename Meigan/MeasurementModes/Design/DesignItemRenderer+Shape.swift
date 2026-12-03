//
//  DesignItemRenderer+Shape.swift
//  Meigan
//
//  Adapts pure `DesignShape` geometry descriptors (mesh, local edge segments,
//  local bounds) onto RealityKit `RenderedItem` entities.
//

import Foundation
import RealityKit
import simd

extension DesignItemRenderer {
    /// Applies `shape`'s fill mesh, pooled edge segments, and centered prohibition icon
    /// onto `visual` in base-center local space (`Y in [0, height]`).
    func applyShape(
        _ shape: DesignShape,
        to visual: RenderedItem,
        edgeMaterial: UnlitMaterial,
        edgeMultiplier: Float = 1.0
    ) {
        let bounds = shape.localBounds
        applyFillMesh(for: shape, bounds: bounds, to: visual)
        applyEdgeSegments(
            shape.localEdgeSegments,
            thickness: DesignEdgeStyle.thickness(for: shape, multiplier: edgeMultiplier),
            edgeMaterial: edgeMaterial,
            to: visual
        )
        applyProhibitionIconLayout(bounds: bounds, to: visual)
    }

    private func applyFillMesh(
        for shape: DesignShape,
        bounds: DesignLocalBounds,
        to visual: RenderedItem
    ) {
        switch shape.meshDescriptor {
        case .unitBox:
            if visual.usesCustomFillMesh {
                visual.fill.model?.mesh = unitBoxMesh
                visual.usesCustomFillMesh = false
            }
            visual.appliedFillShape = shape
            visual.fill.position = bounds.center
            visual.fill.scale = bounds.extents

        case .indexedTriangles(let positions, let indices):
            if visual.usesCustomFillMesh, visual.appliedFillShape == shape {
                return
            }
            if let mesh = Self.generateTriangleMesh(positions: positions, indices: indices) {
                visual.fill.model?.mesh = mesh
                visual.usesCustomFillMesh = true
                visual.appliedFillShape = shape
                visual.fill.position = .zero
                visual.fill.scale = SIMD3<Float>(repeating: 1)
            }
        }
    }

    private func applyEdgeSegments(
        _ segments: [DesignEdgeSegment],
        thickness: Float,
        edgeMaterial: UnlitMaterial,
        to visual: RenderedItem
    ) {
        while visual.edges.count < segments.count {
            let edge = ModelEntity(mesh: unitBoxMesh, materials: [edgeMaterial])
            visual.root.addChild(edge)
            visual.edges.append(edge)
        }

        var activeCount = 0
        for segment in segments {
            let a = segment.start
            let b = segment.end
            let delta = b - a
            let len = simd_length(delta)
            guard len > 1e-5 else { continue }
            let edge = visual.edges[activeCount]
            activeCount += 1
            edge.model?.materials = [edgeMaterial]
            edge.position = (a + b) * 0.5
            edge.orientation = ARSceneView.Coordinator.quatAligningPositiveY(to: delta / len)
            edge.scale = SIMD3<Float>(thickness, len + thickness, thickness)
            edge.isEnabled = true
        }

        visual.activeEdgeCount = activeCount
        if activeCount < visual.edges.count {
            for idx in activeCount..<visual.edges.count {
                visual.edges[idx].isEnabled = false
            }
        }
    }

    private func applyProhibitionIconLayout(bounds: DesignLocalBounds, to visual: RenderedItem) {
        let extents = bounds.extents
        let minDim = min(extents.x, min(extents.y, extents.z))
        let iconRadius = min(
            Style.prohibitionMaxRadiusMeters,
            max(Style.prohibitionMinRadiusMeters, minDim * 0.22)
        )
        visual.prohibitionIcon.position = bounds.center
        visual.prohibitionIcon.scale = SIMD3<Float>(repeating: iconRadius)
    }

    private static func generateTriangleMesh(
        positions: [SIMD3<Float>],
        indices: [UInt32]
    ) -> MeshResource? {
        guard !positions.isEmpty, !indices.isEmpty else { return nil }
        var descriptor = MeshDescriptor(name: "DesignShapeMesh")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [descriptor])
    }
}
