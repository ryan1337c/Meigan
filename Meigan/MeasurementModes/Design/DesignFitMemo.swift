//
//  DesignFitMemo.swift
//  Meigan
//
//  Per-drag-step memo of walls-and-items ("rough") and full scene fit checks. The solver's
//  sweep, binary search, slide attempts, and commit guard often ask about the same pose
//  more than once within one gesture update; the frame, walls, and items do not change in between.
//

import Foundation
import simd

final class DesignFitMemo {
    private struct Key: Hashable {
        let basePosition: SIMD3<Float>
        let orientation: SIMD4<Float>
        let shape: DesignShape
        let obstacleIDs: [UUID]

        init(_ volume: DesignPlacementVolume, _ obstacles: [DesignItem]) {
            basePosition = volume.basePosition
            orientation = volume.orientation.vector
            shape = volume.shape
            obstacleIDs = obstacles.map(\.id)
        }
    }

    private var rough: [Key: Bool] = [:]
    private var full: [Key: Bool] = [:]

    /// Drops every cached verdict (called when the drag's support changes mid-step).
    func invalidate() {
        rough.removeAll(keepingCapacity: true)
        full.removeAll(keepingCapacity: true)
    }

    /// Walls-and-items check. A full pass implies a rough pass.
    func isRoughlyValid(
        _ volume: DesignPlacementVolume,
        _ obstacles: [DesignItem],
        evaluate: () -> Bool
    ) -> Bool {
        let key = Key(volume, obstacles)
        if let known = rough[key] { return known }
        if full[key] == true { return true }
        let result = evaluate()
        rough[key] = result
        return result
    }

    /// Full scene check (walls, items, and the LiDAR mesh). A rough failure implies a full failure.
    func isFullyValid(
        _ volume: DesignPlacementVolume,
        _ obstacles: [DesignItem],
        evaluate: () -> Bool
    ) -> Bool {
        let key = Key(volume, obstacles)
        if let known = full[key] { return known }
        if rough[key] == false { return false }
        let result = evaluate()
        full[key] = result
        return result
    }
}
