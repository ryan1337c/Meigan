//
//  DesignPreviewPolicyTests.swift
//  MeiganTests
//

import Foundation
import Testing
import simd
@testable import Meigan

struct DesignPreviewPolicyTests {
    private func suppression(
        x: Float = 0,
        z: Float = 0,
        width: Double = 1.0,
        depth: Double = 0.5,
        yaw: Float = 0
    ) throws -> DesignPreviewSuppression {
        let dims = try #require(DesignDimensions(widthMeters: width, depthMeters: depth, heightMeters: 0.75))
        return DesignPreviewSuppression(
            basePosition: SIMD3<Float>(x, 0.2, z),
            yaw: yaw,
            dimensions: dims
        )
    }

    @Test func staysHiddenOnThePlacedBaseAndJustOutsideATinyBoxUntilMinDistance() throws {
        let held = try suppression(width: 0.1, depth: 0.1)
        #expect(!DesignPreviewPolicy.shouldReshowPreview(reticleWorld: held.basePosition, suppression: held))
        let almost = SIMD3<Float>(0.05, 0.2, 0)
        #expect(!DesignPreviewPolicy.shouldReshowPreview(reticleWorld: almost, suppression: held))
        let far = SIMD3<Float>(0.12, 0.2, 0)
        #expect(DesignPreviewPolicy.shouldReshowPreview(reticleWorld: far, suppression: held))
    }

    @Test func staysHiddenWhileTheReticleIsStillOnALargeFootprint() throws {
        let held = try suppression(width: 1.0, depth: 1.0)
        // 40 cm from centre is still on a 1 m box, even though it exceeds the 8 cm minimum.
        let onBox = SIMD3<Float>(0.40, 0.2, 0)
        #expect(!DesignPreviewPolicy.shouldReshowPreview(reticleWorld: onBox, suppression: held))
        let offBox = SIMD3<Float>(0.60, 0.2, 0)
        #expect(DesignPreviewPolicy.shouldReshowPreview(reticleWorld: offBox, suppression: held))
    }

    @Test func respectsYawWhenTestingWhetherTheReticleHasLeftTheFootprint() throws {
        let held = try suppression(width: 1.0, depth: 0.2, yaw: .pi / 2)
        // After a 90° yaw the 1 m side lies along Z, so z = 0.40 is still on the box.
        #expect(!DesignPreviewPolicy.shouldReshowPreview(reticleWorld: SIMD3<Float>(0, 0.2, 0.40), suppression: held))
        #expect(DesignPreviewPolicy.shouldReshowPreview(reticleWorld: SIMD3<Float>(0, 0.2, 0.70), suppression: held))
    }
}
