//
//  DesignManipulationSolver+Repair.swift
//  Meigan
//
//  Start-pose repair, overlapping escape, and the commit-time overlap guard
//  for dragging a Design Item or a whole Design Assembly.
//

import Foundation
import simd

extension DesignManipulationSolver {
    /// Pushes an overlapping body out of wall slabs, then walks a little further if needed.
    static func repairedPose(
        body: DesignDragBody,
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isFullyValid: @escaping (DesignPlacementVolume) -> Bool
    ) -> DesignDragBody {
        let push = DesignWallCollision.depenetrationOffset(of: body.volumes, walls: walls)
        var best = body.moved(by: push)
        if best.isClear(isFullyValid) { return best }

        var bestDepth = best.penetrationDepth(walls: walls, placedItems: otherItems)
        let travel = simd_length(push)
        guard travel > 1e-5 else { return best }
        let direction = push / travel
        for step in 1...8 {
            let candidate = body.moved(by: push + direction * (Float(step) * 0.01))
            if candidate.isClear(isFullyValid) { return candidate }
            let depth = candidate.penetrationDepth(walls: walls, placedItems: otherItems)
            if depth < bestDepth {
                bestDepth = depth
                best = candidate
            }
        }
        return best
    }

    /// Commit-time guard: never replace a clear pose with an overlapping one;
    /// if both are overlapping, keep the shallower of the two. One bad part rejects the whole move.
    static func acceptedCommit(
        proposed: DesignDragStepResult,
        current: DesignDragBody,
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isFullyValid: @escaping (DesignPlacementVolume) -> Bool
    ) -> DesignDragStepResult {
        let moved = current.moved(to: proposed.basePosition, planeNormal: proposed.planeNormal)
        let crossesWall = zip(current.volumes, moved.volumes).contains { before, after in
            DesignWallCollision.crossesStartSide(from: before, to: after, walls: walls)
        }
        if !crossesWall, moved.isClear(isFullyValid) { return proposed }

        let staying = DesignDragStepResult(
            basePosition: current.basePosition,
            planeNormal: current.planeNormal,
            wasBlocked: true
        )
        if current.isClear(isFullyValid) { return staying }

        let proposedDepth = moved.penetrationDepth(walls: walls, placedItems: otherItems)
        let currentDepth = current.penetrationDepth(walls: walls, placedItems: otherItems)
        guard proposedDepth + 1e-5 < currentDepth else { return staying }
        return DesignDragStepResult(
            basePosition: proposed.basePosition,
            planeNormal: proposed.planeNormal,
            wasBlocked: true
        )
    }

    /// First clear pose on the way to `target`, or the shallowest one passed if none is clear.
    static func escapeOverlapping(
        body: DesignDragBody,
        toward target: SIMD3<Float>,
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isClear: (DesignDragBody) -> Bool
    ) -> DesignDragBody {
        let start = body.basePosition
        let travel = SIMD3<Float>(target.x - start.x, 0, target.z - start.z)
        let totalDist = simd_length(travel)
        var best = body
        var bestDepth = body.penetrationDepth(walls: walls, placedItems: otherItems)
        guard totalDist > 1e-5 else { return best }

        // Parts must be clear together here, so the thinnest one sets the pace for all.
        let maxSubstep = body.parts.map { maxDragSubstep(for: $0.shape, isUpright: $0.isUpright) }.min() ?? 0
        let steps = max(1, Int(ceil(totalDist / max(maxSubstep, 1e-4))))
        for step in 1...steps {
            let reached = Float(step) / Float(steps)
            let candidate = body.moved(by: travel * reached)
            if isClear(candidate) {
                return firstClear(
                    body, along: travel, blocked: Float(step - 1) / Float(steps), clear: reached, isClear: isClear
                )
            }
            let depth = candidate.penetrationDepth(walls: walls, placedItems: otherItems)
            if depth < bestDepth {
                bestDepth = depth
                best = candidate
            }
        }
        return best
    }

    /// Narrows down where along `travel` the body becomes clear, between two fractions of it.
    private static func firstClear(
        _ body: DesignDragBody,
        along travel: SIMD3<Float>,
        blocked: Float,
        clear: Float,
        isClear: (DesignDragBody) -> Bool
    ) -> DesignDragBody {
        var blocked = blocked
        var clear = clear
        for _ in 0..<binarySearchSteps {
            let middle = (blocked + clear) * 0.5
            if isClear(body.moved(by: travel * middle)) { clear = middle } else { blocked = middle }
        }
        return body.moved(by: travel * clear)
    }
}
