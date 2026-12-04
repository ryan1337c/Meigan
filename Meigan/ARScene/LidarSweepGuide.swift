//
//  LidarSweepGuide.swift
//  Meigan
//
//  Once-per-session prompt on LiDAR devices to sweep the room so the reconstruction
//  mesh covers more than the first camera view. Placement stays enabled; the guide
//  hides itself after enough motion and mesh coverage, a time cap, or a dismiss.
//

import ARKit
import Foundation
import simd

struct LidarSweepGuide: Equatable, Sendable {
    /// Wait after the first frame so a fleeting coaching overlay can finish.
    static let appearDelay: TimeInterval = 1.0
    /// Auto-hide this long after the banner first becomes visible.
    static let timeCap: TimeInterval = 20.0
    /// Yaw (with a few mesh anchors) that counts as a room sweep.
    static let yawSweepRadians: Float = .pi / 2
    /// A full turn completes even if mesh anchors are slow to appear.
    static let fullTurnRadians: Float = .pi
    /// Walking this far, plus a few mesh anchors, also completes.
    static let pathMeters: Float = 1.5
    static let meshAnchorsWithMotion = 3
    static let meshAnchorsAlone = 6
    /// Ignore sub-centimetre camera jitter so idle tracking cannot accumulate path.
    static let minimumStepMeters: Float = 0.01

    static let message = "Slowly sweep the room to scan furniture"

    private let isSupported: Bool
    private var dismissed = false
    private var completed = false
    private var coachingActive = false
    private var firstIngestTime: TimeInterval?
    private var shownAt: TimeInterval?
    private var lastNow: TimeInterval = 0
    private var lastTransform: simd_float4x4?
    private(set) var accumulatedYawRadians: Float = 0
    private(set) var accumulatedPathMeters: Float = 0
    private(set) var meshAnchorCount = 0

    init(isSupported: Bool = ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)) {
        self.isSupported = isSupported
    }

    /// Visible to the user: supported, not yet done, coaching is down, and the short appear delay has passed.
    var shouldShow: Bool {
        guard isSupported, !dismissed, !completed, !coachingActive else { return false }
        guard let start = firstIngestTime else { return false }
        return lastNow - start >= Self.appearDelay
    }

    mutating func ingest(
        cameraTransform: simd_float4x4,
        meshAnchorCount: Int,
        now: TimeInterval,
        coachingActive: Bool
    ) {
        lastNow = now
        self.coachingActive = coachingActive
        guard isSupported, !dismissed, !completed else { return }

        if firstIngestTime == nil { firstIngestTime = now }
        self.meshAnchorCount = meshAnchorCount
        accumulateMotion(from: cameraTransform)

        if hasEnoughCoverage {
            completed = true
            return
        }
        if shouldShow, shownAt == nil { shownAt = now }
        if let shownAt, now - shownAt >= Self.timeCap {
            completed = true
        }
    }

    mutating func dismiss() {
        dismissed = true
    }

    /// A new world-tracking session (anchors removed). The banner may be shown once more.
    mutating func reset() {
        dismissed = false
        completed = false
        coachingActive = false
        firstIngestTime = nil
        shownAt = nil
        lastNow = 0
        lastTransform = nil
        accumulatedYawRadians = 0
        accumulatedPathMeters = 0
        meshAnchorCount = 0
    }

    var hasEnoughCoverage: Bool {
        if meshAnchorCount >= Self.meshAnchorsAlone { return true }
        if accumulatedYawRadians + 1e-3 >= Self.fullTurnRadians { return true }
        if meshAnchorCount >= Self.meshAnchorsWithMotion {
            if accumulatedYawRadians + 1e-3 >= Self.yawSweepRadians { return true }
            if accumulatedPathMeters + 1e-3 >= Self.pathMeters { return true }
        }
        return false
    }

    // MARK: - Private

    private mutating func accumulateMotion(from transform: simd_float4x4) {
        defer { lastTransform = transform }
        guard let lastTransform else { return }

        let lastPos = Self.position(lastTransform)
        let pos = Self.position(transform)
        let step = simd_distance(lastPos, pos)
        if step >= Self.minimumStepMeters {
            accumulatedPathMeters += step
        }

        var delta = Self.yaw(transform) - Self.yaw(lastTransform)
        if delta > .pi { delta -= 2 * .pi }
        if delta < -.pi { delta += 2 * .pi }
        accumulatedYawRadians += abs(delta)
    }

    private static func position(_ transform: simd_float4x4) -> SIMD3<Float> {
        SIMD3<Float>(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
    }

    /// Heading in the XZ plane, from the camera's look direction.
    private static func yaw(_ transform: simd_float4x4) -> Float {
        let forward = SIMD3<Float>(-transform.columns.2.x, 0, -transform.columns.2.z)
        guard simd_length_squared(forward) > 1e-8 else { return 0 }
        return atan2(forward.x, forward.z)
    }
}
