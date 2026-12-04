//
//  ReticleCrosshairFixTests.swift
//  MeiganTests
//
//  Unit checks for the ray-locked crosshair (depth-only smoothing, on-ray
//  placement, settled view size). Safe to delete.
//

import CoreGraphics
import Foundation
import Testing
import simd
@testable import Meigan

struct ReticleCrosshairFixTests {
    @Test func worldPositionStaysOnTheRay() {
        let origin = SIMD3<Float>(0, 1.5, 0)
        let direction = SIMD3<Float>(0, -1, 1)
        let depth: Float = 2
        let point = ReticleRayLock.worldPosition(
            rayOrigin: origin,
            rayDirection: direction,
            depth: depth
        )
        let dir = simd_normalize(direction)
        let along = simd_dot(point - origin, dir)
        let lateral = simd_length((point - origin) - dir * along)
        #expect(abs(along - depth) < 1e-5)
        #expect(lateral < 1e-5)
    }

    @Test func depthAlongRayRecoversDistance() {
        let origin = SIMD3<Float>(1, 2, 3)
        let direction = SIMD3<Float>(0, 0, -1)
        let point = origin + simd_normalize(direction) * 1.25
        let depth = ReticleRayLock.depthAlongRay(origin: origin, direction: direction, point: point)
        #expect(abs(depth - 1.25) < 1e-5)
    }

    @Test func firstDepthSampleSnaps() {
        let blended = ReticleRayLock.blendDepth(
            previous: nil,
            target: 1.4,
            dt: 1 / 60,
            previousRaw: nil,
            smoothedSpeed: 0
        )
        #expect(abs(blended.depth - 1.4) < 1e-6)
        #expect(blended.smoothedSpeed == 0)
    }

    @Test func largeDepthJumpSnaps() {
        let blended = ReticleRayLock.blendDepth(
            previous: 0.8,
            target: 0.8 + ReticleRayLock.snapDistanceMeters + 0.05,
            dt: 1 / 60,
            previousRaw: 0.8,
            smoothedSpeed: 0
        )
        #expect(abs(blended.depth - (0.8 + ReticleRayLock.snapDistanceMeters + 0.05)) < 1e-6)
    }

    @Test func smallDepthChangeIsSmoothedTowardTheTarget() {
        let previous: Float = 1.0
        let target: Float = 1.04
        let blended = ReticleRayLock.blendDepth(
            previous: previous,
            target: target,
            dt: 1 / 60,
            previousRaw: previous,
            smoothedSpeed: 0
        )
        #expect(blended.depth > previous)
        #expect(blended.depth < target)
    }

    @Test func settledViewSizeRejectsZeroAndTinyBounds() {
        #expect(!ReticleRayLock.isSettledViewSize(.zero))
        #expect(!ReticleRayLock.isSettledViewSize(CGSize(width: 10, height: 800)))
        #expect(ReticleRayLock.isSettledViewSize(CGSize(width: 390, height: 844)))
    }

    @Test func dotWorldRadiusScalesWithDistanceAndStaysInsideRing() {
        let near = ReticleRayLock.dotWorldRadius(distanceMeters: 0.1)
        let mid = ReticleRayLock.dotWorldRadius(distanceMeters: 1.0)
        let far = ReticleRayLock.dotWorldRadius(distanceMeters: 5.0)
        #expect(abs(near - ReticleRayLock.dotMinRadiusMeters) < 1e-6)
        #expect(abs(mid - ReticleRayLock.dotRadiusPerMeter) < 1e-6)
        #expect(abs(far - ReticleRayLock.dotMaxRadiusMeters) < 1e-6)
        #expect(far < 0.046 * 0.5)
    }

    @Test func viewSettlerRequiresTwoStableFramesAndResetsOnResize() {
        var settler = ReticleViewSettler()
        let portrait = CGSize(width: 390, height: 844)
        let s0 = settler.noteViewSize(.zero)
        let s1 = settler.noteViewSize(portrait)
        let s2 = settler.noteViewSize(portrait)
        #expect(!s0)
        #expect(!s1)
        #expect(s2)
        // Resizing resets stability until the new size holds.
        let landscape = CGSize(width: 844, height: 390)
        let s3 = settler.noteViewSize(landscape)
        let s4 = settler.noteViewSize(landscape)
        #expect(!s3)
        #expect(s4)
        settler.reset()
        let s5 = settler.noteViewSize(landscape)
        #expect(!s5)
    }
}
