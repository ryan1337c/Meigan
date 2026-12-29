//
//  DesignSupportCoverageTests.swift
//  MeiganTests
//
//  Equivalence and wide-on-narrow checks for support coverage
//  (intersection / min(moving area, support area)). Safe to delete.
//

import Foundation
import Testing
import simd
@testable import Meigan

struct DesignSupportCoverageTests {
    private func dims(_ w: Double, _ d: Double, _ h: Double) throws -> DesignDimensions {
        try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))
    }

    private func rectangle(x: Float, z: Float, width: Float = 1, depth: Float = 1, yaw: Float = 0) -> DesignXZPolygon {
        DesignXZPolygon.rectangle(centerX: x, centerZ: z, width: width, depth: depth, yaw: yaw)
    }

    private func plane(
        heightY: Float,
        x: Float = 0,
        z: Float = 0,
        width: Float,
        depth: Float
    ) -> DesignSupportSurface {
        DesignSupportSurface(
            id: .plane(UUID()),
            heightY: heightY,
            normal: SIMD3<Float>(0, 1, 0),
            footprint: rectangle(x: x, z: z, width: width, depth: depth)
        )
    }

    @Test func sameSizeCoverageMatchesDividingByMovingArea() {
        let a = rectangle(x: 0, z: 0)
        let b = rectangle(x: 0, z: 0)
        #expect(abs(DesignPolygonGeometry.coverage(moving: a, over: b, supportOutset: 0) - 1) < 1e-4)

        let shifted = rectangle(x: 0.5, z: 0)
        #expect(abs(DesignPolygonGeometry.coverage(moving: shifted, over: b, supportOutset: 0) - 0.5) < 1e-3)

        // Larger support still normalizes by the moving area.
        let floor = rectangle(x: 0, z: 0, width: 10, depth: 10)
        #expect(abs(DesignPolygonGeometry.coverage(moving: a, over: floor, supportOutset: 0) - 1) < 1e-4)
        #expect(abs(DesignPolygonGeometry.coverage(moving: shifted, over: floor, supportOutset: 0) - 1) < 1e-4)
    }

    @Test func wideItemFullyCoveringNarrowSupportScoresOne() {
        let wide = rectangle(x: 0, z: 0, width: 1, depth: 1)
        let narrow = rectangle(x: 0, z: 0, width: 0.3, depth: 0.3)
        #expect(abs(DesignPolygonGeometry.coverage(moving: wide, over: narrow, supportOutset: 0) - 1) < 1e-4)

        // Left edge of the 1 m box on the small top's midline: half the support, not 0.045 of the wide item.
        let offset = rectangle(x: 0.5, z: 0, width: 1, depth: 1)
        #expect(abs(DesignPolygonGeometry.coverage(moving: offset, over: narrow, supportOutset: 0) - 0.5) < 1e-3)
    }

    @Test func preferredSupportClimbsWideItemOntoNarrowTop() throws {
        let floor = plane(heightY: 0, width: 10, depth: 10)
        let supportItem = DesignItem(
            dimensions: try dims(0.3, 0.3, 0.4),
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        let top = DesignSupportSurface.itemSupports(supportItem)[0]
        let supports = [floor, top]

        let climb = DesignSupportResolver.preferredSupport(
            movingFootprint: rectangle(x: 0, z: 0, width: 1, depth: 1),
            current: floor.id,
            supports: supports,
            pointedTop: top.id
        )
        #expect(climb == .moveTo(top))
    }

    @Test func preferredSupportKeepsWideItemOnNarrowTopUntilExitThreshold() throws {
        let floor = plane(heightY: 0, width: 10, depth: 10)
        let supportItem = DesignItem(
            dimensions: try dims(0.3, 0.3, 0.4),
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        let top = DesignSupportSurface.itemSupports(supportItem)[0]
        let supports = [floor, top]

        // 1 m box at x=0.42 still covers most of the 0.3 m top (would be ~0.045 under the old rule).
        let stay = DesignSupportResolver.preferredSupport(
            movingFootprint: rectangle(x: 0.42, z: 0, width: 1, depth: 1),
            current: top.id,
            supports: supports
        )
        #expect(stay == .remain(top))

        // Shift far enough that almost none of the small top remains covered, then drop.
        let drop = DesignSupportResolver.preferredSupport(
            movingFootprint: rectangle(x: 0.65, z: 0, width: 1, depth: 1),
            current: top.id,
            supports: supports
        )
        #expect(drop == .moveTo(floor))
    }
}
