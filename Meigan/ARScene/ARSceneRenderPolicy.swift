//
//  ARSceneRenderPolicy.swift
//  Meigan
//
//  RealityKit render settings for a measuring/design app: turn off post-effects and
//  lighting that our unlit overlays do not use, and re-apply after every `session.run`,
//  every mode change, and (once each) on a session's first frame and first mesh anchor
//  so LiDAR reconstruction cannot restore them. Writes happen only when a value differs.
//

import ARKit
import RealityKit

enum ARSceneRenderPolicy {
    typealias SceneUnderstandingOptions = ARView.Environment.SceneUnderstanding.Options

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

    /// The scene-understanding options this policy wants for `mode`, given the current ones.
    static func desiredSceneUnderstandingOptions(
        from current: SceneUnderstandingOptions,
        mode: ARFooterFeature,
        supportsSceneMesh: Bool
    ) -> SceneUnderstandingOptions {
        var options = current
        options.remove(.receivesLighting)
        if supportsSceneMesh {
            options.insert(.collision)
            if meshOcclusionEnabled(for: mode) {
                options.insert(.occlusion)
            } else {
                options.remove(.occlusion)
            }
        }
        return options
    }

    @discardableResult
    static func apply(to arView: ARView, modeRaw: String) -> Bool {
        apply(to: arView, mode: ARFooterFeature(rawValue: modeRaw) ?? .ruler)
    }

    /// Returns true when RealityKit's state differed and something was written.
    @discardableResult
    static func apply(to arView: ARView, mode: ARFooterFeature) -> Bool {
        var changed = false
        if !arView.renderOptions.isSuperset(of: disabledEffects) {
            arView.renderOptions.insert(disabledEffects)
            changed = true
        }
        let current = arView.environment.sceneUnderstanding.options
        let desired = desiredSceneUnderstandingOptions(
            from: current,
            mode: mode,
            supportsSceneMesh: ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)
        )
        if desired != current {
            arView.environment.sceneUnderstanding.options = desired
            changed = true
        }
        return changed
    }
}
