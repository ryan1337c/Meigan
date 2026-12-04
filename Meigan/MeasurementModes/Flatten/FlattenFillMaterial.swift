//
//  FlattenFillMaterial.swift
//  Meigan
//
//  The translucent teal material used by Flatten's fill polygon, plus a one-time warm-up that
//  makes RealityKit compile its transparent-unlit shader pipeline when the camera starts instead
//  of mid-scan (profiling showed a ~300 ms main-thread hitch on the first Flatten fill).
//

import RealityKit
import UIKit

enum FlattenFillMaterial {
    /// On LiDAR, lift the fill this far along the camera-facing normal so it is not
    /// z-fighting with or occluded by the scene-reconstruction mesh (which sits on
    /// the same plane as the four corners). Non-LiDAR has no such mesh, so no lift.
    static let lidarSurfaceLiftMeters: Float = 0.015

    /// iOS 17+ RealityKit can ignore `material.blending = .transparent(opacity:)` when the tint
    /// color is fully opaque; encode alpha directly on the tint so the fill is always translucent.
    static func make() -> UnlitMaterial {
        var material = UnlitMaterial()
        material.color = .init(tint: UIColor.systemTeal.withAlphaComponent(0.3))
        material.blending = .transparent(opacity: .init(floatLiteral: 1.0))
        if #available(iOS 18.0, *) {
            material.faceCulling = .none
        }
        return material
    }

    /// How long the warm-up entity stays in the scene: long enough for several rendered frames.
    static let prewarmDuration: TimeInterval = 0.5

    /// Draws a tiny, effectively invisible fill-style triangle in front of the camera for a few
    /// frames, then removes it. Uses the same mesh layout and material as the real fill so the
    /// pipeline RealityKit compiles here is the one Flatten reuses later.
    static func prewarm(in arView: ARView) {
        guard let entity = makeWarmupEntity() else { return }
        let anchor = AnchorEntity(.camera)
        entity.position = [0, 0, -0.5]
        anchor.addChild(entity)
        arView.scene.addAnchor(anchor)

        DispatchQueue.main.asyncAfter(deadline: .now() + prewarmDuration) { [weak anchor] in
            anchor?.removeFromParent()
        }
    }

    private static func makeWarmupEntity() -> ModelEntity? {
        let size: Float = 0.0005
        var descriptor = MeshDescriptor(name: "FlattenFillWarmup")
        descriptor.positions = MeshBuffers.Positions([[0, 0, 0], [size, 0, 0], [0, size, 0]])
        descriptor.primitives = .triangles([0, 1, 2])
        guard let mesh = try? MeshResource.generate(from: [descriptor]) else { return nil }
        return ModelEntity(mesh: mesh, materials: [make()])
    }
}
