//
//  SingleItemDragSupport.swift
//  MeiganTests
//
//  Lets tests drag one Design Item without wrapping it in a `DesignRigidBody` themselves.
//

import Foundation
import simd
@testable import Meigan

extension DesignDragEngine {
    mutating func begin(
        item: DesignItem,
        grabPoint: SIMD3<Float>? = nil,
        planeHit: SIMD3<Float>?,
        worldSupports: [DesignSupportSurface],
        walls: [DesignWallPlane] = [],
        otherItems: [DesignItem] = [],
        isFullyValid: ((DesignPlacementVolume, [DesignItem]) -> Bool)? = nil
    ) -> DesignItem {
        begin(
            body: DesignRigidBody(item), grabPoint: grabPoint, planeHit: planeHit, worldSupports: worldSupports,
            walls: walls, otherItems: otherItems, isFullyValid: isFullyValid
        ).lead
    }

    mutating func step(
        item: DesignItem,
        target: DesignDragTarget,
        now: TimeInterval,
        worldSupports: [DesignSupportSurface],
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isRoughlyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool
    ) -> DesignDragStepResult {
        step(
            body: DesignRigidBody(item), target: target, now: now, worldSupports: worldSupports,
            walls: walls, otherItems: otherItems, isRoughlyValid: isRoughlyValid, isFullyValid: isFullyValid
        )
    }
}

extension DesignDragEngine {
    /// The same target at every height.
    mutating func step(
        item: DesignItem,
        targetXZ: SIMD2<Float>,
        worldSupports: [DesignSupportSurface],
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isRoughlyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool
    ) -> DesignDragStepResult {
        step(
            body: DesignRigidBody(item), target: DesignDragTarget(fixedXZ: targetXZ), worldSupports: worldSupports,
            walls: walls, otherItems: otherItems, isRoughlyValid: isRoughlyValid, isFullyValid: isFullyValid
        )
    }
}

extension DesignItem {
    /// Same pose with the lowest point moved onto `surfaceY` at the given XZ.
    func resting(atX x: Float, z: Float, onSurfaceY surfaceY: Float, normal: SIMD3<Float>) -> DesignItem {
        DesignRigidBody(self).resting(at: SIMD2(x, z), onSurfaceY: surfaceY, normal: normal).lead
    }
}

extension DesignManipulationSolver {
    static func resolveDragStep(
        item: DesignItem,
        targetPosition: SIMD3<Float>,
        targetNormal: SIMD3<Float>,
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isValidVolume: @escaping (DesignPlacementVolume) -> Bool
    ) -> DesignDragStepResult {
        resolveDragStep(
            body: DesignRigidBody(item), targetPosition: targetPosition, targetNormal: targetNormal, walls: walls,
            otherItems: otherItems, isRoughlyValid: isValidVolume, isFullyValid: isValidVolume
        )
    }

    static func acceptedCommit(
        proposed: DesignDragStepResult,
        current: DesignItem,
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isFullyValid: @escaping (DesignPlacementVolume) -> Bool
    ) -> DesignDragStepResult {
        acceptedCommit(
            proposed: proposed, current: DesignRigidBody(current), walls: walls,
            otherItems: otherItems, isFullyValid: isFullyValid
        )
    }
}
