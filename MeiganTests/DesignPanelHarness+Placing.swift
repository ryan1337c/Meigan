//
//  DesignPanelHarness+Placing.swift
//  MeiganTests
//
//  Aiming the live preview and tapping +, with no AR frame (so no scene checks).
//

import CoreGraphics
import RealityKit
import simd
@testable import Meigan

extension DesignPanelHarness {
    /// Aims the preview at `target` from `camera`, as one frame of the AR update loop does.
    func aim(at target: SIMD3<Float>, from camera: SIMD3<Float>) {
        let up = SIMD3<Float>(0, 1, 0)
        let design = coordinator.designCoordinatorState
        if design.renderer == nil {
            design.renderer = DesignItemRenderer(in: ARView(frame: .zero))
        }
        coordinator.latestReticleSurfaceNormal = up
        DesignMeasurementMode(host: coordinator)
            .updateAfterReticle(reticleWorld: target, camWorld: camera, camUp: up)
    }

    /// Taps + with the reticle at `target`; returns the last item it added.
    @discardableResult
    func tapPlus(at target: SIMD3<Float>) -> DesignItem? {
        let session = coordinator.designCoordinatorState.session
        let countBefore = session.count
        coordinator.latestReticleSurfaceNormal = SIMD3<Float>(0, 1, 0)
        DesignMeasurementMode(host: coordinator).placeMark(at: target)
        return session.count > countBefore ? session.items.last : nil
    }
}
