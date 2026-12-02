//
//  DesignSurfaceSnapperTests.swift
//  MeiganTests
//

import Foundation
import Testing
import simd
@testable import Meigan

struct DesignSurfaceSnapperTests {
    private func square(centerX: Float, centerZ: Float, size: Float = 2) -> DesignXZPolygon {
        DesignXZPolygon.rectangle(centerX: centerX, centerZ: centerZ, width: size, depth: size)
    }

    private func levelPlane(
        heightY: Float,
        centerX: Float = 0,
        centerZ: Float = 0,
        size: Float = 2
    ) -> DesignSurfaceSnapper.PlaneCandidate {
        DesignSurfaceSnapper.PlaneCandidate(
            pointOnPlane: SIMD3<Float>(centerX, heightY, centerZ),
            normal: SIMD3<Float>(0, 1, 0),
            footprint: square(centerX: centerX, centerZ: centerZ, size: size)
        )
    }

    @Test func planeHeightYIsConstantOnALevelPlane() {
        let point = SIMD3<Float>(1, 0.4, -2)
        let y = DesignSurfaceSnapper.planeHeightY(
            atXZ: SIMD2<Float>(3, 5),
            planePoint: point,
            normal: SIMD3<Float>(0, 1, 0)
        )
        #expect(y != nil)
        #expect(abs((y ?? -1) - 0.4) < 1e-5)
    }

    @Test func planeHeightYFollowsASlightlyTiltedPlaneEquation() {
        // ~2.3° tilt about +Z: n = normalize(0.04, 1, 0). Height drops as x increases.
        let normal = simd_normalize(SIMD3<Float>(0.04, 1, 0))
        let origin = SIMD3<Float>(0, 0.5, 0)
        let xz = SIMD2<Float>(2, -1)
        let y = DesignSurfaceSnapper.planeHeightY(atXZ: xz, planePoint: origin, normal: normal)
        let expected = origin.y - (normal.x * (xz.x - origin.x) + normal.z * (xz.y - origin.z)) / normal.y
        #expect(y != nil)
        #expect(abs((y ?? 0) - expected) < 1e-5)
        #expect(abs((y ?? 0) - 0.42) < 0.01)
    }

    @Test func planeHeightYReturnsNilForASteepNormal() {
        let y = DesignSurfaceSnapper.planeHeightY(
            atXZ: .zero,
            planePoint: .zero,
            normal: SIMD3<Float>(1, 0, 0)
        )
        #expect(y == nil)
    }

    @Test func snapsDownWhenPlaneIsAtMostSixCentimetresBelowTheHit() {
        let plane = levelPlane(heightY: 0)
        let inside = SIMD2<Float>(0.25, 0.25)
        #expect(abs(DesignSurfaceSnapper.snappedHeightY(hitY: 0.04, atXZ: inside, planes: [plane]) - 0) < 1e-5)
        #expect(abs(DesignSurfaceSnapper.snappedHeightY(hitY: 0.06, atXZ: inside, planes: [plane]) - 0) < 1e-5)
        #expect(abs(DesignSurfaceSnapper.snappedHeightY(hitY: 0.07, atXZ: inside, planes: [plane]) - 0.07) < 1e-5)
    }

    @Test func snapsUpWhenPlaneIsAtMostOneCentimetreAboveTheHit() {
        let plane = levelPlane(heightY: 0.5)
        let inside = SIMD2<Float>(0, 0)
        #expect(abs(DesignSurfaceSnapper.snappedHeightY(hitY: 0.495, atXZ: inside, planes: [plane]) - 0.5) < 1e-5)
        #expect(abs(DesignSurfaceSnapper.snappedHeightY(hitY: 0.48, atXZ: inside, planes: [plane]) - 0.48) < 1e-5)
    }

    @Test func keepsTheHitWhenThePointIsOutsideThePlaneFootprint() {
        let plane = levelPlane(heightY: 0, size: 2)
        let outside = SIMD2<Float>(2, 0)
        #expect(abs(DesignSurfaceSnapper.snappedHeightY(hitY: 0.04, atXZ: outside, planes: [plane]) - 0.04) < 1e-5)
    }

    @Test func doesNotSnapATableHitDownToADistantFloorPlane() {
        let floor = levelPlane(heightY: 0, size: 20)
        let table = levelPlane(heightY: 0.70, size: 2)
        let onTable = SIMD2<Float>(0, 0)
        #expect(abs(DesignSurfaceSnapper.snappedHeightY(hitY: 0.73, atXZ: onTable, planes: [floor, table]) - 0.70) < 1e-5)
        #expect(DesignSurfaceSnapper.matchingHeightY(hitY: 0.73, atXZ: onTable, planes: [floor]) == nil)
    }

    @Test func prefersTheInBandPlaneClosestToTheHit() {
        let lower = levelPlane(heightY: 0.00, size: 4)
        let higher = levelPlane(heightY: 0.03, size: 4)
        let y = DesignSurfaceSnapper.snappedHeightY(hitY: 0.04, atXZ: .zero, planes: [lower, higher])
        #expect(abs(y - 0.03) < 1e-5)
    }

    @Test func snappedBasePositionChangesOnlyY() {
        let plane = levelPlane(heightY: 0.2)
        let hit = SIMD3<Float>(0.5, 0.25, -0.8)
        let snapped = DesignSurfaceSnapper.snappedBasePosition(hit: hit, planes: [plane])
        #expect(abs(snapped.x - hit.x) < 1e-6)
        #expect(abs(snapped.z - hit.z) < 1e-6)
        #expect(abs(snapped.y - 0.2) < 1e-5)
    }

    @Test func containsIncludesTheInteriorAndEdgesAndRejectsTheExterior() {
        let poly = square(centerX: 0, centerZ: 0, size: 2)
        #expect(DesignSurfaceSnapper.contains(poly, point: .zero))
        #expect(DesignSurfaceSnapper.contains(poly, point: SIMD2<Float>(1, 0)))
        #expect(!DesignSurfaceSnapper.contains(poly, point: SIMD2<Float>(1.1, 0)))
    }
}
