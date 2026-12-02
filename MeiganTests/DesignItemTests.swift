import Foundation
import Testing
import simd
@testable import Meigan

struct DesignItemTests {
    // MARK: - Horizontal upward surface eligibility

    @Test func acceptsUpwardHorizontalNormalsWithinTolerance() {
        #expect(DesignItem.isHorizontalUpwardSurface(normal: SIMD3<Float>(0, 1, 0)))
        // ~20 degrees tilted from vertical: cos(20°) ≈ 0.9397 >= 0.85
        let tilted = simd_normalize(SIMD3<Float>(0.34, 0.94, 0))
        #expect(DesignItem.isHorizontalUpwardSurface(normal: tilted))
        // Unnormalized upward vector should still be accepted
        #expect(DesignItem.isHorizontalUpwardSurface(normal: SIMD3<Float>(0, 3, 0)))
    }

    @Test func rejectsWallsCeilingsSteepSlopesAndDegenerateNormals() {
        // Wall
        #expect(!DesignItem.isHorizontalUpwardSurface(normal: SIMD3<Float>(1, 0, 0)))
        #expect(!DesignItem.isHorizontalUpwardSurface(normal: SIMD3<Float>(0, 0, -1)))
        // Ceiling
        #expect(!DesignItem.isHorizontalUpwardSurface(normal: SIMD3<Float>(0, -1, 0)))
        // 45-degree slope: cos(45°) ≈ 0.707 < 0.85
        let slope45 = simd_normalize(SIMD3<Float>(1, 1, 0))
        #expect(!DesignItem.isHorizontalUpwardSurface(normal: slope45))
        // Zero / NaN
        #expect(!DesignItem.isHorizontalUpwardSurface(normal: .zero))
        #expect(!DesignItem.isHorizontalUpwardSurface(normal: SIMD3<Float>(.nan, 1, 0)))
    }

    // MARK: - Camera-facing preview yaw

    @Test func previewYawAlignsFrontFaceTowardCamera() {
        let target = SIMD3<Float>(0, 0, 0)

        // Camera along +Z -> front (+Z) faces +Z -> yaw = 0
        let yawFromPosZ = DesignItem.previewYawFacingCamera(
            cameraPosition: SIMD3<Float>(0, 1.2, 2.0),
            targetPosition: target
        )
        #expect(abs(yawFromPosZ) < 1e-4)

        // Camera along +X -> front (+Z) rotates +π/2 around +Y to face +X
        let yawFromPosX = DesignItem.previewYawFacingCamera(
            cameraPosition: SIMD3<Float>(2.0, 1.0, 0),
            targetPosition: target
        )
        #expect(abs(yawFromPosX - Float.pi / 2) < 1e-4)

        // Camera along -Z -> front (+Z) rotates ±π around +Y to face -Z
        let yawFromNegZ = DesignItem.previewYawFacingCamera(
            cameraPosition: SIMD3<Float>(0, 1.0, -2.0),
            targetPosition: target
        )
        #expect(abs(abs(yawFromNegZ) - Float.pi) < 1e-4)
    }

    @Test func previewYawAlignedToScreenMatchesDeviceOrientationAndHoldsFallbackWhenVertical() {
        // Screen right along +X (facing -Z) -> yaw = 0 (local +X = +X, front +Z = +Z)
        let facingNegZ = DesignItem.previewYawAlignedToScreen(
            screenRightWorld: SIMD3<Float>(1, 0, 0),
            fallbackYaw: 1.2
        )
        #expect(abs(facingNegZ) < 1e-4)

        // Screen right along -Z (facing -X) -> yaw = +π/2 (local +X = -Z, front +Z = +X)
        let facingNegX = DesignItem.previewYawAlignedToScreen(
            screenRightWorld: SIMD3<Float>(0, 0, -1),
            fallbackYaw: 1.2
        )
        #expect(abs(facingNegX - Float.pi / 2) < 1e-4)

        // Screen right along -X (facing +Z) -> yaw = ±π
        let facingPosZ = DesignItem.previewYawAlignedToScreen(
            screenRightWorld: SIMD3<Float>(-1, 0, 0),
            fallbackYaw: 1.2
        )
        #expect(abs(abs(facingPosZ) - Float.pi) < 1e-4)

        // Degenerate vertical screen right -> holds fallbackYaw
        let vertical = DesignItem.previewYawAlignedToScreen(
            screenRightWorld: SIMD3<Float>(0.01, 0.999, 0.01),
            fallbackYaw: 1.2
        )
        #expect(abs(vertical - 1.2) < 1e-4)
    }

    @Test func previewYawReturnsZeroWhenCameraDirectlyAboveTarget() {
        let yaw = DesignItem.previewYawFacingCamera(
            cameraPosition: SIMD3<Float>(1, 2, 3),
            targetPosition: SIMD3<Float>(1, 0, 3)
        )
        #expect(yaw == 0)
    }

    // MARK: - Pose & edge label segments

    @Test func centerPositionOffsetsBaseByHalfHeightAlongWorldUp() throws {
        let dims = try #require(DesignDimensions(widthMeters: 1.0, depthMeters: 0.6, heightMeters: 0.8))
        let item = DesignItem(
            kind: .box,
            dimensions: dims,
            basePosition: SIMD3<Float>(2, 0.5, -1),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        #expect(simd_distance(item.centerPosition, SIMD3<Float>(2, 0.9, -1)) < 1e-5)
    }

    @Test func edgeLabelSegmentsMatchItemDimensionsAndOrientation() throws {
        let dims = try #require(DesignDimensions(widthMeters: 1.2, depthMeters: 0.5, heightMeters: 0.8))
        let item = DesignItem(
            kind: .box,
            dimensions: dims,
            basePosition: SIMD3<Float>(1, 0, 2),
            yaw: Float.pi / 2,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )

        let segments = item.edgeLabelSegments
        #expect(abs(simd_distance(segments.width.start, segments.width.end) - 1.2) < 1e-5)
        #expect(abs(simd_distance(segments.depth.start, segments.depth.end) - 0.5) < 1e-5)
        #expect(abs(simd_distance(segments.height.start, segments.height.end) - 0.8) < 1e-5)

        // Height edge runs vertically from base Y to base Y + height
        #expect(abs(segments.height.start.y - 0) < 1e-5)
        #expect(abs(segments.height.end.y - 0.8) < 1e-5)
    }

    @Test func edgeLabelSegmentsFollowBasePositionAndYaw() throws {
        let dims = try #require(DesignDimensions(widthMeters: 1.2, depthMeters: 0.5, heightMeters: 0.8))
        let atOrigin = DesignItem(
            kind: .box,
            dimensions: dims,
            basePosition: .zero,
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        let moved = DesignItem(
            kind: .box,
            dimensions: dims,
            basePosition: SIMD3<Float>(3, 0.4, -2),
            yaw: Float.pi / 2,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )

        let local = atOrigin.localEdgeLabelSegments
        #expect(simd_distance(local.width.start, SIMD3<Float>(-0.6, 0, 0.25)) < 1e-5)
        #expect(local.all.map { ($0.start + $0.end) * 0.5 }.count == 3)

        // Translating and yawing the item must move every world-space label edge by the same pose.
        let originWorld = atOrigin.edgeLabelSegments
        let movedWorld = moved.edgeLabelSegments
        let rot = moved.worldOrientation
        for (from, to) in zip(originWorld.all, movedWorld.all) {
            let expectedStart = moved.basePosition + simd_act(rot, from.start)
            let expectedEnd = moved.basePosition + simd_act(rot, from.end)
            #expect(simd_distance(to.start, expectedStart) < 1e-5)
            #expect(simd_distance(to.end, expectedEnd) < 1e-5)
        }
    }

    @Test func edgeStyleThicknessClampsAndHonorsSelectionMultiplier() throws {
        #expect(abs(DesignEdgeStyle.maxThicknessMeters - 0.002) < 1e-6)
        #expect(abs(DesignEdgeStyle.minThicknessMeters - 0.0006) < 1e-6)
        #expect(abs(DesignEdgeStyle.dashLengthMeters - 0.011) < 1e-6)
        #expect(abs(DesignEdgeStyle.gapLengthMeters - 0.007) < 1e-6)

        let large = try #require(DesignDimensions(widthMeters: 1.0, depthMeters: 1.0, heightMeters: 1.0))
        #expect(abs(DesignEdgeStyle.thickness(for: large) - DesignEdgeStyle.maxThicknessMeters) < 1e-6)
        #expect(abs(DesignEdgeStyle.thickness(for: large, multiplier: DesignEdgeStyle.selectedMultiplier)
                    - DesignEdgeStyle.maxThicknessMeters * 1.6) < 1e-6)

        let tiny = try #require(DesignDimensions(widthMeters: 0.01, depthMeters: 0.01, heightMeters: 0.01))
        #expect(abs(DesignEdgeStyle.thickness(for: tiny) - DesignEdgeStyle.minThicknessMeters) < 1e-6)
    }
}
