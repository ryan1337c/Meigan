//
//  DesignRotationPush.swift
//  Meigan
//
//  Tells a sideways joystick push from a deliberate tilt. The joystick is free in every direction
//  and a thumb is never quite level, so turning something always tilts it a little as well.
//

import Foundation
import simd

nonisolated struct DesignRotationPush: Equatable, Sendable {
    /// A larger overall tilt than this is always kept, however far the selection was turned.
    static let maxDriftDegrees: Float = 3

    private let start: simd_quatf
    private var latest: simd_quatf
    /// Radians added up over the push, whichever way each step went.
    private var turned: Float = 0
    private var tilted: Float = 0

    init(from orientation: simd_quatf) {
        start = orientation
        latest = orientation
    }

    mutating func add(_ orientation: simd_quatf) {
        let step = orientation * latest.inverse
        turned += abs(Self.turnAngle(of: step))
        tilted += Self.tiltAngle(of: step)
        latest = orientation
    }

    /// `orientation` with the tilt from the start of the push, keeping its turn. `nil` if the push
    /// tilted more than it turned, so even a small tilt can be made with an upward or downward push,
    /// or if the tilt it ended with is too large to be drift.
    func withoutDrift(_ orientation: simd_quatf) -> simd_quatf? {
        let rotation = orientation * start.inverse
        guard turned >= tilted, Self.tiltAngle(of: rotation) <= Self.maxDriftDegrees * .pi / 180 else { return nil }
        return simd_normalize(DesignOrientation.upright(yaw: Self.turnAngle(of: rotation)) * start)
    }

    /// Angle about the vertical, in `-π...π`.
    private static func turnAngle(of rotation: simd_quatf) -> Float {
        let angle = 2 * atan2f(rotation.imag.y, rotation.real)
        return angle > .pi ? angle - 2 * .pi : angle < -.pi ? angle + 2 * .pi : angle
    }

    /// How far the vertical ends up from where it was.
    private static func tiltAngle(of rotation: simd_quatf) -> Float {
        let up = simd_act(rotation, SIMD3<Float>(0, 1, 0))
        return atan2f(simd_length(SIMD2(up.x, up.z)), up.y)
    }
}
