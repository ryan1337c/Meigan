//
//  SingleItemDragSupport.swift
//  MeiganTests
//
//  Lets tests drag one Design Item without wrapping it in a `DesignDragBody` themselves.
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
            body: DesignDragBody(item), grabPoint: grabPoint, planeHit: planeHit, worldSupports: worldSupports,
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
            body: DesignDragBody(item), target: target, now: now, worldSupports: worldSupports,
            walls: walls, otherItems: otherItems, isRoughlyValid: isRoughlyValid, isFullyValid: isFullyValid
        )
    }
}

extension DesignManipulationSolver {
    static func acceptedCommit(
        proposed: DesignDragStepResult,
        current: DesignItem,
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isFullyValid: @escaping (DesignPlacementVolume) -> Bool
    ) -> DesignDragStepResult {
        acceptedCommit(
            proposed: proposed, current: DesignDragBody(current), walls: walls,
            otherItems: otherItems, isFullyValid: isFullyValid
        )
    }
}
