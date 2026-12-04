//
//  DesignItemRenderer+OverlayClearance.swift
//  Meigan
//
//  Display-only camera-facing shift of Design wireframe edges so they clear the
//  LiDAR scene mesh. The fill stays at the measured pose; all edges share one
//  offset so the wireframe stays rigid and aligned.
//

import RealityKit
import simd

extension DesignItemRenderer {
    func applyOverlayEdgeClearance(to visual: RenderedItem, cameraWorld: SIMD3<Float>) {
        let rest = visual.edgeRestLocal
        guard !rest.isEmpty else { return }
        let rootWorld = visual.root.position(relativeTo: nil)
        let offsetWorld = OverlaySceneMeshClearance.uniformOffset(
            around: rootWorld,
            cameraWorld: cameraWorld,
            meshClearance: true
        )
        let offsetLocal: SIMD3<Float>
        if simd_length_squared(offsetWorld) < 1e-12 {
            offsetLocal = .zero
        } else {
            let destWorld = rootWorld + offsetWorld
            let destLocal = visual.root.convert(position: destWorld, from: nil)
            let originLocal = visual.root.convert(position: rootWorld, from: nil)
            offsetLocal = destLocal - originLocal
        }
        let count = min(visual.activeEdgeCount, rest.count, visual.edges.count)
        for i in 0..<count {
            var transform = rest[i]
            transform.translation += offsetLocal
            visual.edges[i].transform = transform
        }
    }
}
