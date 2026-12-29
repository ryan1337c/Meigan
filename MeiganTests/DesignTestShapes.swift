//
//  DesignTestShapes.swift
//  MeiganTests
//
//  Sizes, boxes and fit checks shared by the Design suites. Suites with their own fixtures of the
//  same name keep using those.
//

import Foundation
import Testing
import simd
@testable import Meigan

nonisolated func dims(_ width: Double, _ depth: Double, _ height: Double) throws -> DesignDimensions {
    try #require(DesignDimensions(widthMeters: width, depthMeters: depth, heightMeters: height))
}

nonisolated func box(_ width: Double, _ depth: Double, _ height: Double) throws -> DesignShape {
    .box(try dims(width, depth, height))
}

/// A box standing with the middle of its base at `base`.
nonisolated func box(
    _ width: Double, _ depth: Double, _ height: Double, at base: SIMD3<Float>, yaw: Float = 0
) throws -> DesignItem {
    DesignItem(shape: try box(width, depth, height), basePosition: base, yaw: yaw, planeNormal: [0, 1, 0])
}

/// Fit check against placed items and walls, with no scanned mesh.
nonisolated func fit(walls: [DesignWallPlane] = [], items: [DesignItem] = []) -> DesignAssemblyFit {
    DesignAssemblyFit(
        isClear: {
            DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                volume: DesignPlacementVolume(item: $0), walls: walls, placedItems: items
            ).isValid
        },
        overlapDepths: {
            DesignWallCollision.overlapDepths(
                volume: DesignPlacementVolume(item: $0), walls: walls, placedItems: items
            )
        }
    )
}
