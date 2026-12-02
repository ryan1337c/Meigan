//
//  DesignManipulationSolver+Repair.swift
//  Meigan
//
//  Start-pose repair, overlapping escape, and the commit-time overlap guard
//  for Design Item drag.
//

import Foundation
import simd

extension DesignManipulationSolver {
    /// Pushes an overlapping item out of wall slabs, then walks a little further if needed.
    static func repairedPose(
        item: DesignItem,
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isFullyValid: @escaping (DesignPlacementVolume) -> Bool
    ) -> DesignItem {
        let pushed = DesignWallCollision.depenetrate(DesignPlacementVolume(item: item), walls: walls)
        var best = relocated(item, to: pushed.basePosition)
        if isFullyValid(DesignPlacementVolume(item: best)) { return best }

        var bestDepth = DesignWallCollision.penetrationDepth(
            volume: DesignPlacementVolume(item: best),
            walls: walls,
            placedItems: otherItems
        )
        let delta = pushed.basePosition - item.basePosition
        let travel = simd_length(delta)
        guard travel > 1e-5 else { return best }
        let direction = delta / travel
        for step in 1...8 {
            let candidate = relocated(item, to: pushed.basePosition + direction * (Float(step) * 0.01))
            let volume = DesignPlacementVolume(item: candidate)
            if isFullyValid(volume) { return candidate }
            let depth = DesignWallCollision.penetrationDepth(volume: volume, walls: walls, placedItems: otherItems)
            if depth < bestDepth {
                bestDepth = depth
                best = candidate
            }
        }
        return best
    }

    /// Commit-time guard: never replace a clear pose with an overlapping one;
    /// if both are overlapping, keep the shallower of the two.
    static func acceptedCommit(
        proposed: DesignDragStepResult,
        current: DesignItem,
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isFullyValid: @escaping (DesignPlacementVolume) -> Bool
    ) -> DesignDragStepResult {
        let proposedVolume = DesignPlacementVolume(
            basePosition: proposed.basePosition,
            yaw: current.yaw,
            dimensions: current.dimensions
        )
        let currentVolume = DesignPlacementVolume(item: current)
        let proposedClear = isFullyValid(proposedVolume)
            && !DesignWallCollision.crossesStartSide(from: currentVolume, to: proposedVolume, walls: walls)
        if proposedClear { return proposed }

        if isFullyValid(currentVolume) {
            return DesignDragStepResult(
                basePosition: current.basePosition,
                planeNormal: current.planeNormal,
                wasBlocked: true
            )
        }

        let proposedDepth = DesignWallCollision.penetrationDepth(
            volume: proposedVolume,
            walls: walls,
            placedItems: otherItems
        )
        let currentDepth = DesignWallCollision.penetrationDepth(
            volume: currentVolume,
            walls: walls,
            placedItems: otherItems
        )
        if proposedDepth + 1e-5 < currentDepth {
            return DesignDragStepResult(
                basePosition: proposed.basePosition,
                planeNormal: proposed.planeNormal,
                wasBlocked: true
            )
        }
        return DesignDragStepResult(
            basePosition: current.basePosition,
            planeNormal: current.planeNormal,
            wasBlocked: true
        )
    }

    static func escapeOverlapping(
        item: DesignItem,
        toward target: SIMD3<Float>,
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isFullyValid: @escaping (DesignPlacementVolume) -> Bool
    ) -> DesignItem {
        let start = item.basePosition
        let targetOnPlane = SIMD3<Float>(target.x, start.y, target.z)
        let totalDist = simd_distance(start, targetOnPlane)
        var best = item
        var bestDepth = DesignWallCollision.penetrationDepth(
            volume: DesignPlacementVolume(item: item),
            walls: walls,
            placedItems: otherItems
        )
        guard totalDist > 1e-5 else { return best }

        let maxSubstep = maxDragSubstep(for: item.dimensions)
        let steps = max(1, Int(ceil(totalDist / max(maxSubstep, 1e-4))))
        var previous = start
        for step in 1...steps {
            let t = Float(step) / Float(steps)
            let pos = start + (targetOnPlane - start) * t
            let candidate = relocated(item, to: pos)
            let volume = DesignPlacementVolume(item: candidate)
            if isFullyValid(volume) {
                if let first = firstValid(
                    from: previous,
                    to: pos,
                    yaw: item.yaw,
                    dimensions: item.dimensions,
                    isValidVolume: isFullyValid
                ) {
                    return relocated(item, to: first)
                }
                return candidate
            }
            let depth = DesignWallCollision.penetrationDepth(volume: volume, walls: walls, placedItems: otherItems)
            if depth < bestDepth {
                bestDepth = depth
                best = candidate
            }
            previous = pos
        }
        return best
    }

    static func firstValid(
        from start: SIMD3<Float>,
        to target: SIMD3<Float>,
        yaw: Float,
        dimensions: DesignDimensions,
        isValidVolume: @escaping (DesignPlacementVolume) -> Bool
    ) -> SIMD3<Float>? {
        let startVol = DesignPlacementVolume(basePosition: start, yaw: yaw, dimensions: dimensions)
        if isValidVolume(startVol) { return start }
        let targetVol = DesignPlacementVolume(basePosition: target, yaw: yaw, dimensions: dimensions)
        guard isValidVolume(targetVol) else { return nil }
        var lo: Float = 0
        var hi: Float = 1
        var best = target
        for _ in 0..<binarySearchSteps {
            let mid = (lo + hi) * 0.5
            let pos = start + (target - start) * mid
            let vol = DesignPlacementVolume(basePosition: pos, yaw: yaw, dimensions: dimensions)
            if isValidVolume(vol) {
                best = pos
                hi = mid
            } else {
                lo = mid
            }
        }
        return best
    }

    static func wrapped(
        _ test: @escaping (DesignPlacementVolume) -> Bool,
        origin: DesignPlacementVolume,
        walls: [DesignWallPlane]
    ) -> (DesignPlacementVolume) -> Bool {
        { volume in
            if DesignWallCollision.crossesStartSide(from: origin, to: volume, walls: walls) {
                return false
            }
            return test(volume)
        }
    }

    static func relocated(_ item: DesignItem, to basePosition: SIMD3<Float>) -> DesignItem {
        DesignItem(
            id: item.id,
            kind: item.kind,
            dimensions: item.dimensions,
            basePosition: basePosition,
            yaw: item.yaw,
            planeNormal: item.planeNormal
        )
    }
}
