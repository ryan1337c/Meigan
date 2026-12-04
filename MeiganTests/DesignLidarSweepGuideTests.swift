//
//  DesignLidarSweepGuideTests.swift
//  MeiganTests
//
//  Coverage and dismiss rules for the LiDAR room-sweep banner. Safe to delete.
//

import Foundation
import Testing
import simd
@testable import Meigan

struct DesignLidarSweepGuideTests {
    private func yawed(_ yaw: Float, at position: SIMD3<Float> = .zero) -> simd_float4x4 {
        let rotation = simd_float4x4(simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0)))
        var transform = rotation
        transform.columns.3 = SIMD4<Float>(position.x, position.y, position.z, 1)
        return transform
    }

    @Test func unsupportedDeviceNeverShows() {
        var guide = LidarSweepGuide(isSupported: false)
        guide.ingest(cameraTransform: yawed(0), meshAnchorCount: 10, now: 5, coachingActive: false)
        #expect(!guide.shouldShow)
        #expect(!guide.hasEnoughCoverage)
    }

    @Test func appearsAfterDelayAndHidesOnDismiss() {
        var guide = LidarSweepGuide(isSupported: true)
        guide.ingest(cameraTransform: yawed(0), meshAnchorCount: 0, now: 0, coachingActive: false)
        #expect(!guide.shouldShow)

        guide.ingest(cameraTransform: yawed(0), meshAnchorCount: 0, now: 0.5, coachingActive: false)
        #expect(!guide.shouldShow)

        guide.ingest(cameraTransform: yawed(0), meshAnchorCount: 0, now: 1.0, coachingActive: false)
        #expect(guide.shouldShow)

        guide.dismiss()
        #expect(!guide.shouldShow)
        guide.ingest(cameraTransform: yawed(.pi), meshAnchorCount: 8, now: 8, coachingActive: false)
        #expect(!guide.shouldShow)
    }

    @Test func hiddenWhileCoachingThenShows() {
        var guide = LidarSweepGuide(isSupported: true)
        guide.ingest(cameraTransform: yawed(0), meshAnchorCount: 0, now: 0, coachingActive: true)
        guide.ingest(cameraTransform: yawed(0), meshAnchorCount: 0, now: 2, coachingActive: true)
        #expect(!guide.shouldShow)
        guide.ingest(cameraTransform: yawed(0), meshAnchorCount: 0, now: 2.1, coachingActive: false)
        #expect(guide.shouldShow)
    }

    @Test func yawAndMeshCompleteTheGuide() {
        var guide = LidarSweepGuide(isSupported: true)
        var now: TimeInterval = 0
        guide.ingest(cameraTransform: yawed(0), meshAnchorCount: 0, now: now, coachingActive: false)
        now = 1.2
        guide.ingest(cameraTransform: yawed(0), meshAnchorCount: 0, now: now, coachingActive: false)
        #expect(guide.shouldShow)

        // A little past a quarter-turn, in steps, with enough mesh anchors.
        let steps = 8
        let total = LidarSweepGuide.yawSweepRadians + 0.15
        for i in 1...steps {
            now += 0.1
            let yaw = total * Float(i) / Float(steps)
            guide.ingest(cameraTransform: yawed(yaw), meshAnchorCount: 3, now: now, coachingActive: false)
        }
        #expect(guide.hasEnoughCoverage)
        #expect(!guide.shouldShow)
    }

    @Test func timeCapAutoHides() {
        var guide = LidarSweepGuide(isSupported: true)
        guide.ingest(cameraTransform: yawed(0), meshAnchorCount: 0, now: 0, coachingActive: false)
        guide.ingest(cameraTransform: yawed(0), meshAnchorCount: 0, now: 1.0, coachingActive: false)
        #expect(guide.shouldShow)
        guide.ingest(cameraTransform: yawed(0), meshAnchorCount: 0, now: 1.0 + LidarSweepGuide.timeCap, coachingActive: false)
        #expect(!guide.shouldShow)
    }

    @Test func resetAllowsTheBannerOnceMore() {
        var guide = LidarSweepGuide(isSupported: true)
        guide.ingest(cameraTransform: yawed(0), meshAnchorCount: 0, now: 0, coachingActive: false)
        guide.ingest(cameraTransform: yawed(0), meshAnchorCount: 0, now: 1.0, coachingActive: false)
        guide.dismiss()
        guide.reset()
        #expect(!guide.shouldShow)
        guide.ingest(cameraTransform: yawed(0), meshAnchorCount: 0, now: 10, coachingActive: false)
        guide.ingest(cameraTransform: yawed(0), meshAnchorCount: 0, now: 11, coachingActive: false)
        #expect(guide.shouldShow)
    }

    @Test func idleJitterDoesNotCountAsWalking() {
        var guide = LidarSweepGuide(isSupported: true)
        var now: TimeInterval = 0
        var position = SIMD3<Float>(0, 0, 0)
        guide.ingest(cameraTransform: yawed(0, at: position), meshAnchorCount: 3, now: now, coachingActive: false)
        for _ in 0..<120 {
            now += 0.05
            position.x += 0.004
            guide.ingest(cameraTransform: yawed(0, at: position), meshAnchorCount: 3, now: now, coachingActive: false)
        }
        #expect(!guide.hasEnoughCoverage)
        #expect(guide.shouldShow)
    }
}
