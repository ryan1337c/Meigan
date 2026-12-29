//
//  DesignDragEngine.swift
//  Meigan
//
//  One-finger drag support + collision stepping: overlap hysteresis chooses real supports
//  (plane or mesh band), pointing chooses item tops to climb, then the solver slides on that plane.
//

import Foundation
import simd

@MainActor
struct DesignDragEngine {
    var grabOffsetXZ = SIMD2<Float>(0, 0)
    var supportID: DesignSupportID?
    /// Height of the horizontal plane currently anchored to `grabOffsetXZ`.
    /// Set from the 3D mesh hit at drag start (eliminating floor-projection parallax)
    /// and updated when climbing or dropping onto a new support height.
    private(set) var grabPlaneY: Float?
    /// Height of the synthetic floor while `supportID == .floorFallback`.
    private var fallbackFloorY: Float?
    /// Holds off an immediate switch back to the support just left.
    private var changeLock: DesignSupportChangeLock?
    /// How far past the flush point a drop may look for a clear landing, in 1 cm steps.
    private static let dropNudgeSteps = 6
    private static let dropNudgeMeters: Float = 0.01

    private struct CandidateAnchor {
        let xz: SIMD2<Float>
        let planeY: Float
        let offsetXZ: SIMD2<Float>
    }

    func activeGrabPlaneY(fallback: Float) -> Float {
        grabPlaneY ?? fallback
    }

    /// Starts a drag. If `item` already overlaps, it is depenetrated first and the
    /// repaired pose is returned so the grab offset stays attached to the clear box.
    /// Prefer passing `grabPoint` (the 3D world hit on the item's mesh) so `grabOffsetXZ`
    /// captures only the local horizontal offset on the item without camera-angle parallax.
    mutating func begin(
        item: DesignItem,
        grabPoint: SIMD3<Float>? = nil,
        planeHit: SIMD3<Float>?,
        worldSupports: [DesignSupportSurface],
        walls: [DesignWallPlane] = [],
        otherItems: [DesignItem] = [],
        isFullyValid: ((DesignPlacementVolume, [DesignItem]) -> Bool)? = nil
    ) -> DesignItem {
        var current = item
        if let isFullyValid, !isFullyValid(DesignPlacementVolume(item: current), otherItems) {
            current = DesignManipulationSolver.repairedPose(
                item: current,
                walls: walls,
                otherItems: otherItems,
                isFullyValid: { isFullyValid($0, otherItems) }
            )
        }
        supportID = DesignSupportResolver.inferredSupportID(
            movingFootprint: current.shape.footprint(at: current.pose),
            baseY: current.lowestY,
            supports: worldSupports
        )
        fallbackFloorY = nil
        changeLock = nil
        if supportID == nil,
           let floorY = DesignFloorFallback.lowestKnownFloorY(supports: worldSupports, otherItems: otherItems),
           abs(floorY - current.lowestY) <= DesignSupportResolver.heightMatchToleranceMeters {
            supportID = .floorFallback
            fallbackFloorY = floorY
        }
        if let grabPoint {
            let maxY = current.lowestY + current.shape.localBounds.extents.y
            grabPlaneY = min(max(grabPoint.y, current.lowestY), maxY)
            grabOffsetXZ = SIMD2<Float>(current.basePosition.x - grabPoint.x, current.basePosition.z - grabPoint.z)
        } else if let planeHit {
            grabPlaneY = planeHit.y
            grabOffsetXZ = SIMD2<Float>(current.basePosition.x - planeHit.x, current.basePosition.z - planeHit.z)
        } else {
            grabPlaneY = nil
            grabOffsetXZ = .zero
        }
        return current
    }

    static func supportHeight(
        for item: DesignItem,
        supportID: DesignSupportID?,
        supports: [DesignSupportSurface]
    ) -> Float {
        if let supportID, let support = supports.first(where: { $0.id == supportID }) {
            return support.heightY
        }
        return item.lowestY
    }

    /// Fixed-XZ step (same target at every height); used by tests and simple callers.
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
            item: item,
            target: DesignDragTarget(fixedXZ: targetXZ),
            worldSupports: worldSupports,
            walls: walls,
            otherItems: otherItems,
            isRoughlyValid: isRoughlyValid,
            isFullyValid: isFullyValid
        )
    }

    /// One drag update. The support is decided once, from footprints placed under the finger
    /// at each candidate's anchor, then the item is resolved on that support.
    mutating func step(
        item: DesignItem,
        target: DesignDragTarget,
        now: TimeInterval = ProcessInfo.processInfo.systemUptime,
        worldSupports: [DesignSupportSurface],
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isRoughlyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool
    ) -> DesignDragStepResult {
        var worldSupports = worldSupports
        if supportID == .floorFallback, let fallbackFloorY {
            worldSupports.append(DesignFloorFallback.surface(atY: fallbackFloorY))
        }
        let footprint = item.shape.footprint(at: item.pose)
        let currentSurface = surface(for: supportID, in: worldSupports)
        let currentY = currentSurface?.heightY ?? item.lowestY
        let activePlaneY = grabPlaneY ?? currentY
        let currentOffsetXZ = grabOffsetXZ
        let currentID = supportID
        let pointedTop = pointedTop(
            item: item,
            target: target,
            currentSurface: currentSurface,
            activePlaneY: activePlaneY,
            walls: walls,
            otherItems: otherItems,
            isRoughlyValid: isRoughlyValid,
            isFullyValid: isFullyValid
        )

        let anchorFor: (DesignSupportSurface) -> CandidateAnchor = { surface in
            Self.candidateAnchor(
                for: surface,
                footprint: footprint,
                currentID: currentID,
                pointedTop: pointedTop,
                activePlaneY: activePlaneY,
                grabOffsetXZ: currentOffsetXZ,
                target: target
            )
        }
        let footprintOn: (DesignSupportSurface) -> DesignXZPolygon = { surface in
            footprint.movedToCenter(anchorFor(surface).xz)
        }
        guard let preferred = DesignSupportResolver.preferredSupport(
            footprintOn: footprintOn,
            current: supportID,
            supports: worldSupports,
            restingY: item.lowestY,
            pointedTop: pointedTop
        ) else {
            return DesignDragStepResult(
                basePosition: item.basePosition,
                planeNormal: item.planeNormal,
                wasBlocked: true
            )
        }

        let before = supportID
        let locked: (DesignSupportID) -> Bool = { [changeLock] id in
            changeLock?.blocksReturn(to: id, target: target, now: now) ?? false
        }
        let result = resolve(
            lockedDecision(preferred, footprintOn: footprintOn, worldSupports: worldSupports, isLocked: locked),
            item: item,
            target: target,
            anchorFor: anchorFor,
            footprintOn: footprintOn,
            pointedTop: pointedTop,
            worldSupports: worldSupports,
            walls: walls,
            otherItems: otherItems,
            allowsFallbackDrop: !locked(.floorFallback),
            isRoughlyValid: isRoughlyValid,
            isFullyValid: isFullyValid
        )
        if let before, supportID != before {
            let lockY = grabPlaneY ?? item.lowestY
            changeLock = DesignSupportChangeLock(
                previous: before,
                referenceY: lockY,
                fingerXZ: target.with(grabOffsetXZ: grabOffsetXZ).xz(atY: lockY),
                time: now
            )
        }
        return result
    }

    // MARK: - Private

    /// The other item's top the finger is on, or nil when it is on the dragged item or on nothing.
    /// The dragged item is judged where it would sit if it stayed on its current support, so a fast
    /// swipe that outruns its last pose is not mistaken for pointing past it.
    private func pointedTop(
        item: DesignItem,
        target: DesignDragTarget,
        currentSurface: DesignSupportSurface?,
        activePlaneY: Float,
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isRoughlyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool
    ) -> DesignSupportID? {
        guard let hit = DesignPointedTop.hit(target: target, draggedID: item.id, otherItems: otherItems),
              hit.supportID != supportID
        else { return nil }

        var staying = item
        if let currentSurface {
            let stayed = resolveOnSupport(
                item: item,
                support: currentSurface,
                targetXZ: target.xz(atY: activePlaneY),
                walls: walls,
                otherItems: items(otherItems, excludingSupport: currentSurface.id),
                isRoughlyValid: isRoughlyValid,
                isFullyValid: isFullyValid
            )
            staying = item.with(basePosition: stayed.basePosition, planeNormal: stayed.planeNormal)
        }
        let isOnDraggedItem = DesignPointedTop.isFingerOnDraggedItem(
            staying,
            ratherThan: hit,
            target: target,
            grabPlaneY: activePlaneY
        )
        return isOnDraggedItem ? nil : hit.supportID
    }

    /// Computes the candidate XZ and drag-plane anchor for a support surface.
    /// - Current support: evaluated at `activePlaneY` so dragging tracks the 3D grab point with zero jump.
    /// - Item top under the finger: keeps the grab offset, or centres the item on the finger when
    ///   that rests more of it on the top (so an item grabbed near its edge still lands on it).
    /// - All other surfaces: evaluated at `surface.heightY` with the zero-parallax `grabOffsetXZ`.
    private static func candidateAnchor(
        for surface: DesignSupportSurface,
        footprint: DesignXZPolygon,
        currentID: DesignSupportID?,
        pointedTop: DesignSupportID?,
        activePlaneY: Float,
        grabOffsetXZ: SIMD2<Float>,
        target: DesignDragTarget
    ) -> CandidateAnchor {
        if surface.id == currentID {
            return CandidateAnchor(
                xz: target.xz(atY: activePlaneY),
                planeY: activePlaneY,
                offsetXZ: grabOffsetXZ
            )
        }

        let surfaceAnchor = CandidateAnchor(
            xz: target.xz(atY: surface.heightY),
            planeY: surface.heightY,
            offsetXZ: grabOffsetXZ
        )

        guard surface.id == pointedTop, let rawXZ = target.rawXZ(atY: surface.heightY) else {
            return surfaceAnchor
        }
        let directAnchor = CandidateAnchor(xz: rawXZ, planeY: surface.heightY, offsetXZ: .zero)
        let offsetCoverage = surface.coverage(of: footprint.movedToCenter(surfaceAnchor.xz))
        let directCoverage = surface.coverage(of: footprint.movedToCenter(directAnchor.xz))
        return directCoverage > offsetCoverage + 1e-4 ? directAnchor : surfaceAnchor
    }

    /// A switch straight back to the support just left is held off by `changeLock`.
    private func lockedDecision(
        _ decision: DesignSupportDecision,
        footprintOn: (DesignSupportSurface) -> DesignXZPolygon,
        worldSupports: [DesignSupportSurface],
        isLocked: (DesignSupportID) -> Bool
    ) -> DesignSupportDecision {
        guard case .moveTo(let next) = decision, isLocked(next.id),
              let current = surface(for: supportID, in: worldSupports)
        else { return decision }
        let stays = current.coverage(of: footprintOn(current)) >= DesignSupportResolver.stackExitOverlap
        return stays ? .remain(current) : .holdAtExit(current)
    }

    private mutating func resolve(
        _ decision: DesignSupportDecision,
        item: DesignItem,
        target: DesignDragTarget,
        anchorFor: (DesignSupportSurface) -> CandidateAnchor,
        footprintOn: (DesignSupportSurface) -> DesignXZPolygon,
        pointedTop: DesignSupportID?,
        worldSupports: [DesignSupportSurface],
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        allowsFallbackDrop: Bool,
        isRoughlyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool
    ) -> DesignDragStepResult {
        switch decision {
        case .remain(let support):
            supportID = support.id
            return resolveOnSupport(
                item: item,
                support: support,
                targetXZ: anchorFor(support).xz,
                walls: walls,
                otherItems: items(otherItems, excludingSupport: support.id),
                isRoughlyValid: isRoughlyValid,
                isFullyValid: isFullyValid
            )

        case .moveTo(let support):
            if support.heightY > item.lowestY + DesignSupportResolver.heightMatchToleranceMeters {
                return resolveClimb(
                    item: item,
                    support: support,
                    anchorFor: anchorFor,
                    footprintOn: footprintOn,
                    pointedTop: pointedTop,
                    worldSupports: worldSupports,
                    walls: walls,
                    otherItems: otherItems,
                    isRoughlyValid: isRoughlyValid,
                    isFullyValid: isFullyValid
                )
            }
            if support.heightY < item.lowestY - DesignSupportResolver.heightMatchToleranceMeters {
                return resolveDrop(
                    item: item,
                    destination: support,
                    anchorFor: anchorFor,
                    worldSupports: worldSupports,
                    walls: walls,
                    otherItems: otherItems,
                    isRoughlyValid: isRoughlyValid,
                    isFullyValid: isFullyValid
                )
            }
            supportID = support.id
            return resolveOnSupport(
                item: item,
                support: support,
                targetXZ: anchorFor(support).xz,
                walls: walls,
                otherItems: items(otherItems, excludingSupport: support.id),
                isRoughlyValid: isRoughlyValid,
                isFullyValid: isFullyValid
            )

        case .holdAtExit(let support):
            if allowsFallbackDrop, let floor = DesignFloorFallback.surface(
                below: support.heightY,
                supports: worldSupports,
                otherItems: otherItems
            ) {
                return resolveDrop(
                    item: item,
                    destination: floor,
                    anchorFor: anchorFor,
                    worldSupports: worldSupports,
                    walls: walls,
                    otherItems: otherItems,
                    isRoughlyValid: isRoughlyValid,
                    isFullyValid: isFullyValid
                )
            }
            return holdAtExit(item: item, support: support, targetXZ: anchorFor(support).xz, blocked: false)
        }
    }

    private mutating func resolveClimb(
        item: DesignItem,
        support: DesignSupportSurface,
        anchorFor: (DesignSupportSurface) -> CandidateAnchor,
        footprintOn: (DesignSupportSurface) -> DesignXZPolygon,
        pointedTop: DesignSupportID?,
        worldSupports: [DesignSupportSurface],
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isRoughlyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool
    ) -> DesignDragStepResult {
        // Try the preferred climb target first; if occupied (e.g., another item is already
        // stacked on it), fall through to any higher qualifying support before staying put.
        var candidates: [DesignSupportSurface] = [support]
        let higherFallbacks = worldSupports
            .filter { candidate in
                candidate.id != support.id
                    && candidate.heightY > support.heightY + DesignSupportResolver.heightMatchToleranceMeters
                    && DesignSupportResolver.enterStrength(
                        of: footprintOn(candidate),
                        on: candidate,
                        climbingFrom: item.lowestY,
                        pointedTop: pointedTop
                    ) != nil
            }
            .sorted { $0.heightY > $1.heightY }
        candidates.append(contentsOf: higherFallbacks)

        for candidate in candidates {
            let anchor = anchorFor(candidate)
            let climbObstacles = items(otherItems, excludingSupport: candidate.id)
            let climbed = pose(item, x: anchor.xz.x, y: candidate.heightY, z: anchor.xz.y, normal: candidate.normal)
            guard isFullyValid(DesignPlacementVolume(item: climbed), climbObstacles) else { continue }

            let lifted = pose(item, x: item.basePosition.x, y: candidate.heightY, z: item.basePosition.z, normal: candidate.normal)
            let startItem = isFullyValid(DesignPlacementVolume(item: lifted), climbObstacles) ? lifted : climbed
            supportID = candidate.id
            grabPlaneY = anchor.planeY
            grabOffsetXZ = anchor.offsetXZ
            return resolveOnSupport(
                item: startItem,
                support: candidate,
                targetXZ: anchor.xz,
                walls: walls,
                otherItems: climbObstacles,
                isRoughlyValid: isRoughlyValid,
                isFullyValid: isFullyValid
            )
        }

        if let current = surface(for: supportID, in: worldSupports) {
            return resolveOnSupport(
                item: item,
                support: current,
                targetXZ: anchorFor(current).xz,
                walls: walls,
                otherItems: items(otherItems, excludingSupport: current.id),
                isRoughlyValid: isRoughlyValid,
                isFullyValid: isFullyValid
            )
        }
        return DesignDragStepResult(
            basePosition: item.basePosition,
            planeNormal: item.planeNormal,
            wasBlocked: true
        )
    }

    private mutating func resolveDrop(
        item: DesignItem,
        destination: DesignSupportSurface,
        anchorFor: (DesignSupportSurface) -> CandidateAnchor,
        worldSupports: [DesignSupportSurface],
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isRoughlyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool
    ) -> DesignDragStepResult {
        let destAnchor = anchorFor(destination)
        let targetXZ = destAnchor.xz
        let leaving = surface(for: supportID, in: worldSupports)
        let moving = item.shape.footprint(at: item.pose)
        let exitDirection: SIMD2<Float>
        if let leaving, let leavingFootprint = leaving.footprint {
            exitDirection = anchorFor(leaving).xz - leavingFootprint.centroid
        } else {
            exitDirection = targetXZ - moving.centroid
        }

        let dropObstacles = items(otherItems, excludingSupport: destination.id)
        let fits: (DesignItem) -> Bool = { isFullyValid(DesignPlacementVolume(item: $0), dropObstacles) }

        // Land where the finger is when that spot is clear.
        let atTarget = pose(item, x: targetXZ.x, y: destination.heightY, z: targetXZ.y, normal: destination.normal)
        if fits(atTarget) {
            land(on: destination, planeY: destAnchor.planeY)
            return DesignDragStepResult(basePosition: atTarget.basePosition, planeNormal: destination.normal, wasBlocked: false)
        }

        // Otherwise start just off the support being left (nudged out a little if scan noise
        // is in the way) and slide toward the finger. The drop itself succeeded: not red.
        var startXZ = SIMD2<Float>(item.basePosition.x, item.basePosition.z)
        var nudge = SIMD2<Float>(0, 0)
        if let leavingFootprint = leaving?.footprint {
            startXZ = DesignSupportResolver.flushPositionOffSupport(
                moving: moving,
                support: leavingFootprint,
                direction: exitDirection
            )
            let length = simd_length(exitDirection)
            if length > 1e-5 { nudge = exitDirection / length * Self.dropNudgeMeters }
        }
        let attempts = simd_length(nudge) > 0 ? Self.dropNudgeSteps : 0
        for step in 0...attempts {
            let xz = startXZ + nudge * Float(step)
            let startItem = pose(item, x: xz.x, y: destination.heightY, z: xz.y, normal: destination.normal)
            guard fits(startItem) else { continue }
            land(on: destination, planeY: destAnchor.planeY)
            let slid = resolveOnSupport(
                item: startItem,
                support: destination,
                targetXZ: targetXZ,
                walls: walls,
                otherItems: dropObstacles,
                isRoughlyValid: isRoughlyValid,
                isFullyValid: isFullyValid
            )
            return DesignDragStepResult(basePosition: slid.basePosition, planeNormal: slid.planeNormal, wasBlocked: false)
        }

        if let leaving {
            return holdAtExit(item: item, support: leaving, targetXZ: anchorFor(leaving).xz, blocked: true)
        }
        return DesignDragStepResult(
            basePosition: item.basePosition,
            planeNormal: item.planeNormal,
            wasBlocked: true
        )
    }

    private mutating func land(on destination: DesignSupportSurface, planeY: Float) {
        supportID = destination.id
        grabPlaneY = planeY
        fallbackFloorY = destination.id == .floorFallback ? destination.heightY : nil
    }

    /// Parks the item at the exit edge. A clean edge hold is not a block (no red);
    /// `blocked` is true only when a drop was attempted and something real stopped it.
    private mutating func holdAtExit(
        item: DesignItem,
        support: DesignSupportSurface,
        targetXZ: SIMD2<Float>,
        blocked: Bool
    ) -> DesignDragStepResult {
        supportID = support.id
        guard let footprint = support.footprint else {
            return DesignDragStepResult(
                basePosition: item.basePosition,
                planeNormal: support.normal,
                wasBlocked: blocked
            )
        }
        let moving = item.shape.footprint(at: item.pose)
        let clampedXZ = DesignSupportResolver.clampedToExitOverlap(
            moving: moving,
            support: footprint,
            direction: targetXZ - footprint.centroid
        )
        return DesignDragStepResult(
            basePosition: SIMD3<Float>(clampedXZ.x, item.restingBaseY(onSurfaceY: support.heightY), clampedXZ.y),
            planeNormal: support.normal,
            wasBlocked: blocked
        )
    }

    private func resolveOnSupport(
        item: DesignItem,
        support: DesignSupportSurface,
        targetXZ: SIMD2<Float>,
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isRoughlyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool
    ) -> DesignDragStepResult {
        let start = abs(item.lowestY - support.heightY) < 1e-4
            ? item
            : pose(item, x: item.basePosition.x, y: support.heightY, z: item.basePosition.z, normal: support.normal)
        return DesignManipulationSolver.resolveDragStep(
            item: start,
            targetPosition: SIMD3<Float>(targetXZ.x, start.basePosition.y, targetXZ.y),
            targetNormal: support.normal,
            walls: walls,
            otherItems: otherItems,
            isRoughlyValid: { isRoughlyValid($0, otherItems) },
            isFullyValid: { isFullyValid($0, otherItems) }
        )
    }

    private func surface(
        for id: DesignSupportID?,
        in supports: [DesignSupportSurface]
    ) -> DesignSupportSurface? {
        if let id, let match = supports.first(where: { $0.id == id }) {
            return match
        }
        return nil
    }

    private func items(_ others: [DesignItem], excludingSupport id: DesignSupportID) -> [DesignItem] {
        guard case .item(let supportID, _) = id else { return others }
        return others.filter { $0.id != supportID }
    }

    /// `item` at XZ `(x, z)` with its lowest point resting on a support at height `y`.
    private func pose(_ item: DesignItem, x: Float, y: Float, z: Float, normal: SIMD3<Float>) -> DesignItem {
        item.resting(atX: x, z: z, onSurfaceY: y, normal: normal)
    }
}
