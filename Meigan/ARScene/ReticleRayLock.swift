//
//  ReticleRayLock.swift
//  Meigan
//
//  Keeps the crosshair ring on the live screen-center camera ray. Only depth
//  along that ray is smoothed (plus surface tilt, which is applied separately)
//  so the ring cannot lag sideways off the dot when the camera moves.
//

import CoreGraphics
import Foundation
import simd

enum ReticleRayLock {
    /// Frame-to-frame depth jump beyond this means the aim crossed onto a
    /// different surface (or off an edge): snap instead of blending through air.
    static let snapDistanceMeters: Float = 0.1
    static let restAlpha: Float = 0.08
    static let velocityAlphaGain: Float = 0.42
    static let speedReferenceMetersPerSecond: Float = 0.5
    static let speedFilterAlpha: Float = 0.35
    /// Ignore layout transients (`ARView(frame: .zero)` and early auto-layout).
    static let minimumViewDimension: CGFloat = 64

    static func isSettledViewSize(_ size: CGSize) -> Bool {
        size.width >= minimumViewDimension && size.height >= minimumViewDimension
    }

    /// Positive distance along `direction` from `origin` to `point` (0 if behind the camera).
    static func depthAlongRay(
        origin: SIMD3<Float>,
        direction: SIMD3<Float>,
        point: SIMD3<Float>
    ) -> Float {
        let dir = simd_normalize(direction)
        return max(0, simd_dot(point - origin, dir))
    }

    static func worldPosition(
        rayOrigin: SIMD3<Float>,
        rayDirection: SIMD3<Float>,
        depth: Float
    ) -> SIMD3<Float> {
        rayOrigin + simd_normalize(rayDirection) * depth
    }

    /// Velocity-adaptive low-pass on scalar depth. First sample and jumps larger
    /// than `snapDistanceMeters` snap immediately.
    static func blendDepth(
        previous: Float?,
        target: Float,
        dt: Float,
        previousRaw: Float?,
        smoothedSpeed: Float
    ) -> (depth: Float, smoothedSpeed: Float) {
        guard let previous else {
            return (target, 0)
        }
        let clampedDt = min(max(dt, 0.001), 0.1)
        if abs(target - previous) > snapDistanceMeters {
            return (target, smoothedSpeed)
        }
        let rawStep = previousRaw.map { abs(target - $0) } ?? 0
        let instantSpeed = rawStep / clampedDt
        let newSpeed = simd_mix(smoothedSpeed, instantSpeed, speedFilterAlpha)
        let speed = max(newSpeed, abs(target - previous) / clampedDt)
        let velocityFactor = min(speed / speedReferenceMetersPerSecond, 1)
        let alpha = restAlpha + velocityFactor * velocityAlphaGain
        let t = 1 - pow(1 - alpha, clampedDt * 60)
        return (simd_mix(previous, target, t), newSpeed)
    }
}
