//
//  DesignJoystickRotation.swift
//  Meigan
//
//  Pure maths for the rotation joystick: finger travel → deflection → a small world-space
//  rotation for one time step. It knows nothing about what is being rotated.
//

import CoreGraphics
import Foundation
import simd

/// Deflection is a vector inside the unit circle: `+x` is right, `+y` is up (away from the viewer).
nonisolated enum DesignJoystickRotation {
    /// Share of the travel around the centre that does nothing.
    static let deadZone: Float = 0.12
    /// Speeds at full deflection.
    static let turnDegreesPerSecond: Float = 120
    static let tiltDegreesPerSecond: Float = 90

    /// Converts finger travel in points (screen `+y` is down) to a deflection, clamped to the rim.
    static func deflection(translation: CGSize, travel: CGFloat) -> SIMD2<Float> {
        guard travel > 0 else { return .zero }
        let raw = SIMD2<Float>(Float(translation.width / travel), Float(-translation.height / travel))
        let length = simd_length(raw)
        return length > 1 ? raw / length : raw
    }

    static func isRotating(_ deflection: SIMD2<Float>) -> Bool {
        simd_length(deflection) > deadZone
    }

    /// World-space rotation to apply on top of the current orientation after `elapsed` seconds.
    ///
    /// Turn and tilt are combined into one angular velocity, so a held push gives the same
    /// result however the time is divided into frames.
    /// - Parameter screenRight: the camera's horizontal right axis (unit length).
    static func increment(deflection: SIMD2<Float>, screenRight: SIMD3<Float>, elapsed: Float) -> simd_quatf {
        let speed = speedFraction(deflection)
        // Rotating about screen-right by a positive angle brings the top closer, so up is negative.
        let degreesPerSecond = SIMD3<Float>(0, 1, 0) * (speed.x * turnDegreesPerSecond)
            - screenRight * (speed.y * tiltDegreesPerSecond)
        let rate = simd_length(degreesPerSecond)
        guard rate > 0, elapsed > 0 else { return simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) }
        return simd_quatf(angle: rate * elapsed * .pi / 180, axis: degreesPerSecond / rate)
    }

    /// Deflection rescaled so speed starts from zero at the edge of the dead zone.
    private static func speedFraction(_ deflection: SIMD2<Float>) -> SIMD2<Float> {
        let length = simd_length(deflection)
        guard length > deadZone else { return .zero }
        return deflection / length * ((min(length, 1) - deadZone) / (1 - deadZone))
    }
}
