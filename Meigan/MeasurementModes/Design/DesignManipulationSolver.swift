//
//  DesignManipulationSolver.swift
//  Meigan
//
//  Pure nonisolated geometry & collision-resolution solver for dragging a selected
//  Design Item across horizontal surfaces and stacked item tops. Rotation is resolved
//  by `DesignRotationController` (allow-but-red, revert on release).
//

import Foundation
import simd

/// Result of resolving one drag step for a selected Design Item.
nonisolated struct DesignDragStepResult: Equatable, Sendable {
    let basePosition: SIMD3<Float>
    let planeNormal: SIMD3<Float>
    let wasBlocked: Bool
}

/// Hit against the top face of another placed Design Item during a drag raycast.
nonisolated struct DesignItemTopFaceHit: Equatable, Sendable {
    let itemID: UUID
    /// Index into the item's `supportFaces(at:)`.
    let faceIndex: Int
    let point: SIMD3<Float>
    let distance: Float

    var supportID: DesignSupportID { .item(itemID, face: faceIndex) }
}

nonisolated enum DesignManipulationSolver {
    static let binarySearchSteps = 10
    /// Substep length as a fraction of the item's smaller footprint side.
    static let substepExtentFraction: Float = 0.45
    /// Absolute floor for a substep; always capped at half the smaller side so a thin box cannot skip a wall.
    static let minSubstepMeters: Float = 0.001

    /// Tilted items also count their height, since any face can end up facing the motion.
    static func maxDragSubstep(for shape: DesignShape, isUpright: Bool = true) -> Float {
        let extents = shape.localBounds.extents
        let footprintMin = min(extents.x, extents.z)
        let minExtent = isUpright ? footprintMin : min(footprintMin, extents.y)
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
            orientation: startItem.orientation,
            shape: startItem.shape,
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

        let contactCenter = DesignPlacementVolume(
            basePosition: contactPos,
            orientation: startItem.orientation,
            shape: startItem.shape
        ).center
        let tangents = candidateSlideTangents(walls: walls, otherItems: otherItems, contactCenter: contactCenter)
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
                orientation: startItem.orientation,
                shape: startItem.shape,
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

    /// Raycasts against the upward support faces of all placed Design Items except `excludingID`.
    static func raycastItemTopFaces(
        rayOrigin: SIMD3<Float>,
        rayDirection: SIMD3<Float>,
        items: [DesignItem],
        excludingID: UUID
    ) -> DesignItemTopFaceHit? {
        guard rayDirection.y < -1e-4 else { return nil }
        var closest: DesignItemTopFaceHit?

        for item in items where item.id != excludingID {
            for (index, face) in item.shape.supportFaces(at: item.pose).enumerated() {
                let t = (face.heightY - rayOrigin.y) / rayDirection.y
                guard t > 0.01, t < 30.0, t.isFinite else { continue }
                if let existing = closest, t >= existing.distance { continue }

                let hitPoint = rayOrigin + rayDirection * t
                let hitXZ = SIMD2<Float>(hitPoint.x, hitPoint.z)
                if DesignSurfaceSnapper.contains(face.outline, point: hitXZ) {
                    closest = DesignItemTopFaceHit(itemID: item.id, faceIndex: index, point: hitPoint, distance: t)
                }
            }
        }

        return closest
    }

    // MARK: - Private helpers

    /// Sweeps from `start` to `target` in substeps small enough that a shape cannot skip a
    /// thin wall, applying the full test on each sample and binary-searching only the
    /// first blocked substep interval.
    private static func sweepFurthestValid(
        from start: SIMD3<Float>,
        to target: SIMD3<Float>,
        orientation: simd_quatf,
        shape: DesignShape,
        isRoughlyValid: @escaping (DesignPlacementVolume) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume) -> Bool
    ) -> (position: SIMD3<Float>, wasBlocked: Bool) {
        let totalDist = simd_distance(start, target)
        guard totalDist > 1e-6 else {
            let startVol = DesignPlacementVolume(basePosition: start, orientation: orientation, shape: shape)
            return (start, !isFullyValid(startVol))
        }

        let maxSubstep = maxDragSubstep(for: shape, isUpright: DesignOrientation.isUpright(orientation))
        let steps = max(1, Int(ceil(totalDist / max(maxSubstep, 1e-4))))

        var lastValid = start
        var blocked = false
        for step in 1...steps {
            let t = Float(step) / Float(steps)
            let candidatePos = start + (target - start) * t
            let vol = DesignPlacementVolume(basePosition: candidatePos, orientation: orientation, shape: shape)
            let roughlyValid = isRoughlyValid(vol)
            if roughlyValid, isFullyValid(vol) {
                lastValid = candidatePos
                continue
            }

            let cheapContact = roughlyValid
                ? candidatePos
                : binarySearchFurthestValid(
                    from: lastValid,
                    to: candidatePos,
                    orientation: orientation,
                    shape: shape,
                    isValidVolume: isRoughlyValid
                )
            let cheapVol = DesignPlacementVolume(basePosition: cheapContact, orientation: orientation, shape: shape)
            if isFullyValid(cheapVol) {
                lastValid = cheapContact
            } else {
                lastValid = binarySearchFurthestValid(
                    from: lastValid,
                    to: cheapContact,
                    orientation: orientation,
                    shape: shape,
                    isValidVolume: isFullyValid
                )
            }
            blocked = true
            break
        }

        let endVol = DesignPlacementVolume(basePosition: lastValid, orientation: orientation, shape: shape)
        return (lastValid, blocked || !isFullyValid(endVol))
    }

    private static func binarySearchFurthestValid(
        from start: SIMD3<Float>,
        to target: SIMD3<Float>,
        orientation: simd_quatf,
        shape: DesignShape,
        isValidVolume: @escaping (DesignPlacementVolume) -> Bool
    ) -> SIMD3<Float> {
        var lo: Float = 0
        var hi: Float = 1
        var best = start
        for _ in 0..<binarySearchSteps {
            let mid = (lo + hi) * 0.5
            let pos = start + (target - start) * mid
            let vol = DesignPlacementVolume(basePosition: pos, orientation: orientation, shape: shape)
            if isValidVolume(vol) {
                lo = mid
                best = pos
            } else {
                hi = mid
            }
        }
        return best
    }

    /// Slide directions to try after contact: wall tangents, each flat obstacle's X/Z axes, the
    /// contact tangent around each upright round obstacle (its axes are arbitrary), and world X/Z.
    /// Exact repeats (or reversals) are dropped, since they slide to the same target.
    private static func candidateSlideTangents(
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        contactCenter: SIMD3<Float>
    ) -> [SIMD3<Float>] {
        var tangents: [SIMD3<Float>] = []
        tangents.reserveCapacity(walls.count + otherItems.count * 2 + 2)
        func append(_ tangent: SIMD3<Float>) {
            guard !tangents.contains(where: { $0 == tangent || $0 == -tangent }) else { return }
            tangents.append(tangent)
        }

        for wall in walls {
            if let tangent = horizontalTangent(perpendicularTo: SIMD2<Float>(wall.normal.x, wall.normal.z)) {
                append(tangent)
            }
        }

        for other in otherItems {
            let vol = DesignPlacementVolume(item: other)
            if other.shape.hasCurvedWall, vol.isUpright {
                let away = SIMD2<Float>(contactCenter.x - vol.center.x, contactCenter.z - vol.center.z)
                if let tangent = horizontalTangent(perpendicularTo: away) {
                    append(tangent)
                }
            } else {
                append(vol.axisX)
                append(vol.axisZ)
            }
        }

        // World X/Z fallback for LiDAR mesh obstacles without an explicit wall plane normal.
        append(SIMD3<Float>(1, 0, 0))
        append(SIMD3<Float>(0, 0, 1))
        return tangents
    }

    /// Unit horizontal direction perpendicular to the XZ vector `normal`, or `nil` if degenerate.
    private static func horizontalTangent(perpendicularTo normal: SIMD2<Float>) -> SIMD3<Float>? {
        let tx = -normal.y
        let tz = normal.x
        let len = hypotf(tx, tz)
        guard len > 1e-5 else { return nil }
        return SIMD3<Float>(tx / len, 0, tz / len)
    }
}
