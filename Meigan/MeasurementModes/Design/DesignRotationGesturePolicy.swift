//
//  DesignRotationGesturePolicy.swift
//  Meigan
//
//  Pure rules for the two-finger rotate gesture: a twist turns the item (yaw) and
//  sliding both fingers tilts it like a trackball (vertical = pitch, horizontal = roll).
//  Each gesture locks to whichever motion clearly leads once it leaves a small dead zone.
//

import Foundation
import simd

nonisolated enum DesignRotationGestureMode: Equatable, Sendable {
    case undecided
    case twist
    case tilt
}

/// Per-gesture dead zone and axis-dominance lock between twist and tilt.
nonisolated struct DesignRotationGestureArbiter: Equatable, Sendable {
    /// Finger rotation needed before a twist can win (~7°).
    static let twistDeadZoneRadians: Float = 0.12
    /// Two-finger slide needed before a tilt can win.
    static let tiltDeadZonePoints: Float = 14

    private(set) var mode: DesignRotationGestureMode = .undecided

    /// Feeds cumulative twist and slide; returns the locked mode (or `.undecided` inside the dead zone).
    @discardableResult
    mutating func update(twistRadians: Float, slidePoints: SIMD2<Float>) -> DesignRotationGestureMode {
        guard mode == .undecided else { return mode }
        let twistProgress = abs(twistRadians) / Self.twistDeadZoneRadians
        let tiltProgress = simd_length(slidePoints) / Self.tiltDeadZonePoints
        guard max(twistProgress, tiltProgress) >= 1 else { return .undecided }
        mode = twistProgress >= tiltProgress ? .twist : .tilt
        return mode
    }
}

nonisolated enum DesignTiltPolicy {
    /// Degrees of tilt per screen point of two-finger slide.
    static let degreesPerPoint: Float = 0.35

    /// Target orientation for a slide measured from where the tilt locked in.
    /// Sliding down tips the top toward the viewer (pitch +); sliding right tips it right (roll −).
    /// Pitch and roll soft-snap to 15° steps, so upright is easy to find again.
    static func orientation(from start: simd_quatf, slidePoints: SIMD2<Float>) -> simd_quatf {
        let startEuler = DesignOrientation.euler(of: start)
        let pitchDegrees = startEuler.degrees(.pitch) + slidePoints.y * degreesPerPoint
        let rollDegrees = startEuler.degrees(.roll) - slidePoints.x * degreesPerPoint
        let pitch = min(90, max(-90, DesignOrientation.softSnapped(degrees: pitchDegrees)))
        let roll = DesignOrientation.softSnapped(degrees: DesignOrientation.wrappedDegrees(rollDegrees))
        return DesignOrientation.quaternion(
            from: DesignEulerAngles(degrees: pitch, startEuler.degrees(.yaw), roll)
        )
    }
}

nonisolated extension DesignTwistPolicy {
    /// Turns `start` about world `+Y` by the gained twist, preserving any tilt.
    static func orientation(from start: simd_quatf, gestureRotation: Float) -> simd_quatf {
        let yawDelta = targetYaw(startYaw: 0, gestureRotation: gestureRotation)
        return simd_normalize(DesignOrientation.upright(yaw: yawDelta) * start)
    }
}
