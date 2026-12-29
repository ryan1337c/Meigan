//
//  DesignOrientation.swift
//  Meigan
//
//  Pure orientation math for Design Items: pitch / yaw / roll ↔ quaternion,
//  upright tests, and the soft 15° snap that tilt settles on after a joystick push.
//  The quaternion is the source of truth; Euler angles exist for display and typing.
//

import Foundation
import simd

/// Pitch (about local `+X`, side-to-side), yaw (about world `+Y`), and roll
/// (about local `+Z`, front-to-back), in radians. Composed as `yaw · pitch · roll`.
nonisolated struct DesignEulerAngles: Equatable, Sendable {
    var pitch: Float
    var yaw: Float
    var roll: Float

    static let zero = DesignEulerAngles(pitch: 0, yaw: 0, roll: 0)

    subscript(axis: DesignRotationAxis) -> Float {
        get {
            switch axis {
            case .pitch: return pitch
            case .yaw: return yaw
            case .roll: return roll
            }
        }
        set {
            switch axis {
            case .pitch: pitch = newValue
            case .yaw: yaw = newValue
            case .roll: roll = newValue
            }
        }
    }
}

/// The three rotation axes shown in the edit panel.
nonisolated enum DesignRotationAxis: String, CaseIterable, Identifiable, Sendable {
    case pitch
    case yaw
    case roll

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pitch: return "Pitch"
        case .yaw: return "Yaw"
        case .roll: return "Roll"
        }
    }

    /// Allowed range in degrees. Pitch stops at ±90° so the Euler decomposition stays unique.
    var degreeRange: ClosedRange<Double> {
        self == .pitch ? -90...90 : -180...180
    }
}

nonisolated enum DesignOrientation {
    /// An item counts as upright when its local `+Y` is within this angle of world `+Y` (~0.5°).
    static let uprightToleranceRadians: Float = 0.01
    /// Snap step and capture band for the soft snap.
    static let softSnapStepDegrees: Float = 15
    static let softSnapToleranceDegrees: Float = 3

    static func upright(yaw: Float) -> simd_quatf {
        simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
    }

    static func quaternion(from euler: DesignEulerAngles) -> simd_quatf {
        let qYaw = simd_quatf(angle: euler.yaw, axis: SIMD3<Float>(0, 1, 0))
        let qPitch = simd_quatf(angle: euler.pitch, axis: SIMD3<Float>(1, 0, 0))
        let qRoll = simd_quatf(angle: euler.roll, axis: SIMD3<Float>(0, 0, 1))
        return simd_normalize(qYaw * qPitch * qRoll)
    }

    /// Inverse of `quaternion(from:)`; at ±90° pitch, roll folds into yaw.
    static func euler(of orientation: simd_quatf) -> DesignEulerAngles {
        let m = simd_float3x3(simd_normalize(orientation))
        // m[col][row]; for R = Ry·Rx·Rz: r12 = -sin(p), r02 = sin(y)cos(p), r22 = cos(y)cos(p),
        // r10 = cos(p)sin(r), r11 = cos(p)cos(r).
        let r12 = m[2][1]
        let sinPitch = min(1, max(-1, -r12))
        let pitch = asinf(sinPitch)
        if abs(sinPitch) > 0.9999 {
            let yaw = atan2f(-m[0][2], m[0][0])
            return DesignEulerAngles(pitch: pitch, yaw: yaw, roll: 0)
        }
        let yaw = atan2f(m[2][0], m[2][2])
        let roll = atan2f(m[0][1], m[1][1])
        return DesignEulerAngles(pitch: pitch, yaw: yaw, roll: roll)
    }

    static func isUpright(_ orientation: simd_quatf) -> Bool {
        simd_act(orientation, SIMD3<Float>(0, 1, 0)).y >= cosf(uprightToleranceRadians)
    }

    /// Normalized quaternion, or identity when `orientation` is degenerate or non-finite.
    static func sanitized(_ orientation: simd_quatf) -> simd_quatf {
        let v = orientation.vector
        let len = simd_length(v)
        guard len.isFinite, len > 1e-6 else { return simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) }
        return simd_quatf(vector: v / len)
    }

    /// Wraps an angle in degrees to `(-180, 180]`.
    static func wrappedDegrees(_ degrees: Float) -> Float {
        var value = degrees.truncatingRemainder(dividingBy: 360)
        if value > 180 { value -= 360 }
        if value <= -180 { value += 360 }
        return value
    }

    /// Pulls `degrees` onto the nearest multiple of `softSnapStepDegrees` when within the capture band.
    static func softSnapped(degrees: Float) -> Float {
        let nearest = (degrees / softSnapStepDegrees).rounded() * softSnapStepDegrees
        return abs(degrees - nearest) <= softSnapToleranceDegrees ? nearest : degrees
    }

    /// `orientation` with pitch and roll pulled onto nearby 15° steps, keeping the heading.
    static func settledTilt(_ orientation: simd_quatf) -> simd_quatf {
        let current = euler(of: orientation)
        let pitch = softSnapped(degrees: current.degrees(.pitch))
        let roll = softSnapped(degrees: current.degrees(.roll))
        return quaternion(from: DesignEulerAngles(degrees: pitch, current.degrees(.yaw), roll))
    }
}

nonisolated extension DesignEulerAngles {
    init(degrees pitch: Float, _ yaw: Float, _ roll: Float) {
        self.init(pitch: pitch * .pi / 180, yaw: yaw * .pi / 180, roll: roll * .pi / 180)
    }

    func degrees(_ axis: DesignRotationAxis) -> Float {
        self[axis] * 180 / .pi
    }
}
