//
//  DesignManipulationSolver.swift
//  Meigan
//
//  Pure nonisolated geometry & collision-resolution solver for dragging the selected
//  Design Item or Design Assembly across horizontal surfaces and stacked item tops. Rotation is resolved
//  by `DesignRotationController` (allow-but-red, revert on release).
//

import Foundation
import simd

/// Result of resolving one drag step: where the body's lead part ends up.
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
            body: DesignDragBody(item),
            targetPosition: targetPosition,
            targetNormal: targetNormal,
            walls: walls,
            otherItems: otherItems,
            isRoughlyValid: isValidVolume,
            isFullyValid: isValidVolume
        )
    }

    static func resolveDragStep(
        body: DesignDragBody,
        targetPosition: SIMD3<Float>,
        targetNormal: SIMD3<Float>,
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isRoughlyValid: @escaping (DesignPlacementVolume) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume) -> Bool
    ) -> DesignDragStepResult {
        var start = body
        if !start.isClear(isFullyValid) {
            start = repairedPose(body: start, walls: walls, otherItems: otherItems, isFullyValid: isFullyValid)
        }
        let flatTarget = SIMD3<Float>(targetPosition.x, start.basePosition.y, targetPosition.z)
        if !start.isClear(isFullyValid) {
            let origin = DesignBodySweep(body: start, walls: walls, isRoughlyValid: isRoughlyValid, isFullyValid: isFullyValid)
            start = escapeOverlapping(
                body: start,
                toward: flatTarget,
                walls: walls,
                otherItems: otherItems,
                isClear: origin.isFullyValid
            )
            if !origin.isFullyValid(start) {
                return DesignDragStepResult(basePosition: start.basePosition, planeNormal: targetNormal, wasBlocked: true)
            }
        }

        let sweep = DesignBodySweep(body: start, walls: walls, isRoughlyValid: isRoughlyValid, isFullyValid: isFullyValid)
        let direct = sweep.furthestValid(from: .zero, by: flatTarget - start.basePosition)
        guard let blockedPart = direct.blockedPart else {
            return DesignDragStepResult(
                basePosition: start.basePosition + direct.offset,
                planeNormal: targetNormal,
                wasBlocked: false
            )
        }

        let slid = slide(
            sweep,
            from: direct.offset,
            to: flatTarget - start.basePosition,
            tangents: candidateSlideTangents(
                walls: walls,
                otherItems: otherItems,
                contactCenter: start.parts[blockedPart].centerPosition + direct.offset
            )
        )
        return DesignDragStepResult(basePosition: start.basePosition + slid, planeNormal: targetNormal, wasBlocked: true)
    }

    /// Closest the body gets to `target` by sliding from `contact` along one of `tangents`.
    /// Offsets are measured from the sweep's start pose.
    private static func slide(
        _ sweep: DesignBodySweep,
        from contact: SIMD3<Float>,
        to target: SIMD3<Float>,
        tangents: [SIMD3<Float>]
    ) -> SIMD3<Float> {
        let remaining = target - contact
        let remainingDistSq = simd_length_squared(remaining)
        var best = contact
        guard remainingDistSq > 1e-8 else { return best }
        var bestDistSq = remainingDistSq

        let slides = tangents
            .map { (tangent: $0, travel: simd_dot(remaining, $0)) }
            .filter { abs($0.travel) > 1e-4 }
            .sorted { abs($0.travel) > abs($1.travel) }
        for (tangent, travel) in slides {
            // Even unobstructed, this slide (and every shorter one after it) ends no closer.
            guard remainingDistSq - travel * travel < bestDistSq else { break }
            let slid = sweep.furthestValid(from: contact, by: tangent * travel).offset
            let distSq = simd_distance_squared(slid, target)
            if distSq < bestDistSq {
                bestDistSq = distSq
                best = slid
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
