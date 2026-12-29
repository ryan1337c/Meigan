//
//  DesignShapeCollisionTests.swift
//  MeiganTests
//
//  Correctness and cross-shape consistency tests for transform-backed `DesignConvexHull`,
//  local-space triangle SAT, precomputed XZ wall slab checks, O(N) polygon outset,
//  bounded mesh support sampling, and upright `verticalHalfExtent`.
//

import Foundation
import Testing
import simd
@testable import Meigan

struct DesignShapeCollisionTests {
    private let up = SIMD3<Float>(0, 1, 0)

    private func cylinder(_ d: Double = 0.4, _ h: Double = 0.5) throws -> DesignShape {
        .cylinder(try #require(DesignCylinderDimensions(diameterMeters: d, heightMeters: h)))
    }

    private func box(_ w: Double = 0.6, _ d: Double = 0.4, _ h: Double = 0.5) throws -> DesignShape {
        .box(try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h)))
    }

    @Test func transformBackedConvexHullMatchesDirectVertexOperations() throws {
        let shape = try cylinder(0.4, 0.6)
        let orientation = DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 20, 35, -15))
        let pose = DesignItemPose(basePosition: SIMD3<Float>(0.7, 0.2, -0.9), orientation: orientation)

        guard case .convexHull(let hull) = shape.collisionVolume(at: pose) else {
            Issue.record("Expected cylinder collision volume to be .convexHull")
            return
        }

        // Translated hull shifts every world vertex and centroid by the exact offset.
        let shift = SIMD3<Float>(0.3, -0.1, 0.4)
        let shifted = hull.translated(by: shift)
        #expect(simd_distance(shifted.centroid, hull.centroid + shift) < 1e-5)
        for (a, b) in zip(hull.vertices, shifted.vertices) {
            #expect(simd_distance(b, a + shift) < 1e-5)
        }

        // Projected interval matches brute-force min/max over world vertices.
        let testDirs: [SIMD3<Float>] = [
            SIMD3<Float>(1, 0, 0),
            SIMD3<Float>(0, 1, 0),
            simd_normalize(SIMD3<Float>(1, 2, -3))
        ]
        for dir in testDirs {
            let fast = hull.projectedInterval(onto: dir)
            let dots = hull.vertices.map { simd_dot($0, dir) }
            let bruteMin = try #require(dots.min())
            let bruteMax = try #require(dots.max())
            #expect(abs(fast.min - bruteMin) < 1e-5)
            #expect(abs(fast.max - bruteMax) < 1e-5)
        }

        // Inset keeps the same centroid and shrinks intervals inward along every face normal.
        let inset = hull.inset(by: 0.01)
        #expect(simd_distance(inset.centroid, hull.centroid) < 1e-5)
        for normal in hull.faceNormals {
            let full = hull.projectedInterval(onto: normal)
            let shrunk = inset.projectedInterval(onto: normal)
            #expect(shrunk.min >= full.min + 0.009)
            #expect(shrunk.max <= full.max - 0.009)
        }
    }

    @Test func localSpaceConvexTriangleSATDetectsHitsAndRejectsClearTriangles() throws {
        let shape = try cylinder(0.4, 0.5)
        let orientation = DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 0, 25, 0))
        let pose = DesignItemPose(basePosition: SIMD3<Float>(0.5, 0, -0.5), orientation: orientation)
        let volume = shape.collisionVolume(at: pose)

        // Triangle passing right through the cylinder's center -> hit.
        #expect(DesignCollisionGeometry.volumeIntersectsTriangle(
            volume,
            SIMD3<Float>(0.4, 0.2, -0.5),
            SIMD3<Float>(0.6, 0.2, -0.5),
            SIMD3<Float>(0.5, 0.35, -0.5)
        ))

        // Triangle inside the bounding OBB corner (r = sqrt(0.18^2 + 0.18^2) ≈ 0.255 > 0.20) -> clear.
        #expect(!DesignCollisionGeometry.volumeIntersectsTriangle(
            volume,
            SIMD3<Float>(0.5 + 0.17, 0.2, -0.5 + 0.17),
            SIMD3<Float>(0.5 + 0.19, 0.2, -0.5 + 0.17),
            SIMD3<Float>(0.5 + 0.18, 0.3, -0.5 + 0.19)
        ))

        // Triangle above the cylinder -> clear.
        #expect(!DesignCollisionGeometry.volumeIntersectsTriangle(
            volume,
            SIMD3<Float>(0.4, 0.7, -0.5),
            SIMD3<Float>(0.6, 0.7, -0.5),
            SIMD3<Float>(0.5, 0.8, -0.4)
        ))
    }

    @Test func wallSlabCollisionWorksForUprightTiltedAndPyramidConvexHulls() throws {
        // Wall at z = -0.3 facing +Z (slab spans z in [-0.3125, -0.2875]).
        let wall = DesignWallPlane(
            center: SIMD3<Float>(0, 1.0, -0.3),
            normal: SIMD3<Float>(0, 0, 1),
            tangentU: SIMD3<Float>(1, 0, 0),
            tangentV: SIMD3<Float>(0, 1, 0),
            halfWidth: 2.0,
            halfHeight: 1.5
        )

        let cyl = try cylinder(0.4, 0.5)
        // Cylinder centered at z = 0 (radius 0.2 -> back at -0.2) -> clear of wall at -0.3.
        let clearCyl = DesignPlacementVolume(basePosition: SIMD3<Float>(0, 0, 0), yaw: 0.4, shape: cyl)
        #expect(DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: clearCyl, walls: [wall], placedItems: []).isValid)

        // Cylinder centered at z = -0.2 (back at -0.4) -> hits wall.
        let hitCyl = DesignPlacementVolume(basePosition: SIMD3<Float>(0, 0, -0.2), yaw: 0.4, shape: cyl)
        #expect(!DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: hitCyl, walls: [wall], placedItems: []).isValid)

        // Tilted cylinder leaning back into the wall -> blocked.
        let tilted = DesignPlacementVolume(
            basePosition: SIMD3<Float>(0, 0, -0.05),
            orientation: DesignOrientation.quaternion(from: DesignEulerAngles(degrees: -45, 0, 0)),
            shape: cyl
        )
        #expect(!DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: tilted, walls: [wall], placedItems: []).isValid)

        // General non-prism convex hull (square pyramid with tilted side faces) verifies
        // `xzEdgeNormals` works even when no side face normal is horizontal.
        let pyramidBase: [SIMD3<Float>] = [
            SIMD3<Float>(-0.2, 0, -0.2),
            SIMD3<Float>( 0.2, 0, -0.2),
            SIMD3<Float>( 0.2, 0,  0.2),
            SIMD3<Float>(-0.2, 0,  0.2),
            SIMD3<Float>( 0.0, 0.5, 0.0)
        ]
        let pyramidHull = DesignConvexHull(
            vertices: pyramidBase,
            faceNormals: [
                SIMD3<Float>(0, -1, 0),
                SIMD3<Float>(0, 0.2, -0.5),
                SIMD3<Float>(0, 0.2,  0.5),
                SIMD3<Float>(-0.5, 0.2, 0),
                SIMD3<Float>( 0.5, 0.2, 0)
            ],
            edgeDirections: [
                SIMD3<Float>(1, 0, 0),
                SIMD3<Float>(0, 0, 1),
                SIMD3<Float>(0.2, 0.5, 0.2),
                SIMD3<Float>(-0.2, 0.5, 0.2)
            ]
        )
        #expect(!DesignWallCollision.volumeIntersectsSlab(.convexHull(pyramidHull), wall: wall, extendDownToY: -0.02))
        #expect(DesignWallCollision.volumeIntersectsSlab(
            .convexHull(pyramidHull.translated(by: SIMD3<Float>(0, 0, -0.15))),
            wall: wall,
            extendDownToY: -0.02
        ))
    }

    @Test func polygonOutsetExpandsConvexPolygonOutwardAndCoverageRejectsSeparated() {
        let square = DesignXZPolygon.rectangle(centerX: 0, centerZ: 0, width: 1.0, depth: 1.0, yaw: 0)
        let expanded = DesignPolygonGeometry.outset(square.vertices, by: 0.05)
        // 1.0 × 1.0 square expanded by 0.05 on all four sides -> 1.1 × 1.1 = 1.21 m².
        #expect(abs(DesignPolygonGeometry.area(expanded) - 1.21) < 1e-4)

        let far = DesignXZPolygon.rectangle(centerX: 5.0, centerZ: 0, width: 1.0, depth: 1.0, yaw: 0)
        #expect(DesignPolygonGeometry.coverage(moving: far, over: square, supportOutset: 0.01) == 0)
    }

    @Test func meshSupportIsProbedUnderEachRestingPartAndNotBetweenThem() {
        let legs = [SIMD2<Float>(-0.5, -0.3), [0.5, -0.3], [-0.5, 0.3], [0.5, 0.3]].map {
            DesignXZPolygon.rectangle(centerX: $0.x, centerZ: $0.y, width: 0.05, depth: 0.05)
        }
        let samples = DesignManipulationRaycaster.meshSupportSamplePoints(for: DesignContactFootprint(outlines: legs))
        for leg in legs {
            #expect(samples.contains { simd_distance($0, leg.centroid) < 1e-5 })
        }
        #expect(samples.allSatisfy { sample in legs.contains { simd_distance($0.centroid, sample) < 0.04 } })
        #expect(samples.count <= 12)

        let tenLegs = (0..<10).map { DesignXZPolygon.rectangle(centerX: Float($0), centerZ: 0, width: 0.05, depth: 0.05) }
        let many = DesignManipulationRaycaster.meshSupportSamplePoints(for: DesignContactFootprint(outlines: tenLegs))
        #expect(many.count == 10)
    }

    @Test func meshSupportSamplePointsStayBoundedAcrossAllPolygonSizes() throws {
        let boxFootprint = try box().footprint(at: DesignItemPose(basePosition: .zero, yaw: 0))
        let boxSamples = DesignManipulationRaycaster.meshSupportSamplePoints(for: boxFootprint)
        #expect(boxSamples.count == 5) // centroid + 4 corners

        let cylFootprint = try cylinder().footprint(at: DesignItemPose(basePosition: .zero, yaw: 0))
        let cylSamples = DesignManipulationRaycaster.meshSupportSamplePoints(for: cylFootprint)
        #expect(cylSamples.count == 1 + DesignManipulationRaycaster.maxMeshSupportPerimeterSamples)

        // Even a future 64-vertex footprint stays capped at 1 + maxMeshSupportPerimeterSamples.
        let denseVerts = (0..<64).map { i -> SIMD2<Float> in
            let a = Float(i) / 64.0 * 2.0 * .pi
            return SIMD2<Float>(cosf(a), sinf(a))
        }
        let denseSamples = DesignManipulationRaycaster.meshSupportSamplePoints(for: DesignXZPolygon(vertices: denseVerts))
        #expect(denseSamples.count == 1 + DesignManipulationRaycaster.maxMeshSupportPerimeterSamples)
    }

    @Test func uprightVerticalHalfExtentFastPathMatchesTiltedCalculation() throws {
        let cyl = try cylinder(0.4, 0.8)
        let upright = DesignOrientation.upright(yaw: 1.1)
        #expect(abs(cyl.verticalHalfExtent(rotatedBy: upright) - 0.4) < 1e-6)

        // Tilted 90° around X: radius (0.2) becomes the vertical half-extent.
        let tipped = simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(1, 0, 0))
        #expect(abs(cyl.verticalHalfExtent(rotatedBy: tipped) - 0.2) < 1e-3)
    }
}
