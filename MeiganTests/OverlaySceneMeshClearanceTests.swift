//
//  OverlaySceneMeshClearanceTests.swift
//  MeiganTests
//
//  Checks for per-mode scene-mesh occlusion and the overlay display offset. Safe to delete.
//

import Foundation
import Testing
import simd
@testable import Meigan

struct OverlaySceneMeshClearanceTests {
    @Test func occlusionIsOnlyKeptInDesign() {
        #expect(ARSceneRenderPolicy.meshOcclusionEnabled(for: .design))
        #expect(!ARSceneRenderPolicy.meshOcclusionEnabled(for: .ruler))
        #expect(!ARSceneRenderPolicy.meshOcclusionEnabled(for: .flatten))
        #expect(!ARSceneRenderPolicy.meshOcclusionEnabled(for: .identify))
        #expect(!ARSceneRenderPolicy.meshOcclusionEnabled(forModeRaw: "unknown"))
    }

    @Test func noMeshClearanceSitsExactlyOnMeasuredPoints() {
        let measured = SIMD3<Float>(0.3, 0, -0.8)
        let cam = SIMD3<Float>(0, 1.4, 0)
        let displayed = OverlaySceneMeshClearance.displayPosition(
            of: measured,
            cameraWorld: cam,
            meshClearance: false
        )
        #expect(simd_distance(displayed, measured) < 1e-7)
    }

    @Test func clearanceScalesWithDistance() {
        let near = OverlaySceneMeshClearance.baseMeters + OverlaySceneMeshClearance.perMeter * 1
        let far = OverlaySceneMeshClearance.baseMeters + OverlaySceneMeshClearance.perMeter * 3
        #expect(far > near)
    }

    @Test func labelsStillMoveTowardTheCameraWithoutMeshClearance() {
        let measured = SIMD3<Float>(1, 0, -2)
        let cam = SIMD3<Float>(1, 0, 0)
        let labeled = OverlaySceneMeshClearance.displayPosition(
            of: measured,
            cameraWorld: cam,
            meshClearance: false,
            extraMeters: OverlaySceneMeshClearance.labelExtraMeters
        )
        let toward = simd_normalize(cam - measured)
        let shift = simd_dot(labeled - measured, toward)
        #expect(abs(shift - OverlaySceneMeshClearance.labelExtraMeters) < 1e-6)
    }

    @Test func sharedPointsStayAlignedWithOrWithoutClearance() {
        let cam = SIMD3<Float>(0, 1.5, 0)
        let corners = [
            SIMD3<Float>(-0.5, 0, -0.5),
            SIMD3<Float>(0.5, 0, -0.5),
            SIMD3<Float>(0.5, 0, 0.5),
            SIMD3<Float>(-0.5, 0, 0.5)
        ]
        for clearance in [false, true] {
            let fill = OverlaySceneMeshClearance.displayPoints(
                corners,
                cameraWorld: cam,
                meshClearance: clearance
            )
            for (measured, fillPoint) in zip(corners, fill) {
                let lineEnd = OverlaySceneMeshClearance.displayPosition(
                    of: measured,
                    cameraWorld: cam,
                    meshClearance: clearance
                )
                #expect(simd_distance(fillPoint, lineEnd) < 1e-6)
            }
        }
    }
}
