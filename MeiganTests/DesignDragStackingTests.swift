//
//  DesignDragStackingTests.swift
//  MeiganTests
//
//  Regression tests for stacking Design Items via 3D camera-ray dragging:
//  eliminating floor-projection grab parallax, climbing only when aiming at another
//  item's top, stopping when pushed into its side, dragging under a tabletop, post-climb
//  stability, slide-off, multi-tier stacking, and passing beside an item without climbing.
//

import Foundation
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignDragStackingTests {
    private let up = SIMD3<Float>(0, 1, 0)
    private let defaultCamera = SIMD3<Float>(0, 1.4, 1.5)

    private func box(_ w: Double, _ d: Double, _ h: Double) throws -> DesignShape {
        .box(try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h)))
    }

    private func cylinder(_ d: Double, _ h: Double) throws -> DesignShape {
        .cylinder(try #require(DesignCylinderDimensions(diameterMeters: d, heightMeters: h)))
    }

    private func floorSurface(heightY: Float = 0, width: Float = 10, depth: Float = 10) -> DesignSupportSurface {
        DesignSupportSurface(
            id: .plane(UUID()),
            heightY: heightY,
            normal: up,
            footprint: DesignXZPolygon.rectangle(centerX: 0, centerZ: 0, width: width, depth: depth, yaw: 0)
        )
    }

    private func itemFits(_ volume: DesignPlacementVolume, _ placed: [DesignItem]) -> Bool {
        DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: volume, walls: [], placedItems: placed).isValid
    }

    /// Simulates a 3D camera-ray drag from `grabPoint` to `endPoint`, mirroring
    /// `DesignManipulationHandler.handlePan` and `continueDrag` (including `acceptedCommit`),
    /// then holds stationary for `holdFrames` to verify zero post-climb oscillation.
    private func simulateDrag(
        moving startItem: DesignItem,
        others: [DesignItem],
        extraSupports: [DesignSupportSurface] = [],
        camera: SIMD3<Float>? = nil,
        grabPoint: SIMD3<Float>,
        endPoint: SIMD3<Float>,
        dragFrames: Int = 60,
        holdFrames: Int = 25
    ) -> (item: DesignItem, engine: DesignDragEngine, minHoldY: Float, maxHoldY: Float) {
        let cam = camera ?? defaultCamera
        var item = startItem
        let supports = [floorSurface()] + extraSupports + others.flatMap(DesignSupportSurface.itemSupports)

        var engine = DesignDragEngine()
        item = engine.begin(
            item: item,
            grabPoint: grabPoint,
            planeHit: nil,
            worldSupports: supports,
            walls: [],
            otherItems: others,
            isFullyValid: itemFits
        )

        var now: TimeInterval = 1.0
        var minHoldY = Float.greatestFiniteMagnitude
        var maxHoldY = -Float.greatestFiniteMagnitude

        for frame in 1...(dragFrames + holdFrames) {
            let t = min(Float(frame) / Float(dragFrames), 1.0)
            let fingerWorld = grabPoint + (endPoint - grabPoint) * t
            let dir = simd_normalize(fingerWorld - cam)
            let dragPlaneY = engine.activeGrabPlaneY(fallback: item.lowestY)
            guard let planeHit = DesignManipulationSolver.rayPlaneIntersection(
                rayOrigin: cam,
                rayDirection: dir,
                planeY: dragPlaneY
            ) ?? DesignManipulationSolver.rayPlaneIntersection(
                rayOrigin: cam,
                rayDirection: dir,
                planeY: item.lowestY
            ) else { continue }

            let fallbackXZ = SIMD2<Float>(planeHit.x + engine.grabOffsetXZ.x, planeHit.z + engine.grabOffsetXZ.y)
            let target = DesignDragTarget(
                rayOrigin: cam,
                rayDirection: dir,
                grabOffsetXZ: engine.grabOffsetXZ,
                fallbackXZ: fallbackXZ
            )

            let memo = DesignFitMemo()
            let isFullyValid: (DesignPlacementVolume, [DesignItem]) -> Bool = { vol, placed in
                memo.isFullyValid(vol, placed) { self.itemFits(vol, placed) }
            }
            let supportBefore = engine.supportID
            let result = engine.step(
                item: item,
                target: target,
                now: now,
                worldSupports: supports,
                walls: [],
                otherItems: others,
                isRoughlyValid: { vol, placed in
                    memo.isRoughlyValid(vol, placed) { self.itemFits(vol, placed) }
                },
                isFullyValid: isFullyValid
            )
            if engine.supportID != supportBefore { memo.invalidate() }
            let guarded = DesignManipulationSolver.acceptedCommit(
                proposed: result,
                current: item,
                walls: [],
                otherItems: others,
                isFullyValid: { isFullyValid($0, others) }
            )
            item = item.with(basePosition: guarded.basePosition, planeNormal: guarded.planeNormal)
            if frame > dragFrames {
                minHoldY = min(minHoldY, item.lowestY)
                maxHoldY = max(maxHoldY, item.lowestY)
            }
            now += 1.0 / 60.0
        }

        return (item, engine, minHoldY, maxHoldY)
    }

    @Test func grabbingBoxAtMidHeightOrTopStacksCleanlyOntoNeighborBox() throws {
        let shape = try box(0.6, 0.4, 0.5)
        let targetB = DesignItem(shape: shape, basePosition: SIMD3<Float>(0, 0, -0.5), yaw: 0, planeNormal: up)
        let startA = DesignItem(shape: shape, basePosition: SIMD3<Float>(1.0, 0, -0.5), yaw: 0, planeNormal: up)

        for grabY: Float in [0.0, 0.25, 0.5] {
            let outcome = simulateDrag(
                moving: startA,
                others: [targetB],
                grabPoint: SIMD3<Float>(1.0, grabY, -0.5),
                endPoint: SIMD3<Float>(0.0, 0.5, -0.5)
            )
            #expect(abs(outcome.item.lowestY - 0.5) < 1e-3, "Failed to stack when grabbed at y=\(grabY)")
            #expect(abs(outcome.minHoldY - 0.5) < 1e-3, "Oscillated after stacking when grabbed at y=\(grabY)")
            #expect(abs(outcome.maxHoldY - 0.5) < 1e-3)
        }
    }

    @Test func draggingHorizontallyIntoNeighborStopsBesideItInsteadOfStacking() throws {
        let cube = try box(0.5, 0.5, 0.5)
        let targetB = DesignItem(shape: cube, basePosition: SIMD3<Float>(0, 0, -0.5), yaw: 0, planeNormal: up)
        let startA = DesignItem(shape: cube, basePosition: SIMD3<Float>(1.0, 0, -0.5), yaw: 0, planeNormal: up)

        // User grabs A at mid-height and pushes straight across to B's mid-height.
        let outcome = simulateDrag(
            moving: startA,
            others: [targetB],
            grabPoint: SIMD3<Float>(1.0, 0.25, -0.5),
            endPoint: SIMD3<Float>(0.0, 0.25, -0.5)
        )
        #expect(abs(outcome.item.lowestY) < 1e-3)
        #expect(abs(outcome.item.basePosition.x - 0.5) < 0.01)
        #expect(abs(outcome.maxHoldY) < 1e-3)
    }

    @Test func frontToBackAndFrontFaceGrabsStackOntoBoxAndCylinder() throws {
        let cube = try box(0.5, 0.5, 0.5)
        let targetB = DesignItem(shape: cube, basePosition: SIMD3<Float>(0, 0, -0.6), yaw: 0, planeNormal: up)
        let startA = DesignItem(shape: cube, basePosition: SIMD3<Float>(0, 0, 0.3), yaw: 0, planeNormal: up)

        let frontToBack = simulateDrag(
            moving: startA,
            others: [targetB],
            grabPoint: SIMD3<Float>(0, 0.25, 0.3),
            endPoint: SIMD3<Float>(0, 0.5, -0.6)
        )
        #expect(abs(frontToBack.item.lowestY - 0.5) < 1e-3)

        // Grabbing the front face of A (z = -0.3) and dragging sideways onto B's top center.
        let cyl = try cylinder(0.4, 0.5)
        let cylB = DesignItem(shape: cyl, basePosition: SIMD3<Float>(0, 0, -0.5), yaw: 0, planeNormal: up)
        let cylA = DesignItem(shape: cyl, basePosition: SIMD3<Float>(1.0, 0, -0.5), yaw: 0, planeNormal: up)
        let cylStack = simulateDrag(
            moving: cylA,
            others: [cylB],
            grabPoint: SIMD3<Float>(1.0, 0.25, -0.3),
            endPoint: SIMD3<Float>(0.0, 0.5, -0.5)
        )
        #expect(abs(cylStack.item.lowestY - 0.5) < 1e-3)
        #expect(abs(cylStack.minHoldY - 0.5) < 1e-3)
    }

    @Test func stackedItemDropsCleanlyWhenDraggedOffEdge() throws {
        let cube = try box(0.5, 0.5, 0.5)
        let targetB = DesignItem(shape: cube, basePosition: SIMD3<Float>(0, 0, -0.5), yaw: 0, planeNormal: up)
        let startA = DesignItem(shape: cube, basePosition: SIMD3<Float>(1.0, 0, -0.5), yaw: 0, planeNormal: up)

        // Drag from right of B -> across B's top -> keep dragging past B to the left (-1.0).
        let outcome = simulateDrag(
            moving: startA,
            others: [targetB],
            grabPoint: SIMD3<Float>(1.0, 0.5, -0.5),
            endPoint: SIMD3<Float>(-1.0, 0.5, -0.5),
            dragFrames: 90,
            holdFrames: 10
        )
        #expect(abs(outcome.item.lowestY) < 1e-3)
        #expect(outcome.item.basePosition.x < -0.6)
    }

    @Test func draggingBesideNeighborWithLowOverlapStaysOnFloor() throws {
        let cube = try box(0.5, 0.5, 0.5)
        let targetB = DesignItem(shape: cube, basePosition: SIMD3<Float>(0, 0, -0.6), yaw: 0, planeNormal: up)
        // Z = 0.0 keeps A 60 cm in front of B (clear of B on the floor).
        let startA = DesignItem(shape: cube, basePosition: SIMD3<Float>(1.0, 0, 0.0), yaw: 0, planeNormal: up)

        let outcome = simulateDrag(
            moving: startA,
            others: [targetB],
            grabPoint: SIMD3<Float>(1.0, 0.25, 0.0),
            endPoint: SIMD3<Float>(-1.0, 0.25, 0.0)
        )
        #expect(abs(outcome.item.lowestY) < 1e-3)
        #expect(abs(outcome.item.basePosition.x - (-1.0)) < 0.05)
    }

    @Test func climbingOntoThreeHighStackSkipsOccupiedMiddleSupport() throws {
        let wideBase = DesignItem(
            shape: try box(1.0, 1.0, 0.4),
            basePosition: SIMD3<Float>(0, 0, -0.5),
            yaw: 0,
            planeNormal: up
        )
        let middle = DesignItem(
            shape: try box(0.4, 0.4, 0.4),
            basePosition: SIMD3<Float>(0, 0.4, -0.5),
            yaw: 0,
            planeNormal: up
        )
        let moving = DesignItem(
            shape: try box(0.4, 0.4, 0.3),
            basePosition: SIMD3<Float>(1.2, 0, -0.5),
            yaw: 0,
            planeNormal: up
        )

        let outcome = simulateDrag(
            moving: moving,
            others: [wideBase, middle],
            grabPoint: SIMD3<Float>(1.2, 0.15, -0.5),
            endPoint: SIMD3<Float>(0.05, 0.8, -0.5)
        )
        #expect(abs(outcome.item.lowestY - 0.8) < 1e-3)
    }

    // MARK: - Under a tabletop

    /// Top 5 cm thick, 1.2 × 0.8 m, underside at 0.70 m, front edge at z = -0.6.
    private func floatingTabletop() throws -> DesignItem {
        DesignItem(shape: try box(1.2, 0.8, 0.05), basePosition: SIMD3<Float>(0, 0.7, -1.0), yaw: 0, planeNormal: up)
    }

    private func leg(height: Double) throws -> DesignItem {
        DesignItem(shape: try box(0.08, 0.08, height), basePosition: SIMD3<Float>(0, 0, 0), yaw: 0, planeNormal: up)
    }

    @Test func legThatFitsStaysOnFloorWhenDraggedUnderTabletop() throws {
        let outcome = simulateDrag(
            moving: try leg(height: 0.6),
            others: [try floatingTabletop()],
            grabPoint: SIMD3<Float>(0, 0.3, 0.04),
            endPoint: SIMD3<Float>(0, 0.3, -0.76)
        )
        #expect(abs(outcome.item.lowestY) < 1e-3)
        #expect(abs(outcome.item.basePosition.z - (-0.8)) < 0.01)
    }

    @Test func legThatIsTooTallStopsAtTabletopAndSlidesAlongIt() throws {
        let outcome = simulateDrag(
            moving: try leg(height: 0.9),
            others: [try floatingTabletop()],
            grabPoint: SIMD3<Float>(0, 0.3, 0.04),
            endPoint: SIMD3<Float>(0.3, 0.3, -0.76)
        )
        #expect(abs(outcome.item.lowestY) < 1e-3)
        // Front edge at -0.6 plus half the leg.
        #expect(abs(outcome.item.basePosition.z - (-0.56)) < 0.01)
        #expect(abs(outcome.item.basePosition.x - 0.3) < 0.02)
    }

    @Test func pointingAtTabletopClimbsOntoItEvenAfterPassingUnderItsEdge() throws {
        let outcome = simulateDrag(
            moving: try leg(height: 0.3),
            others: [try floatingTabletop()],
            grabPoint: SIMD3<Float>(0, 0.15, 0.04),
            endPoint: SIMD3<Float>(0, 0.75, -1.0)
        )
        #expect(abs(outcome.item.lowestY - 0.75) < 1e-3)
        #expect(abs(outcome.minHoldY - 0.75) < 1e-3)
    }

    // MARK: - What the finger is really on

    /// 0.9 m tall, 0.4 m square, standing in front of whatever is behind it.
    private func tallItem(x: Float, z: Float) throws -> DesignItem {
        DesignItem(shape: try box(0.4, 0.4, 0.9), basePosition: SIMD3<Float>(x, 0, z), yaw: 0, planeNormal: up)
    }

    @Test func topHiddenBehindTheDraggedItemIsNotPointedAt() throws {
        let behind = DesignItem(shape: try box(0.5, 0.5, 0.4), basePosition: SIMD3<Float>(0, 0, -0.8), yaw: 0, planeNormal: up)
        // The ray through the grab point carries on to `behind`'s top. Two frames is a fast swipe.
        for dragFrames in [2, 60] {
            let outcome = simulateDrag(
                moving: try tallItem(x: 0.9, z: 0),
                others: [behind],
                grabPoint: SIMD3<Float>(0.9, 0.8, 0.2),
                endPoint: SIMD3<Float>(0, 0.8, 0.2),
                dragFrames: dragFrames
            )
            #expect(abs(outcome.item.lowestY) < 1e-3, "Jumped onto the item behind in \(dragFrames) frames")
            #expect(abs(outcome.item.basePosition.x) < 0.01)
        }
    }

    @Test func fingerStillOnABlockedItemDoesNotClimbTheTopBehindIt() throws {
        let blocker = DesignItem(shape: try box(0.6, 0.6, 0.5), basePosition: SIMD3<Float>(0, 0, -0.65), yaw: 0, planeNormal: up)
        // Blocked with its front face at z = 0.05; the finger slides up that face to y = 0.75.
        let outcome = simulateDrag(
            moving: try tallItem(x: 0, z: 0.3),
            others: [blocker],
            grabPoint: SIMD3<Float>(0, 0.3, 0.5),
            endPoint: SIMD3<Float>(0, 0.75, 0.05)
        )
        #expect(abs(outcome.item.lowestY) < 1e-3)
        #expect(abs(outcome.item.basePosition.z - (-0.15)) < 0.01)
    }

    @Test func topHiddenBehindAnotherItemIsNotPointedAt() throws {
        let screen = DesignItem(shape: try box(0.8, 0.2, 0.9), basePosition: SIMD3<Float>(0, 0, -0.2), yaw: 0, planeNormal: up)
        let behind = DesignItem(shape: try box(0.4, 0.6, 0.5), basePosition: SIMD3<Float>(0, 0, -0.7), yaw: 0, planeNormal: up)
        let outcome = simulateDrag(
            moving: DesignItem(shape: try box(0.2, 0.2, 0.2), basePosition: SIMD3<Float>(1.0, 0, -0.1), yaw: 0, planeNormal: up),
            others: [screen, behind],
            grabPoint: SIMD3<Float>(1.0, 0.1, 0),
            endPoint: SIMD3<Float>(0, 0.75, -0.1)
        )
        #expect(abs(outcome.item.lowestY) < 1e-3)
    }

    /// The gap in a ring is not solid, so a top seen through it is pointed at.
    @Test func topSeenThroughATorusHoleIsPointedAt() throws {
        let top = DesignItem(shape: try box(0.6, 0.6, 0.3), basePosition: SIMD3<Float>(0, 0, 0), yaw: 0, planeNormal: up)
        let ring = DesignItem(
            shape: .torus(try #require(DesignTorusDimensions(outerDiameterMeters: 0.5, tubeDiameterMeters: 0.05))),
            basePosition: SIMD3<Float>(0, 0.5, 0),
            yaw: 0,
            planeNormal: up
        )
        let dragged = try leg(height: 0.1).with(basePosition: SIMD3<Float>(2, 0, 0), planeNormal: up)
        func pointedItem(atX x: Float) -> UUID? {
            DesignPointedTop.hit(
                target: DesignDragTarget(
                    rayOrigin: SIMD3<Float>(x, 2, 0),
                    rayDirection: SIMD3<Float>(0, -1, 0),
                    grabOffsetXZ: .zero,
                    fallbackXZ: .zero
                ),
                draggedID: dragged.id,
                otherItems: [top, ring]
            )?.itemID
        }
        #expect(pointedItem(atX: 0) == top.id)
        #expect(pointedItem(atX: 0.225) == nil)
    }

    @Test func draggingFromFloorOntoHigherRealPlaneStillClimbsCleanly() throws {
        let shape = try box(0.4, 0.4, 0.4)
        let startA = DesignItem(shape: shape, basePosition: SIMD3<Float>(0.8, 0, -0.3), yaw: 0, planeNormal: up)
        let table = DesignSupportSurface(
            id: .plane(UUID()),
            heightY: 0.75,
            normal: up,
            footprint: DesignXZPolygon.rectangle(centerX: -0.5, centerZ: -0.8, width: 1.4, depth: 1.2, yaw: 0)
        )

        let outcome = simulateDrag(
            moving: startA,
            others: [],
            extraSupports: [table],
            grabPoint: SIMD3<Float>(0.8, 0.2, -0.3),
            endPoint: SIMD3<Float>(-0.5, 0.75, -0.8)
        )
        #expect(abs(outcome.item.lowestY - 0.75) < 1e-3)
        #expect(abs(outcome.minHoldY - 0.75) < 1e-3)
    }
}
