//
//  DesignItem+Resting.swift
//  Meigan
//
//  How a (possibly tilted) Design Item rests on a support: its lowest rotated point
//  sits on the support height, and re-orienting keeps that contact height.
//

import Foundation
import simd

nonisolated extension DesignItem {
    var isUpright: Bool { DesignOrientation.isUpright(orientation) }

    /// Cosine of the lean from vertical: 1 when upright, 0 when lying on a side.
    var uprightness: Float { simd_act(orientation, SIMD3<Float>(0, 1, 0)).y }

    /// World height of the item's lowest point (its base when upright, a corner or edge when tilted).
    var lowestY: Float { DesignPlacementVolume(item: self).lowestY }

    /// `basePosition.y` that puts the lowest rotated point on a support at `surfaceY`.
    func restingBaseY(onSurfaceY surfaceY: Float) -> Float {
        let volume = DesignPlacementVolume(item: self)
        return surfaceY + volume.verticalHalfExtent - shape.localBounds.center.y
    }

    /// Same item with a new pose or shape; `id` is preserved.
    func with(
        shape: DesignShape? = nil,
        basePosition: SIMD3<Float>? = nil,
        orientation: simd_quatf? = nil,
        planeNormal: SIMD3<Float>? = nil
    ) -> DesignItem {
        DesignItem(
            id: id,
            shape: shape ?? self.shape,
            basePosition: basePosition ?? self.basePosition,
            orientation: orientation ?? self.orientation,
            planeNormal: planeNormal ?? self.planeNormal
        )
    }

    /// Rotates about the center's XZ while keeping the lowest point at `contactY`, so an item
    /// resting on a surface stays on it (pivot about the center, then settle vertically).
    func reoriented(to newOrientation: simd_quatf, contactY: Float) -> DesignItem {
        let turned = with(orientation: newOrientation)
        let baseY = turned.restingBaseY(onSurfaceY: contactY)
        return turned.with(basePosition: SIMD3<Float>(basePosition.x, baseY, basePosition.z))
    }

    /// Same pose with the lowest point moved onto `surfaceY` at the given XZ.
    func resting(atX x: Float, z: Float, onSurfaceY surfaceY: Float, normal: SIMD3<Float>) -> DesignItem {
        with(basePosition: SIMD3<Float>(x, restingBaseY(onSurfaceY: surfaceY), z), planeNormal: normal)
    }
}
