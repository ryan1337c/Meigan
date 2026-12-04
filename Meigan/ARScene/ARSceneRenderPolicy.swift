//
//  ARSceneRenderPolicy.swift
//  Meigan
//
//  RealityKit render settings for a measuring/design app: turn off post-effects and
//  lighting that our unlit overlays do not use, and re-apply after every `session.run`
//  and every mode change so LiDAR reconstruction cannot restore them.
//

import ARKit
import RealityKit

enum ARSceneRenderPolicy {
    /// Visual-only flags. Collision, furniture occlusion (when enabled), and anti-aliasing are not touched.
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

    /// Scene-mesh occlusion stays on only in Design, where placed items should hide
    /// behind real furniture. Ruler and Flatten turn it off so measurement lines are
    /// not shaded by the mesh and the occlusion pass is skipped. Identify also turns
    /// it off: its HUD is a 2D overlay and it places no 3D content that needs hiding.
    static func meshOcclusionEnabled(for mode: ARFooterFeature) -> Bool {
        mode == .design
    }

    static func meshOcclusionEnabled(forModeRaw raw: String) -> Bool {
        meshOcclusionEnabled(for: ARFooterFeature(rawValue: raw) ?? .ruler)
    }

    static func apply(to arView: ARView, modeRaw: String) {
        apply(to: arView, mode: ARFooterFeature(rawValue: modeRaw) ?? .ruler)
    }

    static func apply(to arView: ARView, mode: ARFooterFeature) {
        arView.renderOptions.insert(disabledEffects)
        var options = arView.environment.sceneUnderstanding.options
        options.remove(.receivesLighting)
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            options.insert(.collision)
            if meshOcclusionEnabled(for: mode) {
                options.insert(.occlusion)
            } else {
                options.remove(.occlusion)
            }
        }
        arView.environment.sceneUnderstanding.options = options
    }
}
