//
//  DesignSlideOffTests.swift
//  MeiganTests
//
//  Slide-off checks: drop onto a partly scanned surface, fall to the lowest known floor,
//  re-acquire a parked item, clean edge hold is not red. Safe to delete.
//

import Foundation
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignSlideOffTests {
    private func dims(_ w: Double, _ d: Double, _ h: Double) throws -> DesignDimensions {
        try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))
    }

    private func rectangle(x: Float, z: Float = 0, width: Float = 1, depth: Float = 1) -> DesignXZPolygon {
        DesignXZPolygon.rectangle(centerX: x, centerZ: z, width: width, depth: depth, yaw: 0)
    }

    private func plane(heightY: Float, x: Float = 0, width: Float, depth: Float) -> DesignSupportSurface {
        DesignSupportSurface(
            id: .plane(UUID()),
            heightY: heightY,
            normal: SIMD3<Float>(0, 1, 0),
            footprint: rectangle(x: x, width: width, depth: depth)
        )
    }

    private func itemFits(_ volume: DesignPlacementVolume, _ placed: [DesignItem]) -> Bool {
        DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: volume, walls: [], placedItems: placed).isValid
    }

    @Test func leavingDropsOntoPartlyScannedFloorBelow() {
        let top = plane(heightY: 0.5, width: 1, depth: 1)
        // Only a 0.3 m strip of floor is scanned under the item: below the 60% enter rule.
        let floorStrip = plane(heightY: 0, x: 1.2, width: 0.3, depth: 1)
        let ledge = plane(heightY: 0.25, x: 1.0, width: 0.3, depth: 1)
        let decision = DesignSupportResolver.preferredSupport(
            movingFootprint: rectangle(x: 1.1),
            current: top.id,
            supports: [top, floorStrip, ledge]
        )
        // Next surface down is the highest lower one it overlaps.
        #expect(decision == .moveTo(ledge))
    }

    @Test func parkedItemIsReacquiredOnItsSupport() {
        let top = plane(heightY: 0.5, width: 0.3, depth: 0.3)
        // Wide item barely overlapping the small top (~3%, below the 5% exit).
        let parked = rectangle(x: 0.64)
        let id = DesignSupportResolver.inferredSupportID(movingFootprint: parked, baseY: 0.5, supports: [top])
        #expect(id == top.id)
    }

    @Test func slidingOffWithNothingScannedFallsToLowestKnownFloorAtFinger() throws {
        let pedestal = DesignItem(
            dimensions: try dims(0.3, 0.3, 0.5),
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        let wide = DesignItem(
            dimensions: try dims(1, 1, 0.2),
            basePosition: SIMD3<Float>(0.6, 0.5, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        let supports = DesignSupportSurface.itemSupports(pedestal)
        var engine = DesignDragEngine()
        _ = engine.begin(item: wide, planeHit: nil, worldSupports: supports, otherItems: [pedestal])
        #expect(engine.supportID == supports.first?.id)

        let dropped = engine.step(
            item: wide,
            targetXZ: SIMD2<Float>(0.9, 0),
            worldSupports: supports,
            walls: [],
            otherItems: [pedestal],
            isRoughlyValid: itemFits,
            isFullyValid: itemFits
        )
        #expect(!dropped.wasBlocked)
        #expect(engine.supportID == .floorFallback)
        #expect(abs(dropped.basePosition.y) < 1e-4)
        #expect(abs(dropped.basePosition.x - 0.9) < 1e-4)

        let landed = wide.resting(atX: dropped.basePosition.x, z: 0, onSurfaceY: 0, normal: SIMD3<Float>(0, 1, 0))
        let next = engine.step(
            item: landed,
            targetXZ: SIMD2<Float>(1.0, 0),
            worldSupports: supports,
            walls: [],
            otherItems: [pedestal],
            isRoughlyValid: itemFits,
            isFullyValid: itemFits
        )
        #expect(!next.wasBlocked)
        #expect(abs(next.basePosition.x - 1.0) < 1e-4)
    }

    @Test func cleanEdgeHoldIsNotBlocked() throws {
        let top = plane(heightY: 0.5, width: 1, depth: 1)
        let item = DesignItem(
            dimensions: try dims(1, 1, 0.2),
            basePosition: SIMD3<Float>(0.5, 0.5, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        var engine = DesignDragEngine()
        _ = engine.begin(item: item, planeHit: nil, worldSupports: [top])
        let held = engine.step(
            item: item,
            targetXZ: SIMD2<Float>(1.5, 0),
            worldSupports: [top],
            walls: [],
            otherItems: [],
            isRoughlyValid: itemFits,
            isFullyValid: itemFits
        )
        #expect(!held.wasBlocked)
        #expect(engine.supportID == top.id)
    }

    @Test func meshNoiseInsideAnObstacleItemIsIgnored() throws {
        let item = DesignItem(
            dimensions: try dims(0.3, 0.3, 0.5),
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        let prisms = DesignOccupiedPrisms(items: [item])
        #expect(prisms.contains(SIMD3<Float>(0.05, -0.01, 0)))
        #expect(prisms.contains(SIMD3<Float>(0, 0.3, 0.1)))
        #expect(!prisms.contains(SIMD3<Float>(0.3, 0.1, 0)))
        #expect(!prisms.contains(SIMD3<Float>(0, 0.6, 0)))
    }
}
