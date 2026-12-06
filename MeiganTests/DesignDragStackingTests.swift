//
//  DesignDragStackingTests.swift
//  MeiganTests
//
//  Regression tests for stacking Design Items via 3D camera-ray dragging:
//  eliminating floor-projection grab parallax, climbing when pushing into or aiming
//  at another item's top, post-climb stability, slide-off, multi-tier stacking, and
//  passing beside an item without unintended climbing.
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

    @Test func draggingHorizontallyIntoNeighborStacksInsteadOfBlockingRed() throws {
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
        #expect(abs(outcome.item.lowestY - 0.5) < 1e-3)
        #expect(abs(outcome.item.basePosition.x) < 0.05)
        #expect(abs(outcome.minHoldY - 0.5) < 1e-3)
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

        // Drag from right of B -> onto B -> keep dragging past B to the left (-1.0).
        let outcome = simulateDrag(
            moving: startA,
            others: [targetB],
            grabPoint: SIMD3<Float>(1.0, 0.25, -0.5),
            endPoint: SIMD3<Float>(-1.0, 0.25, -0.5),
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
