import Foundation
import Testing
import simd
@testable import Meigan

struct DesignCollisionTests {
    private func dims(_ w: Double, _ d: Double, _ h: Double) throws -> DesignDimensions {
        try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))
    }

    // MARK: - Placed Design Item OBB–OBB overlap

    @Test func placedItemOverlapDetectsIntersectionAndAllowsFlushOrStackedItems() throws {
        let itemDims = try dims(1.0, 1.0, 0.5)
        let placed = DesignItem(
            dimensions: itemDims,
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )

        // Overlapping by 10 cm -> blocked
        let overlapping = DesignPlacementVolume(basePosition: SIMD3<Float>(0.9, 0, 0), yaw: 0, dimensions: itemDims)
        #expect(DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: overlapping, walls: [], placedItems: [placed]) == .blockedWhole)

        // Flush side-by-side (center distance = 1.0 m) -> valid
        let flush = DesignPlacementVolume(basePosition: SIMD3<Float>(1.0, 0, 0), yaw: 0, dimensions: itemDims)
        #expect(DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: flush, walls: [], placedItems: [placed]) == .valid)

        // Item on a table 0.7 m above floor item -> valid
        let onTable = DesignPlacementVolume(basePosition: SIMD3<Float>(0, 0.7, 0), yaw: 0, dimensions: itemDims)
        #expect(DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: onTable, walls: [], placedItems: [placed]) == .valid)

        // Rotated 45° corner poking into placed item -> blocked
        let rotated = DesignPlacementVolume(basePosition: SIMD3<Float>(1.1, 0, 0), yaw: .pi / 4, dimensions: itemDims)
        #expect(DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: rotated, walls: [], placedItems: [placed]) == .blockedWhole)
    }

    /// A 45° roll increases the XZ diagonal reach so a 2 mm true overlap is still inside the
    /// old 5 mm face skin (~7 mm along the diagonal) but is blocked at the 0.5 mm skin.
    @Test func tiltedCornerTwoMillimetersInsideNeighborIsBlocked() throws {
        let cube = try dims(0.5, 0.5, 0.5)
        let neighbor = DesignItem(
            dimensions: cube,
            basePosition: .zero,
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        let roll = DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 0, 0, 45))
        let half = Float(0.25)
        let reachX = half * sqrtf(2)
        let overlap: Float = 0.002
        let volume = DesignPlacementVolume(
            basePosition: SIMD3<Float>(half + reachX - overlap, reachX - half, 0),
            orientation: roll,
            dimensions: cube
        )
        #expect(DesignCollisionGeometry.evaluateWallsAndPlacedItems(
            volume: volume,
            walls: [],
            placedItems: [neighbor]
        ) == .blockedWhole)
        #expect(abs(DesignPlacementVolume.placedItemOverlapToleranceMeters - 0.0005) < 1e-8)
    }

    // MARK: - OBB–Triangle & 1.5 cm supporting-surface margin

    @Test func obbTriangleIgnoresGeometryWithinSupportingSurfaceMargin() throws {
        let volume = DesignPlacementVolume(
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0,
            dimensions: try dims(1.0, 1.0, 0.5)
        )
        let sceneOBB = try #require(volume.trimmedForSceneCollision())

        // Floor triangle at y = 0.01 (within 1.5 cm margin) -> ignored
        let floorHit = DesignCollisionGeometry.obbIntersectsTriangle(
            sceneOBB,
            SIMD3<Float>(-2, 0.01, -2),
            SIMD3<Float>( 2, 0.01, -2),
            SIMD3<Float>( 0, 0.01,  2)
        )
        #expect(!floorHit)

        // Obstacle triangle at y = 0.20 inside the box -> detected
        let obstacleHit = DesignCollisionGeometry.obbIntersectsTriangle(
            sceneOBB,
            SIMD3<Float>(-0.2, 0.2, -0.2),
            SIMD3<Float>( 0.2, 0.2, -0.2),
            SIMD3<Float>( 0.0, 0.4,  0.2)
        )
        #expect(obstacleHit)
    }

    // MARK: - Bounded vertical wall plane

    @Test func wallIntersectionRespectsBoundsAndProducesWallSplit() throws {
        // Wall at z = -0.5, spanning x in [-1, 1], y in [0, 2], facing +Z (toward camera)
        let wall = DesignWallPlane(
            center: SIMD3<Float>(0, 1.0, -0.5),
            normal: SIMD3<Float>(0, 0, 1),
            tangentU: SIMD3<Float>(1, 0, 0),
            tangentV: SIMD3<Float>(0, 1, 0),
            halfWidth: 1.0,
            halfHeight: 1.0
        )

        // 1 m deep box centered at z = -0.3 -> spans z in [-0.8, +0.2], split by wall at z = -0.5
        let splitting = DesignPlacementVolume(
            basePosition: SIMD3<Float>(0, 0, -0.3),
            yaw: 0,
            dimensions: try dims(0.8, 1.0, 0.6)
        )
        let splitResult = DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: splitting, walls: [wall], placedItems: [])
        #expect(splitResult == .blockedByWalls([wall]))

        // Same z = -0.3, but shifted past the wall's right edge (doorway at x = 2.0) -> valid
        let inDoorway = DesignPlacementVolume(
            basePosition: SIMD3<Float>(2.0, 0, -0.3),
            yaw: 0,
            dimensions: try dims(0.8, 1.0, 0.6)
        )
        let doorwayResult = DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: inDoorway, walls: [wall], placedItems: [])
        #expect(doorwayResult == .valid)
    }

    @Test func cornerWithTwoWallsSplitsBothIntersectingSides() throws {
        let backWall = DesignWallPlane(
            center: SIMD3<Float>(0, 1.0, -0.3),
            normal: SIMD3<Float>(0, 0, 1),
            tangentU: SIMD3<Float>(1, 0, 0),
            tangentV: SIMD3<Float>(0, 1, 0),
            halfWidth: 2.0,
            halfHeight: 1.5
        )
        let rightWall = DesignWallPlane(
            center: SIMD3<Float>(0.3, 1.0, 0),
            normal: SIMD3<Float>(-1, 0, 0),
            tangentU: SIMD3<Float>(0, 0, 1),
            tangentV: SIMD3<Float>(0, 1, 0),
            halfWidth: 2.0,
            halfHeight: 1.5
        )
        let volume = DesignPlacementVolume(
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0,
            dimensions: try dims(1.0, 1.0, 0.6)
        )

        let result = DesignCollisionGeometry.evaluateWallsAndPlacedItems(
            volume: volume,
            walls: [backWall, rightWall],
            placedItems: []
        )
        #expect(result == .blockedByWalls([backWall, rightWall]))

        let split = try #require(DesignCollisionGeometry.splitFootprint(volume: volume, byWalls: [backWall, rightWall]))
        #expect(split.blockedPolygons.count == 2)
        // Clear region is x in [-0.5, 0.3] (0.8) × z in [-0.3, 0.5] (0.8) = 0.64 m²
        let clearArea = DesignCollisionGeometry.polygonArea(split.clearPolygon)
        let blockedArea = split.blockedPolygons.reduce(Float(0)) { $0 + DesignCollisionGeometry.polygonArea($1) }
        #expect(abs(clearArea - 0.64) < 1e-4)
        #expect(abs((clearArea + blockedArea) - 1.0) < 1e-4)
    }

    // MARK: - Footprint split math

    @Test func footprintSplitConservesTotalAreaForAxisAlignedAndAngledWalls() throws {
        let volume = DesignPlacementVolume(
            basePosition: SIMD3<Float>(0, 0, 0),
            yaw: 0.4,
            dimensions: try dims(1.0, 0.6, 0.8)
        )
        let wall = DesignWallPlane(
            center: SIMD3<Float>(0.1, 1.0, 0.05),
            normal: simd_normalize(SIMD3<Float>(1, 0, 1)),
            tangentU: simd_normalize(SIMD3<Float>(-1, 0, 1)),
            tangentV: SIMD3<Float>(0, 1, 0),
            halfWidth: 2.0,
            halfHeight: 1.5
        )

        let split = try #require(DesignCollisionGeometry.splitFootprint(volume: volume, byWalls: [wall]))
        let clearArea = DesignCollisionGeometry.polygonArea(split.clearPolygon)
        let blockedArea = split.blockedPolygons.reduce(Float(0)) { $0 + DesignCollisionGeometry.polygonArea($1) }
        #expect(clearArea > 0.05)
        #expect(blockedArea > 0.05)
        #expect(abs((clearArea + blockedArea) - 0.6) < 1e-4)
    }

    // MARK: - 15–20 Hz throttle & 150 ms hysteresis

    @Test func hysteresisAppliesInitialSampleImmediatelyAndHoldsFlipsFor150ms() {
        var h = DesignFitHysteresis(checkInterval: 0.055, flipHoldDuration: 0.15)

        // First evaluation is immediate
        #expect(h.shouldEvaluate(at: 1.0))
        #expect(h.record(.valid, at: 1.0) == .valid)

        // Throttled inside 55 ms window
        #expect(!h.shouldEvaluate(at: 1.03))
        #expect(h.shouldEvaluate(at: 1.06))

        // Brief blocked readings under 150 ms do not flip yet
        #expect(h.record(.blockedWhole, at: 1.06) == .valid)
        #expect(h.record(.blockedWhole, at: 1.15) == .valid)

        // Sustained >= 150 ms flips to blocked
        #expect(h.record(.blockedWhole, at: 1.22) == .blockedWhole)

        // Single valid flicker resets pending flip when blocked returns
        #expect(h.record(.valid, at: 1.28) == .blockedWhole)
        #expect(h.record(.blockedWhole, at: 1.34) == .blockedWhole)
        #expect(h.record(.valid, at: 1.40) == .blockedWhole)

        // Reset clears initial sample so next check is immediate
        h.reset()
        #expect(h.shouldEvaluate(at: 1.41))
        #expect(h.record(.blockedWhole, at: 1.41) == .blockedWhole)
    }
}
