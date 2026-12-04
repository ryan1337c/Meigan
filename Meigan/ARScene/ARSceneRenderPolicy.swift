//
//  ARSceneRenderPolicy.swift
//  Meigan
//
//  RealityKit render settings for a measuring/design app: turn off post-effects and
//  lighting that our unlit overlays do not use, and re-apply after every `session.run`
//  so LiDAR reconstruction cannot restore them.
//

import RealityKit

enum ARSceneRenderPolicy {
    /// Visual-only flags. Collision, furniture occlusion, and anti-aliasing are not touched.
    static let disabledEffects: ARView.RenderOptions = [
        .disableGroundingShadows,
        .disableMotionBlur,
        .disableDepthOfField,
        .disableCameraGrain,
        .disableHDR,
        .disableAREnvironmentLighting,
        .disablePersonOcclusion,
        .disableFaceMesh,
    ]

    static func apply(to arView: ARView) {
        arView.renderOptions.insert(disabledEffects)
        // Scene-mesh lighting shadows are LiDAR-only visuals; keep .collision and .occlusion.
        arView.environment.sceneUnderstanding.options.remove(.receivesLighting)
    }
}
