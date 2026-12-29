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
    var orientation: simd_quatf
    var shape: DesignShape

    init(item: DesignItem) {
        self.init(basePosition: item.basePosition, orientation: item.orientation, shape: item.shape)
    }

    init(basePosition: SIMD3<Float>, orientation: simd_quatf, shape: DesignShape) {
        self.basePosition = basePosition
        self.orientation = orientation
        self.shape = shape
    }

    init(basePosition: SIMD3<Float>, yaw: Float, dimensions: DesignDimensions) {
        self.init(basePosition: basePosition, orientation: DesignOrientation.upright(yaw: yaw), shape: .box(dimensions))
    }
}

nonisolated enum DesignPreviewPolicy {
    /// Even a small item stays suppressed until the reticle has moved at least this far (8 cm).
    static let reshowMinDistanceMeters: Float = 0.08
    /// Extra outset around the placed footprint so the ghost stays hidden until clearly off the item.
    static let reshowFootprintOutsetMeters: Float = 0.02

    /// `true` when the reticle has moved off the suppressed item (outside its outset footprint
    /// and at least `reshowMinDistanceMeters` from the base centre).
    /// While suppressed, the Place button must not show "Doesn't fit here": the hidden
    /// ghost still occupies the new item's pose and would otherwise look blocked.
    static func shouldReshowPreview(
        reticleWorld: SIMD3<Float>,
        suppression: DesignPreviewSuppression
    ) -> Bool {
        let xz = SIMD2<Float>(reticleWorld.x, reticleWorld.z)
        let pose = DesignItemPose(basePosition: suppression.basePosition, orientation: suppression.orientation)
        let footprint = suppression.shape.footprint(at: pose)
        if contains(footprint, outsetBy: reshowFootprintOutsetMeters, point: xz) {
            return false
        }
        let dx = xz.x - suppression.basePosition.x
        let dz = xz.y - suppression.basePosition.z
        return hypotf(dx, dz) > reshowMinDistanceMeters
    }

    /// True when `point` lies inside `polygon` expanded outward by `outset` along each edge normal.
    private static func contains(
        _ polygon: DesignXZPolygon,
        outsetBy outset: Float,
        point: SIMD2<Float>
    ) -> Bool {
        let vertices = polygon.vertices
        let count = vertices.count
        guard count >= 3 else { return false }

        var signedArea: Float = 0
        for i in 0..<count {
            let a = vertices[i]
            let b = vertices[(i + 1) % count]
            signedArea += a.x * b.y - b.x * a.y
        }
        let ccw = signedArea >= 0

        for i in 0..<count {
            let a = vertices[i]
            let b = vertices[(i + 1) % count]
            let edge = b - a
            var outward = SIMD2<Float>(edge.y, -edge.x)
            if !ccw { outward = -outward }
            let len = simd_length(outward)
            guard len > 1e-8 else { continue }
            outward /= len
            if simd_dot(outward, point - a) > outset + 1e-6 {
                return false
            }
        }
        return true
    }
}
