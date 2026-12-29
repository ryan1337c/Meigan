//
//  DesignAssemblyMoveTests.swift
//  MeiganTests
//
//  Dragging a Design Assembly as a rigid whole: parts keep their relative positions, any part
//  can be stopped by an obstacle, and support comes from the parts that rest on it.
//

import Foundation
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignAssemblyMoveTests {
    private let up = SIMD3<Float>(0, 1, 0)

    // MARK: - Scene

    private func box(_ w: Double, _ d: Double, _ h: Double, at base: SIMD3<Float>) throws -> DesignItem {
        let dimensions = try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))
        return DesignItem(dimensions: dimensions, basePosition: base, yaw: 0, planeNormal: up)
    }

    /// 1.2 × 0.8 m top, 4 cm thick, on four 5 cm legs centred 0.5 m and 0.3 m from the middle.
    /// The top is first, so it is the part that was touched.
    private func table(at center: SIMD3<Float> = .zero, legHeight: Double = 0.7) throws -> [DesignItem] {
        let top = try box(1.2, 0.8, 0.04, at: center + [0, Float(legHeight), 0])
        let legs = try [SIMD3<Float>(-0.5, 0, -0.3), [0.5, 0, -0.3], [-0.5, 0, 0.3], [0.5, 0, 0.3]].map {
            try box(0.05, 0.05, legHeight, at: center + $0)
        }
        return [top] + legs
    }

    private func surface(
        heightY: Float = 0,
        centerX: Float = 0,
        width: Float = 20,
        depth: Float = 20
    ) -> DesignSupportSurface {
        DesignSupportSurface(
            id: .plane(UUID()),
            heightY: heightY,
            normal: up,
            footprint: .rectangle(centerX: centerX, centerZ: 0, width: width, depth: depth)
        )
    }

    /// A 2 m high wall across the X axis, facing the origin.
    private func wall(atX x: Float) -> DesignWallPlane {
        DesignWallPlane(
            center: [x, 1, 0],
            normal: [x > 0 ? -1 : 1, 0, 0],
            tangentU: [0, 0, 1],
            tangentV: [0, 1, 0],
            halfWidth: 3,
            halfHeight: 1
        )
    }

    // MARK: - Dragging

    private struct Drag {
        var body: DesignDragBody
        var engine: DesignDragEngine
        var wasBlocked = false
    }

    /// Drags `parts` so the assembly's lead part heads for each target XZ in turn.
    private func drag(
        _ parts: [DesignItem],
        through targets: [DesignDragTarget],
        surfaces: [DesignSupportSurface]? = nil,
        walls: [DesignWallPlane] = [],
        others: [DesignItem] = []
    ) throws -> Drag {
        let supports = (surfaces ?? [surface()]) + others.flatMap(DesignSupportSurface.itemSupports)
        let fits: (DesignPlacementVolume, [DesignItem]) -> Bool = { volume, placed in
            DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                volume: volume, walls: walls, placedItems: placed
            ).isValid
        }
        var drag = Drag(
            body: try #require(DesignDragBody(parts: parts, leadID: parts[0].id)), engine: DesignDragEngine()
        )
        drag.body = drag.engine.begin(
            body: drag.body, planeHit: nil, worldSupports: supports,
            walls: walls, otherItems: others, isFullyValid: fits
        )
        for (index, target) in targets.enumerated() {
            let step = drag.engine.step(
                body: drag.body, target: target, now: TimeInterval(index), worldSupports: supports,
                walls: walls, otherItems: others, isRoughlyValid: fits, isFullyValid: fits
            )
            let accepted = DesignManipulationSolver.acceptedCommit(
                proposed: step, current: drag.body, walls: walls, otherItems: others,
                isFullyValid: { fits($0, others) }
            )
            drag.body = drag.body.moved(to: accepted.basePosition, planeNormal: accepted.planeNormal)
            drag.wasBlocked = accepted.wasBlocked
        }
        return drag
    }

    private func drag(
        _ parts: [DesignItem],
        to targets: SIMD2<Float>...,
        surfaces: [DesignSupportSurface]? = nil,
        walls: [DesignWallPlane] = [],
        others: [DesignItem] = []
    ) throws -> Drag {
        try drag(
            parts, through: targets.map(DesignDragTarget.init(fixedXZ:)),
            surfaces: surfaces, walls: walls, others: others
        )
    }

    /// Every part moved by the same amount as the first.
    private func expectRigid(_ moved: [DesignItem], from parts: [DesignItem]) {
        #expect(moved.map(\.id) == parts.map(\.id))
        for (after, before) in zip(moved, parts) {
            let relative = after.basePosition - moved[0].basePosition
            let original = before.basePosition - parts[0].basePosition
            #expect(simd_distance(relative, original) < 1e-5)
            #expect(after.orientation == before.orientation)
            #expect(after.shape == before.shape)
        }
    }

    // MARK: - Moving as one

    @Test func everyPartMovesByTheSameAmount() throws {
        let parts = try table()
        let moved = try drag(parts, to: [0.4, 0.1], [0.9, -0.6], [1.5, 0.7])
        #expect(!moved.wasBlocked)
        #expect(simd_distance(moved.body.basePosition, [1.5, 0.7, 0.7]) < 1e-4)
        expectRigid(moved.body.parts, from: parts)
    }

    @Test func anObstacleInFrontOfOnePartStopsTheWholeAssembly() throws {
        let parts = try table()
        // Low enough to pass under the top; only the right-hand legs can reach it.
        let block = try box(0.2, 2, 0.3, at: [1.0, 0, 0])
        let moved = try drag(parts, to: [1.5, 0], others: [block])
        #expect(moved.wasBlocked)
        // Leg faces start at x = 0.525 and the block's face is at x = 0.9.
        #expect(abs(moved.body.basePosition.x - 0.375) < 0.002)
        expectRigid(moved.body.parts, from: parts)
    }

    @Test func theOverhangingTopIsStoppedByAWall() throws {
        let parts = try table()
        let moved = try drag(parts, to: [3, 0], walls: [wall(atX: 2)])
        #expect(moved.wasBlocked)
        #expect(moved.body.basePosition.x > 1.3)
        #expect(moved.body.basePosition.x <= 1.4)
        expectRigid(moved.body.parts, from: parts)
    }

    @Test func aBlockedAssemblySlidesAlongTheObstacle() throws {
        let parts = try table()
        let moved = try drag(parts, to: [2, 1], walls: [wall(atX: 1)])
        #expect(moved.wasBlocked)
        #expect(moved.body.basePosition.x < 0.41)
        #expect(abs(moved.body.basePosition.z - 1) < 0.01)
        expectRigid(moved.body.parts, from: parts)
    }

    /// The legs alone would fit through in one stride of the wide top.
    @Test func thinPartsDoNotSkipThroughAThinObstacle() throws {
        let parts = try table()
        let fence = try box(0.01, 2, 0.3, at: [0.75, 0, 0])
        let moved = try drag(parts, to: [0.6, 0], others: [fence])
        #expect(moved.wasBlocked)
        #expect(abs(moved.body.basePosition.x - 0.22) < 0.002)
    }

    /// Different parts meet different obstacles; the nearest one decides.
    @Test func theFirstContactOfAnyPartWins() throws {
        let parts = try table()
        let low = try box(0.2, 0.2, 0.3, at: [0.9, 0, 0.3])
        let high = try box(0.2, 0.2, 1.0, at: [0.8, 0, 0])
        let moved = try drag(parts, to: [1.0, 0], others: [low, high])
        #expect(moved.wasBlocked)
        // The top reaches `high` (face at 0.7) after 0.1 m, before the leg reaches `low` (0.8).
        #expect(moved.body.basePosition.x <= 0.101)
        #expect(moved.body.parts.allSatisfy { part in
            [low, high].allSatisfy { !DesignPlacedItemOverlap.overlaps(DesignPlacementVolume(item: part), $0) }
        })
    }

    // MARK: - What the assembly rests on

    /// A 1 m square top on one 10 cm leg, touched by its top.
    private func pedestal(at center: SIMD3<Float>) throws -> [DesignItem] {
        [try box(1, 1, 0.04, at: center + [0, 0.7, 0]), try box(0.1, 0.1, 0.7, at: center)]
    }

    @Test func anOverhangingTopDoesNotHoldTheAssemblyOnItsSupport() throws {
        // A platform ending at x = 1, half a metre above the floor.
        let platform = surface(heightY: 0.5, width: 2, depth: 2)
        let parts = try pedestal(at: [0.5, 0.5, 0])

        let overhanging = try drag(parts, to: [0.9, 0], surfaces: [platform, surface()])
        #expect(abs(overhanging.body.lowestY - 0.5) < 1e-4)

        // The leg has left the platform while 30% of the top is still above it.
        let left = try drag(parts, to: [0.9, 0], [1.2, 0], surfaces: [platform, surface()])
        #expect(abs(left.body.lowestY) < 1e-4)
        expectRigid(left.body.parts, from: parts)
    }

    @Test func aSurfaceBetweenTheLegsIsNotClimbed() throws {
        let stool = surface(heightY: 0.4, width: 0.3, depth: 0.3)
        let parts = try table(at: [-3, 0, 0])
        let moved = try drag(parts, to: [0, 0], surfaces: [surface(), stool])
        #expect(!moved.wasBlocked)
        #expect(simd_distance(moved.body.basePosition, [0, 0.7, 0]) < 1e-4)
    }

    @Test func theAssemblyClimbsASurfaceMostOfItsLegsAreOn() throws {
        let platform = surface(heightY: 0.3, centerX: 3, width: 2, depth: 2)
        let parts = try table()
        let moved = try drag(parts, to: [3, 0], surfaces: [surface(), platform])
        #expect(abs(moved.body.lowestY - 0.3) < 1e-4)
        expectRigid(moved.body.parts, from: parts)
    }

    // MARK: - Pointing at another item's top

    private let camera = SIMD3<Float>(0, 3, 3)

    /// Finger rays from `camera` through points evenly spaced between `start` and `end`.
    private func rays(from start: SIMD3<Float>, to end: SIMD3<Float>, count: Int, hold: Int = 20) -> [SIMD3<Float>] {
        (1...count + hold).map { start + (end - start) * min(Float($0) / Float(count), 1) }
    }

    /// Drags by the point `grab` on one of `parts`, keeping the finger on each of `points` in turn.
    /// Returns the final body and the heights it rested at while the finger was held still.
    private func dragByFinger(
        _ parts: [DesignItem],
        grab: SIMD3<Float>,
        to end: SIMD3<Float>,
        others: [DesignItem]
    ) throws -> (body: DesignDragBody, heldHeights: [Float]) {
        let supports = [surface()] + others.flatMap(DesignSupportSurface.itemSupports)
        let fits: (DesignPlacementVolume, [DesignItem]) -> Bool = { volume, placed in
            DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: volume, walls: [], placedItems: placed).isValid
        }
        var engine = DesignDragEngine()
        var body = engine.begin(
            body: try #require(DesignDragBody(parts: parts, leadID: parts[0].id)),
            grabPoint: grab, planeHit: nil, worldSupports: supports, otherItems: others, isFullyValid: fits
        )
        var heldHeights: [Float] = []
        for (frame, point) in rays(from: grab, to: end, count: 60).enumerated() {
            let target = DesignDragTarget(
                rayOrigin: camera, rayDirection: simd_normalize(point - camera),
                grabOffsetXZ: engine.grabOffsetXZ, fallbackXZ: body.baseXZ
            )
            // Slower than the lock against switching straight back, so any flicker shows.
            let step = engine.step(
                body: body, target: target, now: TimeInterval(frame) * 0.2, worldSupports: supports,
                walls: [], otherItems: others, isRoughlyValid: fits, isFullyValid: fits
            )
            let accepted = DesignManipulationSolver.acceptedCommit(
                proposed: step, current: body, walls: [], otherItems: others, isFullyValid: { fits($0, others) }
            )
            body = body.moved(to: accepted.basePosition, planeNormal: accepted.planeNormal)
            if frame >= 60 { heldHeights.append(body.lowestY) }
        }
        return (body, heldHeights)
    }

    @Test func pointingAtALargeTopPutsTheWholeAssemblyOnIt() throws {
        let parts = try table(at: [-2, 0, 0], legHeight: 0.4)
        let stage = try box(2, 2, 0.3, at: [1, 0, 0])
        let moved = try dragByFinger(parts, grab: [-2, 0.44, 0], to: [1, 0.3, 0], others: [stage])
        #expect(abs(moved.body.lowestY - 0.3) < 1e-3)
        #expect(moved.heldHeights.allSatisfy { abs($0 - 0.3) < 1e-3 })
        expectRigid(moved.body.parts, from: parts)
    }

    /// Standing the table there would leave every leg in the air.
    @Test func pointingAtATopTooSmallForTheLegsDoesNotClimbIt() throws {
        let parts = try table(at: [-2, 0, 0], legHeight: 0.4)
        let stool = try box(0.3, 0.3, 0.5, at: [1, 0, 0])
        let moved = try dragByFinger(parts, grab: [-2, 0.44, 0], to: [1, 0.5, 0], others: [stool])
        #expect(moved.heldHeights.allSatisfy { abs($0) < 1e-3 })
        expectRigid(moved.body.parts, from: parts)
    }

    @Test func theAssemblyDropsToTheFloorWhenDraggedOffAnItem() throws {
        let stage = try box(2, 2, 0.3, at: [0, 0, 0])
        let parts = try table(at: [0, 0.3, 0], legHeight: 0.4)
        let moved = try dragByFinger(parts, grab: [0, 0.74, 0], to: [2.6, 0.74, 0], others: [stage])
        #expect(abs(moved.body.lowestY) < 1e-3)
        #expect(moved.body.basePosition.x > 1.5)
        expectRigid(moved.body.parts, from: parts)
    }

    /// At floor level the low, wide top would be inside the stage, so the drop lands beside it.
    @Test func anOverhangingTopClearsTheItemItDropsBeside() throws {
        let stage = try box(2, 2, 0.5, at: [0, 0, 0])
        let parts = [try box(1, 1, 0.04, at: [0.8, 0.7, 0]), try box(0.1, 0.1, 0.2, at: [0.8, 0.5, 0])]
        let moved = try drag(parts, to: [1.3, 0], others: [stage])
        #expect(!moved.wasBlocked)
        #expect(abs(moved.body.lowestY) < 1e-4)
        #expect(abs(moved.body.basePosition.x - 1.5) < 0.005)
        expectRigid(moved.body.parts, from: parts)
    }

    // MARK: - Starting inside a wall

    @Test func anAssemblyFoundInsideAWallLeavesOnTheSideMostOfItIsOn() throws {
        // The newly scanned wall runs through the right-hand legs, just inside their centres.
        let parts = try table()
        let moved = try drag(parts, to: [0, 0], walls: [wall(atX: 0.49)])
        #expect(moved.body.basePosition.x < -0.1)
        #expect(moved.body.basePosition.x > -0.2)
        expectRigid(moved.body.parts, from: parts)
    }
}
