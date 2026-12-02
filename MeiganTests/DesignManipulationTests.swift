import Foundation
import Testing
import simd
@testable import Meigan

struct DesignManipulationTests {
    private func dims(_ w: Double, _ d: Double, _ h: Double) throws -> DesignDimensions {
        try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))
    }

    @Test func sameLevelDragMovesDirectlyWhenClear() throws {
        let item = DesignItem(
            dimensions: try dims(0.6, 0.6, 0.5),
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0.3,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )

        let result = DesignManipulationSolver.resolveDragStep(
            item: item,
            targetPosition: SIMD3<Float>(0.5, 0.005, -0.4), // within 2 cm -> same level
            targetNormal: SIMD3<Float>(0, 1, 0),
            walls: [],
            otherItems: [],
            isValidVolume: { _ in true }
        )

        #expect(!result.wasBlocked)
        #expect(abs(result.basePosition.x - 0.5) < 1e-4)
        #expect(abs(result.basePosition.y - 0.0) < 1e-6) // keeps supporting plane height
        #expect(abs(result.basePosition.z - (-0.4)) < 1e-4)
    }

    @Test func sameLevelDiagonalDragStopsAtWallAndSlidesAlongIt() throws {
        // Wall at z = -0.5 facing +Z
        let wall = DesignWallPlane(
            center: SIMD3<Float>(0, 1.0, -0.5),
            normal: SIMD3<Float>(0, 0, 1),
            tangentU: SIMD3<Float>(1, 0, 0),
            tangentV: SIMD3<Float>(0, 1, 0),
            halfWidth: 3.0,
            halfHeight: 1.5
        )
        // 0.6 × 0.6 × 0.5 box at (0, 0, 0) -> halfDepth = 0.3, so closest valid z is -0.2
        let item = DesignItem(
            dimensions: try dims(0.6, 0.6, 0.5),
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )

        let check: (DesignPlacementVolume) -> Bool = { vol in
            DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                volume: vol,
                walls: [wall],
                placedItems: []
            ).isValid
        }

        // Drag diagonally into the wall: target (1.0, 0, -1.0)
        let result = DesignManipulationSolver.resolveDragStep(
            item: item,
            targetPosition: SIMD3<Float>(1.0, 0, -1.0),
            targetNormal: SIMD3<Float>(0, 1, 0),
            walls: [wall],
            otherItems: [],
            isValidVolume: check
        )

        #expect(result.wasBlocked)
        // Must never commit an overlapping pose
        let committedVolume = DesignPlacementVolume(basePosition: result.basePosition, yaw: item.yaw, dimensions: item.dimensions)
        #expect(check(committedVolume))
        // Stopped near contact with wall (z >= -0.2) AND slid substantially toward x = 1.0
        #expect(result.basePosition.z >= -0.205)
        #expect(result.basePosition.z <= -0.15)
        #expect(result.basePosition.x > 0.85)
    }

    @Test func sameLevelDiagonalDragSlidesAlongAnotherPlacedItem() throws {
        let blocker = DesignItem(
            dimensions: try dims(1.0, 1.0, 0.6),
            basePosition: SIMD3<Float>(0, 0, -1.0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        let moving = DesignItem(
            dimensions: try dims(0.6, 0.6, 0.6),
            basePosition: SIMD3<Float>(0, 0, 0.2),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )

        let check: (DesignPlacementVolume) -> Bool = { vol in
            DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                volume: vol,
                walls: [],
                placedItems: [blocker]
            ).isValid
        }

        // Drag diagonally toward blocker and to the right (+X)
        let result = DesignManipulationSolver.resolveDragStep(
            item: moving,
            targetPosition: SIMD3<Float>(0.8, 0, -0.8),
            targetNormal: SIMD3<Float>(0, 1, 0),
            walls: [],
            otherItems: [blocker],
            isValidVolume: check
        )

        #expect(result.wasBlocked)
        let committedVolume = DesignPlacementVolume(basePosition: result.basePosition, yaw: moving.yaw, dimensions: moving.dimensions)
        #expect(check(committedVolume))
        #expect(result.basePosition.x > 0.5)
    }

    @Test func resolveDragStepLocksHeightToCurrentSupportPlane() throws {
        let item = DesignItem(
            dimensions: try dims(0.4, 0.4, 0.3),
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        // Stacking height is decided by DesignSupportResolver; the solver stays on the current plane.
        let result = DesignManipulationSolver.resolveDragStep(
            item: item,
            targetPosition: SIMD3<Float>(0.2, 0.85, -0.3),
            targetNormal: SIMD3<Float>(0, 1, 0),
            walls: [],
            otherItems: [],
            isValidVolume: { _ in true }
        )
        #expect(!result.wasBlocked)
        #expect(abs(result.basePosition.x - 0.2) < 1e-4)
        #expect(abs(result.basePosition.y) < 1e-6)
        #expect(abs(result.basePosition.z - (-0.3)) < 1e-4)
    }

    @Test func raycastItemTopFacesHitsOtherItemTopAndIgnoresSelf() throws {
        let lower = DesignItem(
            dimensions: try dims(1.0, 1.0, 0.5),
            basePosition: SIMD3<Float>(0, 0, -1.0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        let dragged = DesignItem(
            dimensions: try dims(0.4, 0.4, 0.3),
            basePosition: SIMD3<Float>(1.5, 0, -1.0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )

        // Ray from camera (0, 1.5, 0) straight toward top center of `lower` at (0, 0.5, -1.0)
        let origin = SIMD3<Float>(0, 1.5, 0)
        let dir = simd_normalize(SIMD3<Float>(0, 0.5, -1.0) - origin)

        let hit = DesignManipulationSolver.raycastItemTopFaces(
            rayOrigin: origin,
            rayDirection: dir,
            items: [lower, dragged],
            excludingID: dragged.id
        )
        let unwrapped = try #require(hit)
        #expect(unwrapped.itemID == lower.id)
        #expect(abs(unwrapped.point.y - 0.5) < 1e-4)
        #expect(abs(unwrapped.point.x) < 1e-4)
        #expect(abs(unwrapped.point.z - (-1.0)) < 1e-4)

        // Excluding `lower` itself returns nil
        let selfIgnored = DesignManipulationSolver.raycastItemTopFaces(
            rayOrigin: origin,
            rayDirection: dir,
            items: [lower],
            excludingID: lower.id
        )
        #expect(selfIgnored == nil)
    }

    @Test func twistCommitsClearYawAndRejectsOverlappingYaw() throws {
        let wall = DesignWallPlane(
            center: SIMD3<Float>(0, 1.0, -0.35),
            normal: SIMD3<Float>(0, 0, 1),
            tangentU: SIMD3<Float>(1, 0, 0),
            tangentV: SIMD3<Float>(0, 1, 0),
            halfWidth: 2.0,
            halfHeight: 1.5
        )
        // Long narrow box (1.2 wide × 0.4 deep) parallel to wall at z = 0: clear at yaw = 0, hits wall at yaw = pi/2
        let item = DesignItem(
            dimensions: try dims(1.2, 0.4, 0.5),
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )

        let check: (DesignPlacementVolume) -> Bool = { vol in
            DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                volume: vol,
                walls: [wall],
                placedItems: []
            ).isValid
        }

        let blocked = DesignManipulationSolver.resolveTwistStep(
            item: item,
            candidateYaw: .pi / 2,
            isValidVolume: check
        )
        #expect(blocked.wasBlocked)
        #expect(blocked.yaw >= -1e-5 && blocked.yaw < .pi / 2)
        #expect(check(DesignPlacementVolume(
            basePosition: item.basePosition,
            yaw: blocked.yaw,
            dimensions: item.dimensions
        )))

        let clear = DesignManipulationSolver.resolveTwistStep(
            item: item,
            candidateYaw: 0.05,
            isValidVolume: check
        )
        #expect(!clear.wasBlocked)
        #expect(abs(clear.yaw - 0.05) < 1e-6)
    }

    @Test func twistMayBeginFromAnywhereWhenSelectedButNotMidDragOrWithoutSelection() {
        // Replaces the pass-3 on-item hit-test: location is irrelevant; selection is not.
        #expect(DesignTwistPolicy.canBegin(hasSelection: true, isDragging: false))
        #expect(!DesignTwistPolicy.canBegin(hasSelection: false, isDragging: false))
        #expect(!DesignTwistPolicy.canBegin(hasSelection: false, isDragging: true))
        #expect(!DesignTwistPolicy.canBegin(hasSelection: true, isDragging: true))
    }

    @Test func twistTargetYawAppliesRotationGain() {
        #expect(abs(DesignTwistPolicy.rotationGain - 1.5) < 1e-6)
        let start: Float = 0.25
        let gesture: Float = 0.20
        let target = DesignTwistPolicy.targetYaw(startYaw: start, gestureRotation: gesture)
        #expect(abs(target - (start - gesture * 1.5)) < 1e-6)
    }

    @Test func twistSweepCommitsLargeClearDeltaAndDoesNotSkipThroughAWall() throws {
        let wall = DesignWallPlane(
            center: SIMD3<Float>(0, 1.0, -0.35),
            normal: SIMD3<Float>(0, 0, 1),
            tangentU: SIMD3<Float>(1, 0, 0),
            tangentV: SIMD3<Float>(0, 1, 0),
            halfWidth: 2.0,
            halfHeight: 1.5
        )
        let item = DesignItem(
            dimensions: try dims(1.2, 0.4, 0.5),
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        let check: (DesignPlacementVolume) -> Bool = { vol in
            DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                volume: vol,
                walls: [wall],
                placedItems: []
            ).isValid
        }

        // Open space: a large gained-size delta must be accepted in full, not capped.
        let openCheck: (DesignPlacementVolume) -> Bool = { vol in
            DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                volume: vol, walls: [], placedItems: []
            ).isValid
        }
        let far = DesignManipulationSolver.resolveTwistStep(
            item: item,
            candidateYaw: 2.0,
            isValidVolume: openCheck
        )
        #expect(!far.wasBlocked)
        #expect(abs(far.yaw - 2.0) < 1e-5)

        // yaw = 0 and yaw = π are clear; yaw = π/2 overlaps the wall. The sweep must
        // stop before the wall rather than accept the far-side pose.
        let through = DesignManipulationSolver.resolveTwistStep(
            item: item,
            candidateYaw: .pi,
            isValidVolume: check
        )
        #expect(through.wasBlocked)
        #expect(through.yaw >= -1e-5 && through.yaw < .pi / 2)
        #expect(check(DesignPlacementVolume(
            basePosition: item.basePosition,
            yaw: through.yaw,
            dimensions: item.dimensions
        )))
    }


    @Test func fastSwipeThroughWallDoesNotCommitOverlap() throws {
        let wall = DesignWallPlane(
            center: SIMD3<Float>(0, 1.0, -0.8),
            normal: SIMD3<Float>(0, 0, 1),
            tangentU: SIMD3<Float>(1, 0, 0),
            tangentV: SIMD3<Float>(0, 1, 0),
            halfWidth: 3.0,
            halfHeight: 1.5
        )
        // 0.4 m deep box at the origin: front face at z = -0.2, wall at z = -0.8
        let item = DesignItem(
            dimensions: try dims(0.6, 0.4, 0.5),
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        let check: (DesignPlacementVolume) -> Bool = { vol in
            DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                volume: vol,
                walls: [wall],
                placedItems: []
            ).isValid
        }

        // One large step past the wall, as if the finger jumped a long way in a single frame.
        let result = DesignManipulationSolver.resolveDragStep(
            item: item,
            targetPosition: SIMD3<Float>(0, 0, -2.5),
            targetNormal: SIMD3<Float>(0, 1, 0),
            walls: [wall],
            otherItems: [],
            isValidVolume: check
        )

        let committed = DesignPlacementVolume(
            basePosition: result.basePosition,
            yaw: item.yaw,
            dimensions: item.dimensions
        )
        #expect(check(committed))
        #expect(result.wasBlocked)
        // Must stay on the starting side of the wall, just off the 2.5 cm slab.
        // halfDepth 0.2 + halfThickness 0.0125 = 0.2125, contact z ≈ -0.8 + 0.2125 = -0.5875
        #expect(result.basePosition.z > -0.62)
        #expect(result.basePosition.z < -0.50)
    }

    @Test func overlappingBoxCanBeDraggedOutOfWall() throws {
        let wall = DesignWallPlane(
            center: SIMD3<Float>(0, 1.0, 0),
            normal: SIMD3<Float>(0, 0, 1),
            tangentU: SIMD3<Float>(1, 0, 0),
            tangentV: SIMD3<Float>(0, 1, 0),
            halfWidth: 3.0,
            halfHeight: 1.5
        )
        // 0.6 m deep box centred on the wall so it is already overlapping.
        let item = DesignItem(
            dimensions: try dims(0.6, 0.6, 0.5),
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        let check: (DesignPlacementVolume) -> Bool = { vol in
            DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                volume: vol,
                walls: [wall],
                placedItems: []
            ).isValid
        }
        #expect(!check(DesignPlacementVolume(item: item)))

        let result = DesignManipulationSolver.resolveDragStep(
            item: item,
            targetPosition: SIMD3<Float>(0, 0, 1.2),
            targetNormal: SIMD3<Float>(0, 1, 0),
            walls: [wall],
            otherItems: [],
            isValidVolume: check
        )

        let committed = DesignPlacementVolume(
            basePosition: result.basePosition,
            yaw: item.yaw,
            dimensions: item.dimensions
        )
        #expect(check(committed))
        // Pushed back into the room along +Z, clear of the slab.
        #expect(result.basePosition.z > 0.30)
    }
}
