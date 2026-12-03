//
//  DesignPreviewPolicy.swift
//  Meigan
//
//  Pure rules for when the live Design ghost may be shown after a place,
//  so it does not stack on the newly committed box.
//

import Foundation
import simd

/// Pose at which the ghost preview is temporarily suppressed after a successful place.
nonisolated struct DesignPreviewSuppression: Equatable, Sendable {
    var basePosition: SIMD3<Float>
    var yaw: Float
    var dimensions: DesignDimensions
}

nonisolated enum DesignPreviewPolicy {
    /// Even a small item stays suppressed until the reticle has moved at least this far (8 cm).
    static let reshowMinDistanceMeters: Float = 0.08
    /// Extra outset around the placed footprint so the ghost stays hidden until clearly off the box.
    static let reshowFootprintOutsetMeters: Float = 0.02

    /// `true` when the reticle has moved off the suppressed item (outside its footprint
    /// and at least `reshowMinDistanceMeters` from the base centre).
    /// While suppressed, the Place button must not show "Doesn't fit here": the hidden
    /// ghost still occupies the new item's pose and would otherwise look blocked.
    static func shouldReshowPreview(
        reticleWorld: SIMD3<Float>,
        suppression: DesignPreviewSuppression
    ) -> Bool {
        let xz = SIMD2<Float>(reticleWorld.x, reticleWorld.z)
        let width = Float(suppression.dimensions.widthMeters) + 2 * reshowFootprintOutsetMeters
        let depth = Float(suppression.dimensions.depthMeters) + 2 * reshowFootprintOutsetMeters
        let footprint = DesignXZPolygon.rectangle(
            centerX: suppression.basePosition.x,
            centerZ: suppression.basePosition.z,
            width: width,
            depth: depth,
            yaw: suppression.yaw
        )
        if DesignSurfaceSnapper.contains(footprint, point: xz) {
            return false
        }
        let dx = xz.x - suppression.basePosition.x
        let dz = xz.y - suppression.basePosition.z
        return hypotf(dx, dz) > reshowMinDistanceMeters
    }
}
