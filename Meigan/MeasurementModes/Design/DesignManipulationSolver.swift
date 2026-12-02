//
//  DesignManipulationSolver.swift
//  Meigan
//
//  Pure nonisolated geometry & collision-resolution solver for dragging and twisting
//  a selected Design Item across horizontal surfaces and stacked item tops.
//

import Foundation
import simd

/// Result of resolving one drag step for a selected Design Item.
nonisolated struct DesignDragStepResult: Equatable, Sendable {
    let basePosition: SIMD3<Float>
    let planeNormal: SIMD3<Float>
    let wasBlocked: Bool
}

/// Result of resolving one vertical-axis twist step for a selected Design Item.
nonisolated struct DesignTwistStepResult: Equatable, Sendable {
    let yaw: Float
    let wasBlocked: Bool
}

/// Hit against the top face of another placed Design Item during a drag raycast.
nonisolated struct DesignItemTopFaceHit: Equatable, Sendable {
    let itemID: UUID
    let point: SIMD3<Float>
    let distance: Float
}

nonisolated enum DesignManipulationSolver {
    static let binarySearchSteps = 10
    /// Substep length as a fraction of the item's smaller footprint side.
    static let substepExtentFraction: Float = 0.45
    /// Absolute floor for a substep; always capped at half the smaller side so a thin box cannot skip a wall.
    static let minSubstepMeters: Float = 0.001

    static func maxDragSubstep(for dimensions: DesignDimensions) -> Float {
        let minExtent = min(Float(dimensions.widthMeters), Float(dimensions.depthMeters))
        return min(minExtent * 0.5, max(minSubstepMeters, minExtent * substepExtentFraction))
    }

    /// Resolves one same-level drag step toward `targetPosition` (Y is locked to the
    /// item's current support). First-hit sweep with start-side wall crossing; never
    /// commits a pose on the far side of a wall the box started in front of.
    ///
    /// `isRoughlyValid` is a cheap walls-and-items test used along the sweep.
    /// `isFullyValid` adds the scene-mesh test and is applied on each substep,
    /// with a short backup if that sample fails, so an overlap is never committed
    /// from a clear start. An already-overlapping start is depenetrated first.
    static func resolveDragStep(
        item: DesignItem,
        targetPosition: SIMD3<Float>,
        targetNormal: SIMD3<Float>,
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isValidVolume: @escaping (DesignPlacementVolume) -> Bool
    ) -> DesignDragStepResult {
        resolveDragStep(
            item: item,
            targetPosition: targetPosition,
            targetNormal: targetNormal,
            walls: walls,
            otherItems: otherItems,
            isRoughlyValid: isValidVolume,
            isFullyValid: isValidVolume
        )
    }

    static func resolveDragStep(
        item: DesignItem,
        targetPosition: SIMD3<Float>,
        targetNormal: SIMD3<Float>,
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isRoughlyValid: @escaping (DesignPlacementVolume) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume) -> Bool
    ) -> DesignDragStepResult {
        let supportNormal = targetNormal
        var startItem = item
        if !isFullyValid(DesignPlacementVolume(item: startItem)) {
            startItem = repairedPose(
                item: startItem,
                walls: walls,
                otherItems: otherItems,
                isFullyValid: isFullyValid
            )
        }

        let start = startItem.basePosition
        let flatTarget = SIMD3<Float>(targetPosition.x, start.y, targetPosition.z)
        let originVolume = DesignPlacementVolume(item: startItem)
        let cheap = wrapped(isRoughlyValid, origin: originVolume, walls: walls)
        let full = wrapped(isFullyValid, origin: originVolume, walls: walls)

        if !full(originVolume) {
            let escaped = escapeOverlapping(
                item: startItem,
                toward: flatTarget,
                walls: walls,
                otherItems: otherItems,
                isFullyValid: full
            )
            if !full(DesignPlacementVolume(item: escaped)) {
                return DesignDragStepResult(
                    basePosition: escaped.basePosition,
                    planeNormal: supportNormal,
                    wasBlocked: true
                )
            }
            startItem = escaped
        }

        let sweepOrigin = DesignPlacementVolume(item: startItem)
        let sweepCheap = wrapped(isRoughlyValid, origin: sweepOrigin, walls: walls)
        let sweepFull = wrapped(isFullyValid, origin: sweepOrigin, walls: walls)
        let sweep = sweepFurthestValid(
            from: startItem.basePosition,
            to: SIMD3<Float>(flatTarget.x, startItem.basePosition.y, flatTarget.z),
            yaw: startItem.yaw,
            dimensions: startItem.dimensions,
            isRoughlyValid: sweepCheap,
            isFullyValid: sweepFull
        )
        if !sweep.wasBlocked {
            return DesignDragStepResult(
                basePosition: sweep.position,
                planeNormal: supportNormal,
                wasBlocked: false
            )
        }

        let contactPos = sweep.position
        let remaining = flatTarget - contactPos
        let remainingDistSq = remaining.x * remaining.x + remaining.z * remaining.z
        guard remainingDistSq > 1e-8 else {
            return DesignDragStepResult(
                basePosition: contactPos,
                planeNormal: supportNormal,
                wasBlocked: true
            )
        }

        let tangents = candidateSlideTangents(walls: walls, otherItems: otherItems)
        var bestPos = contactPos
        var bestDistSq = simd_distance_squared(contactPos, flatTarget)

        for tangent in tangents {
            let proj = remaining.x * tangent.x + remaining.z * tangent.z
            guard abs(proj) > 1e-4 else { continue }
            let slideTarget = SIMD3<Float>(
                contactPos.x + tangent.x * proj,
                startItem.basePosition.y,
                contactPos.z + tangent.z * proj
            )
            let slid = sweepFurthestValid(
                from: contactPos,
                to: slideTarget,
                yaw: startItem.yaw,
                dimensions: startItem.dimensions,
                isRoughlyValid: sweepCheap,
                isFullyValid: sweepFull
            ).position
            let dSq = simd_distance_squared(slid, flatTarget)
            if dSq < bestDistSq {
                bestDistSq = dSq
                bestPos = slid
            }
        }

        return DesignDragStepResult(
            basePosition: bestPos,
            planeNormal: supportNormal,
            wasBlocked: true
        )
    }

    /// Largest yaw change in one twist substep: a footprint corner travels at most
    /// `maxDragSubstep`, so a thin wall cannot be skipped when the gesture (or gain)
    /// produces a large delta. The target yaw itself is not capped.
    static func maxTwistSubstepRadians(for dimensions: DesignDimensions) -> Float {
        let halfW = Float(dimensions.widthMeters) * 0.5
        let halfD = Float(dimensions.depthMeters) * 0.5
        let radius = hypot(halfW, halfD)
        return maxDragSubstep(for: dimensions) / max(radius, 1e-4)
    }

    /// Resolves one vertical-axis twist step. Sweeps from the current yaw to
    /// `candidateYaw` (the already-gained target) in substeps; a clear path commits
    /// the full angle, and a blocked mid-angle stops at the last valid yaw.
    static func resolveTwistStep(
        item: DesignItem,
        candidateYaw: Float,
        isValidVolume: @escaping (DesignPlacementVolume) -> Bool
    ) -> DesignTwistStepResult {
        let startYaw = item.yaw
        let delta = candidateYaw - startYaw
        if abs(delta) <= 1e-6 {
            let volume = DesignPlacementVolume(
                basePosition: item.basePosition,
                yaw: startYaw,
                dimensions: item.dimensions
            )
            return DesignTwistStepResult(yaw: startYaw, wasBlocked: !isValidVolume(volume))
        }

        let maxStep = max(1e-4, maxTwistSubstepRadians(for: item.dimensions))
        let steps = max(1, Int(ceil(abs(delta) / maxStep)))
        var lastValid = startYaw
        for step in 1...steps {
            let yaw = startYaw + delta * (Float(step) / Float(steps))
            let volume = DesignPlacementVolume(
                basePosition: item.basePosition,
                yaw: yaw,
                dimensions: item.dimensions
            )
            if isValidVolume(volume) {
                lastValid = yaw
                continue
            }
            let contact = binarySearchFurthestValidYaw(
                from: lastValid,
                to: yaw,
                item: item,
                isValidVolume: isValidVolume
            )
            return DesignTwistStepResult(yaw: contact, wasBlocked: true)
        }
        return DesignTwistStepResult(yaw: lastValid, wasBlocked: false)
    }

    private static func binarySearchFurthestValidYaw(
        from startYaw: Float,
        to targetYaw: Float,
        item: DesignItem,
        isValidVolume: (DesignPlacementVolume) -> Bool
    ) -> Float {
        var lo: Float = 0
        var hi: Float = 1
        var best = startYaw
        let span = targetYaw - startYaw
        for _ in 0..<binarySearchSteps {
            let mid = (lo + hi) * 0.5
            let yaw = startYaw + span * mid
            let volume = DesignPlacementVolume(
                basePosition: item.basePosition,
                yaw: yaw,
                dimensions: item.dimensions
            )
            if isValidVolume(volume) {
                lo = mid
                best = yaw
            } else {
                hi = mid
            }
        }
        return best
    }

    /// Intersects a world-space ray with the horizontal plane `y = planeY` in front of `rayOrigin`.
    static func rayPlaneIntersection(
        rayOrigin: SIMD3<Float>,
        rayDirection: SIMD3<Float>,
        planeY: Float
    ) -> SIMD3<Float>? {
        guard abs(rayDirection.y) > 1e-5 else { return nil }
        let t = (planeY - rayOrigin.y) / rayDirection.y
        guard t > 0.01, t < 30.0, t.isFinite else { return nil }
        return rayOrigin + rayDirection * t
    }

    /// Raycasts against the top horizontal rectangles of all placed Design Items except `excludingID`.
    static func raycastItemTopFaces(
        rayOrigin: SIMD3<Float>,
        rayDirection: SIMD3<Float>,
        items: [DesignItem],
        excludingID: UUID
    ) -> DesignItemTopFaceHit? {
        guard rayDirection.y < -1e-4 else { return nil }
        var closest: DesignItemTopFaceHit?

        for item in items where item.id != excludingID {
            let topY = item.basePosition.y + Float(item.dimensions.heightMeters)
            let t = (topY - rayOrigin.y) / rayDirection.y
            guard t > 0.01, t < 30.0, t.isFinite else { continue }
            if let existing = closest, t >= existing.distance { continue }

            let hitPoint = rayOrigin + rayDirection * t
            let volume = DesignPlacementVolume(item: item)
            let rel = hitPoint - item.basePosition
            let localX = simd_dot(rel, volume.axisX)
            let localZ = simd_dot(rel, volume.axisZ)
            if abs(localX) <= volume.halfWidth && abs(localZ) <= volume.halfDepth {
                closest = DesignItemTopFaceHit(itemID: item.id, point: hitPoint, distance: t)
            }
        }

        return closest
    }

    // MARK: - Private helpers

    /// Sweeps from `start` to `target` in substeps small enough that a box cannot skip a
    /// thin wall, applying the full test on each sample and binary-searching only the
    /// first blocked substep interval.
    private static func sweepFurthestValid(
        from start: SIMD3<Float>,
        to target: SIMD3<Float>,
        yaw: Float,
        dimensions: DesignDimensions,
        isRoughlyValid: @escaping (DesignPlacementVolume) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume) -> Bool
    ) -> (position: SIMD3<Float>, wasBlocked: Bool) {
        let totalDist = simd_distance(start, target)
        guard totalDist > 1e-6 else {
            let startVol = DesignPlacementVolume(basePosition: start, yaw: yaw, dimensions: dimensions)
            return (start, !isFullyValid(startVol))
        }

        let maxSubstep = maxDragSubstep(for: dimensions)
        let steps = max(1, Int(ceil(totalDist / max(maxSubstep, 1e-4))))

        var lastValid = start
        var blocked = false
        for step in 1...steps {
            let t = Float(step) / Float(steps)
            let candidatePos = start + (target - start) * t
            let vol = DesignPlacementVolume(basePosition: candidatePos, yaw: yaw, dimensions: dimensions)
            if isRoughlyValid(vol), isFullyValid(vol) {
                lastValid = candidatePos
                continue
            }

            let cheapContact = isRoughlyValid(vol)
                ? candidatePos
                : binarySearchFurthestValid(
                    from: lastValid,
                    to: candidatePos,
                    yaw: yaw,
                    dimensions: dimensions,
                    isValidVolume: isRoughlyValid
                )
            let cheapVol = DesignPlacementVolume(basePosition: cheapContact, yaw: yaw, dimensions: dimensions)
            if isFullyValid(cheapVol) {
                lastValid = cheapContact
            } else {
                lastValid = binarySearchFurthestValid(
                    from: lastValid,
                    to: cheapContact,
                    yaw: yaw,
                    dimensions: dimensions,
                    isValidVolume: isFullyValid
                )
            }
            blocked = true
            break
        }

        let endVol = DesignPlacementVolume(basePosition: lastValid, yaw: yaw, dimensions: dimensions)
        return (lastValid, blocked || !isFullyValid(endVol))
    }

    private static func binarySearchFurthestValid(
        from start: SIMD3<Float>,
        to target: SIMD3<Float>,
        yaw: Float,
        dimensions: DesignDimensions,
        isValidVolume: @escaping (DesignPlacementVolume) -> Bool
    ) -> SIMD3<Float> {
        var lo: Float = 0
        var hi: Float = 1
        var best = start
        for _ in 0..<binarySearchSteps {
            let mid = (lo + hi) * 0.5
            let pos = start + (target - start) * mid
            let vol = DesignPlacementVolume(basePosition: pos, yaw: yaw, dimensions: dimensions)
            if isValidVolume(vol) {
                lo = mid
                best = pos
            } else {
                hi = mid
            }
        }
        return best
    }

    private static func candidateSlideTangents(
        walls: [DesignWallPlane],
        otherItems: [DesignItem]
    ) -> [SIMD3<Float>] {
        var tangents: [SIMD3<Float>] = []
        tangents.reserveCapacity(walls.count + otherItems.count * 2 + 2)

        for wall in walls {
            let tx = -wall.normal.z
            let tz = wall.normal.x
            let len = hypotf(tx, tz)
            if len > 1e-5 {
                tangents.append(SIMD3<Float>(tx / len, 0, tz / len))
            }
        }

        for other in otherItems {
            let vol = DesignPlacementVolume(item: other)
            tangents.append(vol.axisX)
            tangents.append(vol.axisZ)
        }

        // World X/Z fallback for LiDAR mesh obstacles without an explicit wall plane normal.
        tangents.append(SIMD3<Float>(1, 0, 0))
        tangents.append(SIMD3<Float>(0, 0, 1))
        return tangents
    }
}
