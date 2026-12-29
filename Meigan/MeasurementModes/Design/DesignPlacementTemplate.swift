//
//  DesignPlacementTemplate.swift
//  Meigan
//
//  What the live preview shows and + places next: a shape and the tilt it keeps. Its heading
//  and position come from where the camera is aiming.
//

import Foundation
import simd

nonisolated struct DesignPlacementTemplate: Equatable, Sendable {
    static let uprightTilt = DesignOrientation.upright(yaw: 0)

    var shape: DesignShape
    /// Orientation with the heading taken out.
    var tilt: simd_quatf

    init(shape: DesignShape, tilt: simd_quatf = uprightTilt) {
        self.shape = shape
        self.tilt = tilt
    }

    init(copying item: DesignItem) {
        self.init(shape: item.shape, tilt: DesignOrientation.upright(yaw: -item.yaw) * item.orientation)
    }

    /// A new item turned to `heading` (radians about world `+Y`), with its lowest point on `surfacePoint`.
    func item(on surfacePoint: SIMD3<Float>, heading: Float, planeNormal: SIMD3<Float>) -> DesignItem {
        DesignItem(
            shape: shape,
            basePosition: surfacePoint,
            orientation: DesignOrientation.upright(yaw: heading) * tilt,
            planeNormal: planeNormal
        ).resting(atX: surfacePoint.x, z: surfacePoint.z, onSurfaceY: surfacePoint.y, normal: planeNormal)
    }
}
