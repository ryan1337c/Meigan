import Foundation
import Testing
import simd
@testable import Meigan

struct DesignSupportResolverTests {
    private func dims(_ w: Double, _ d: Double, _ h: Double) throws -> DesignDimensions {
        try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))
    }

    private func rectangle(x: Float, z: Float, width: Float = 1, depth: Float = 1, yaw: Float = 0) -> DesignXZPolygon {
        DesignXZPolygon.rectangle(centerX: x, centerZ: z, width: width, depth: depth, yaw: yaw)
    }

    private func plane(
        _ id: UUID = UUID(),
        heightY: Float,
        x: Float = 0,
        z: Float = 0,
        width: Float,
        depth: Float
    ) -> DesignSupportSurface {
        DesignSupportSurface(
            id: .plane(id),
            heightY: heightY,
            normal: SIMD3<Float>(0, 1, 0),
            footprint: rectangle(x: x, z: z, width: width, depth: depth)
        )
    }

    @Test func polygonCoverageIsOneWhenFootprintsMatchAndHalfWhenShiftedByHalfWidth() {
        let a = rectangle(x: 0, z: 0)
        let b = rectangle(x: 0, z: 0)
        #expect(abs(DesignPolygonGeometry.coverage(moving: a, over: b, supportOutset: 0) - 1) < 1e-4)

        let shifted = rectangle(x: 0.5, z: 0)
        #expect(abs(DesignPolygonGeometry.coverage(moving: shifted, over: b, supportOutset: 0) - 0.5) < 1e-3)
    }

    @Test func preferredSupportClimbsOntoRealSurfaceAtEnterThresholdAndStaysOnFloorJustBelowIt() {
        let floor = plane(heightY: 0, width: 10, depth: 10)
        let top = plane(heightY: 0.4, width: 1, depth: 1)
        let supports = [floor, top]

        let enter = DesignSupportResolver.preferredSupport(
            movingFootprint: rectangle(x: 0.40, z: 0),
            current: floor.id,
            supports: supports
        )
        #expect(enter == .moveTo(top))

        let stay = DesignSupportResolver.preferredSupport(
            movingFootprint: rectangle(x: 0.42, z: 0),
            current: floor.id,
            supports: supports
        )
        #expect(stay == .remain(floor))
    }

    @Test func placedItemTopIsEnteredOnlyWhenPointedAt() throws {
        let floor = plane(heightY: 0, width: 10, depth: 10)
        let supportItem = DesignItem(
            dimensions: try dims(1, 1, 0.4),
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        let top = DesignSupportSurface.itemSupports(supportItem)[0]
        let supports = [floor, top]

        // Full overlap is not enough on its own.
        let overlapping = DesignSupportResolver.preferredSupport(
            movingFootprint: rectangle(x: 0, z: 0),
            current: floor.id,
            supports: supports
        )
        #expect(overlapping == .remain(floor))

        // Pointing is enough, even at the edge where the overlap is below 60%.
        let pointing = DesignSupportResolver.preferredSupport(
            movingFootprint: rectangle(x: 0.5, z: 0),
            current: floor.id,
            supports: supports,
            pointedTop: top.id
        )
        #expect(pointing == .moveTo(top))
    }

    @Test func itemWithNoSupportLandsOnATopBelowItButNotOneAboveIt() throws {
        let supportItem = DesignItem(
            dimensions: try dims(1, 1, 0.4),
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        let top = DesignSupportSurface.itemSupports(supportItem)[0]
        let landing = DesignSupportResolver.preferredSupport(
            movingFootprint: rectangle(x: 0, z: 0),
            current: nil,
            supports: [top],
            restingY: 0.8
        )
        #expect(landing == .moveTo(top))

        let climbing = DesignSupportResolver.preferredSupport(
            movingFootprint: rectangle(x: 0, z: 0),
            current: nil,
            supports: [top],
            restingY: 0.1
        )
        #expect(climbing == nil)
    }

    @Test func preferredSupportHoldsItemUntilExitThresholdThenDropsToLowerPlane() throws {
        let floor = plane(heightY: 0, width: 10, depth: 10)
        let supportItem = DesignItem(
            dimensions: try dims(1, 1, 0.4),
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        let top = DesignSupportSurface.itemSupports(supportItem)[0]
        let supports = [floor, top]
        let current = top.id

        let hold = DesignSupportResolver.preferredSupport(
            movingFootprint: rectangle(x: 0.94, z: 0),
            current: current,
            supports: supports
        )
        #expect(hold == .remain(top))

        let drop = DesignSupportResolver.preferredSupport(
            movingFootprint: rectangle(x: 0.97, z: 0),
            current: current,
            supports: supports
        )
        #expect(drop == .moveTo(floor))
    }

    @Test func preferredSupportDropsFromHigherPlaneToLowerPlane() {
        let bed = plane(heightY: 0.5, width: 2, depth: 2)
        let floor = plane(heightY: 0, width: 10, depth: 10)
        let supports = [bed, floor]

        let stayOnBed = DesignSupportResolver.preferredSupport(
            movingFootprint: rectangle(x: 0.4, z: 0, width: 1, depth: 1),
            current: bed.id,
            supports: supports
        )
        #expect(stayOnBed == .remain(bed))

        // 1 m box, bed is 2 m wide: shift 1.0 m gives 0% overlap with default 1 cm outset? 
        // bed half-width 1.0, A at x=0.96: overlap ~ (1.01 - 0.96) wait
        // A is 1m at x=1.0: A occupies [0.5, 1.5], bed is 2m at 0: [-1, 1], overlap width 0.5, fraction 0.5 — still on bed.
        // Shift 0.96 on a 1m box vs 1m support was the item test. Here bed is 2m wide.
        // Use a 1x1 moving box vs 1x1 bed plane so the 5% math matches the item case.
        let smallBed = plane(heightY: 0.5, width: 1, depth: 1)
        let drop = DesignSupportResolver.preferredSupport(
            movingFootprint: rectangle(x: 0.97, z: 0),
            current: smallBed.id,
            supports: [smallBed, floor]
        )
        #expect(drop == .moveTo(floor))
    }

    @Test func preferredSupportHoldsAtExitWhenNoLowerSupportIsDetected() {
        let bed = plane(heightY: 0.5, width: 1, depth: 1)
        let drop = DesignSupportResolver.preferredSupport(
            movingFootprint: rectangle(x: 0.97, z: 0),
            current: bed.id,
            supports: [bed]
        )
        #expect(drop == .holdAtExit(bed))
    }

    @Test func flushPositionClearsSupportAndClampStaysNearExitOverlap() {
        let support = rectangle(x: 0, z: 0)
        let moving = rectangle(x: 0.4, z: 0)
        let flush = DesignSupportResolver.flushPositionOffSupport(
            moving: moving,
            support: support,
            direction: SIMD2<Float>(1, 0),
            clearance: 0
        )
        let flushed = moving.movedBy(flush - moving.centroid)
        #expect(DesignPolygonGeometry.coverage(moving: flushed, over: support, supportOutset: 0) < 1e-3)

        let clamp = DesignSupportResolver.clampedToExitOverlap(
            moving: moving,
            support: support,
            direction: SIMD2<Float>(1, 0)
        )
        let clamped = moving.movedBy(clamp - moving.centroid)
        let fraction = DesignSupportResolver.coverage(moving: clamped, over: support)
        #expect(fraction <= 0.06)
        #expect(fraction >= DesignSupportResolver.stackExitOverlap - 0.005)
    }
}
