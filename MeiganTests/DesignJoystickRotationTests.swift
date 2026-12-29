//
//  DesignJoystickRotationTests.swift
//  MeiganTests
//
//  The pure joystick maths: which way each push rotates, how fast, and what tilt settles on.
//

import CoreGraphics
import Foundation
import Testing
import simd
@testable import Meigan

struct DesignJoystickRotationTests {
    private let up = SIMD3<Float>(0, 1, 0)
    /// Camera looking along world -Z: its right is +X, and "towards the viewer" is +Z.
    private let right = SIMD3<Float>(1, 0, 0)

    private func rotate(_ deflection: SIMD2<Float>, seconds: Float, right: SIMD3<Float>? = nil) -> simd_quatf {
        DesignJoystickRotation.increment(deflection: deflection, screenRight: right ?? self.right, elapsed: seconds)
    }

    private func angleDegrees(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        acosf(min(1, max(-1, simd_dot(simd_normalize(a), simd_normalize(b))))) * 180 / .pi
    }

    // MARK: - Direction

    @Test func pushingRightTurnsTheFrontToTheRightAndKeepsItUpright() {
        let turned = rotate(SIMD2(1, 0), seconds: 0.2)
        #expect(simd_act(turned, SIMD3<Float>(0, 0, 1)).x > 0.1)
        #expect(simd_distance(simd_act(turned, up), up) < 1e-5)

        let opposite = rotate(SIMD2(-1, 0), seconds: 0.2)
        #expect(simd_act(opposite, SIMD3<Float>(0, 0, 1)).x < -0.1)
    }

    @Test func pushingUpTipsTheTopAwayAndDownTipsItCloser() {
        let away = simd_act(rotate(SIMD2(0, 1), seconds: 0.2), up)
        #expect(away.z < -0.1)
        #expect(abs(away.x) < 1e-5)
        #expect(simd_act(rotate(SIMD2(0, -1), seconds: 0.2), up).z > 0.1)
    }

    @Test func tiltFollowsTheCameraNotTheWorldAxes() {
        // Camera looking along world +X: its right is +Z, so "away" is +X.
        let top = simd_act(rotate(SIMD2(0, 1), seconds: 0.2, right: SIMD3<Float>(0, 0, 1)), up)
        #expect(top.x > 0.1)
        #expect(abs(top.z) < 1e-5)
    }

    @Test func diagonalPushTurnsAndTiltsTogether() {
        let both = rotate(SIMD2(0.7, 0.7), seconds: 0.2)
        #expect(simd_act(both, up).z < -0.05)
        #expect(simd_act(both, SIMD3<Float>(0, 0, 1)).x > 0.05)
    }

    // MARK: - Speed

    @Test func deadZoneIgnoresASmallPush() {
        #expect(!DesignJoystickRotation.isRotating(SIMD2(0.05, -0.05)))
        #expect(DesignJoystickRotation.isRotating(SIMD2(0.3, 0)))
        #expect(simd_distance(simd_act(rotate(SIMD2(0.05, 0.05), seconds: 1), up), up) < 1e-6)
    }

    @Test func fartherPushIsFasterAndSpeedGrowsEvenlyFromTheDeadZone() {
        let front = SIMD3<Float>(0, 0, 1)
        func degrees(_ x: Float) -> Float { angleDegrees(simd_act(rotate(SIMD2(x, 0), seconds: 0.5), front), front) }
        // Equal extra push adds equal speed.
        #expect(degrees(0.4) > 0)
        #expect(abs((degrees(1.0) - degrees(0.7)) - (degrees(0.7) - degrees(0.4))) < 0.1)
        #expect(degrees(0.12) < 0.1)
    }

    @Test func sameRotationAtAnyFrameRate() {
        let push = SIMD2<Float>(0.6, 0.5)
        func pose(framesPerSecond: Int) -> simd_quatf {
            (0..<framesPerSecond).reduce(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)) { pose, _ in
                simd_normalize(rotate(push, seconds: 1 / Float(framesPerSecond)) * pose)
            }
        }
        let slow = pose(framesPerSecond: 20)
        let fast = pose(framesPerSecond: 120)
        #expect(angleDegrees(simd_act(slow, up), simd_act(fast, up)) < 0.1)
        #expect(angleDegrees(simd_act(slow, right), simd_act(fast, right)) < 0.1)
    }

    // MARK: - Finger to deflection

    @Test func fingerTravelIsClampedToTheRimAndUpIsPositive() {
        let half = DesignJoystickRotation.deflection(translation: CGSize(width: 20, height: -10), travel: 40)
        #expect(simd_distance(half, SIMD2(0.5, 0.25)) < 1e-6)
        let past = DesignJoystickRotation.deflection(translation: CGSize(width: 300, height: 400), travel: 40)
        #expect(simd_distance(past, SIMD2(0.6, -0.8)) < 1e-6)
    }

    // MARK: - Settling

    @Test func tiltSettlesOnANearbyStepAndKeepsTheHeading() {
        let near = DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 16.5, 37, -2))
        let settled = DesignRotationDegrees(DesignOrientation.euler(of: DesignOrientation.settledTilt(near)))
        #expect(abs(settled.pitch - 15) <= 0.1)
        #expect(abs(settled.roll) <= 0.1)
        #expect(abs(settled.yaw - 37) <= 0.1)
    }

    @Test func tiltBetweenStepsIsLeftAsItWas() {
        let between = DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 22, 37, 0))
        #expect(abs(simd_dot(DesignOrientation.settledTilt(between).vector, between.vector)) > 0.99999)
    }
}
