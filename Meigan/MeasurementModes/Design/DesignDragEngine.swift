//
//  DesignDragEngine.swift
//  Meigan
//
//  One-finger drag support + collision stepping for one Design Item or a whole Design Assembly:
//  overlap hysteresis chooses real supports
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

    /// Starts a drag. If `body` already overlaps, it is depenetrated first and the
    /// repaired pose is returned so the grab offset stays attached to the clear box.
    /// Prefer passing `grabPoint` (the 3D world hit on the grabbed part's mesh) so `grabOffsetXZ`
    /// captures only the local horizontal offset on the body without camera-angle parallax.
    mutating func begin(
        body: DesignDragBody,
        grabPoint: SIMD3<Float>? = nil,
        planeHit: SIMD3<Float>?,
        worldSupports: [DesignSupportSurface],
        walls: [DesignWallPlane] = [],
        otherItems: [DesignItem] = [],
        isFullyValid: ((DesignPlacementVolume, [DesignItem]) -> Bool)? = nil
    ) -> DesignDragBody {
        var current = body
        if let isFullyValid, !current.isClear({ isFullyValid($0, otherItems) }) {
            current = DesignManipulationSolver.repairedPose(
                body: current,
                walls: walls,
                otherItems: otherItems,
                isFullyValid: { isFullyValid($0, otherItems) }
            )
        }
        supportID = DesignSupportResolver.inferredSupportID(
            movingFootprint: current.supportFootprint,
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
            grabPlaneY = min(max(grabPoint.y, current.lowestY), current.highestGrabY)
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
        for body: DesignDragBody,
        supportID: DesignSupportID?,
        supports: [DesignSupportSurface]
    ) -> Float {
        if let supportID, let support = supports.first(where: { $0.id == supportID }) {
            return support.heightY
        }
        return body.lowestY
    }

    /// Fixed-XZ step for one item (same target at every height); used by tests and simple callers.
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
            body: DesignDragBody(item),
            target: DesignDragTarget(fixedXZ: targetXZ),
            worldSupports: worldSupports,
            walls: walls,
            otherItems: otherItems,
            isRoughlyValid: isRoughlyValid,
            isFullyValid: isFullyValid
        )
    }

    /// One drag update. The support is decided once, from footprints placed under the finger
    /// at each candidate's anchor, then the body is resolved on that support.
    mutating func step(
        body: DesignDragBody,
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
        let currentSurface = surface(for: supportID, in: worldSupports)
        let currentY = currentSurface?.heightY ?? body.lowestY
        let activePlaneY = grabPlaneY ?? currentY
        let currentOffsetXZ = grabOffsetXZ
        let currentID = supportID
        let pointedTop = pointedTop(
            body: body,
            target: target,
            currentSurface: currentSurface,
            activePlaneY: activePlaneY,
            worldSupports: worldSupports,
            walls: walls,
            otherItems: otherItems,
            isRoughlyValid: isRoughlyValid,
            isFullyValid: isFullyValid
        )

        let anchorFor: (DesignSupportSurface) -> CandidateAnchor = { surface in
            Self.candidateAnchor(
                for: surface,
                body: body,
                currentID: currentID,
                pointedTop: pointedTop,
                activePlaneY: activePlaneY,
                grabOffsetXZ: currentOffsetXZ,
                target: target
            )
        }
        let footprintOn: (DesignSupportSurface) -> DesignContactFootprint = { surface in
            body.supportFootprint(at: anchorFor(surface).xz)
        }
        guard let preferred = DesignSupportResolver.preferredSupport(
            footprintOn: footprintOn,
            current: supportID,
            supports: worldSupports,
            restingY: body.lowestY,
            pointedTop: pointedTop
        ) else {
            return DesignDragStepResult(
                basePosition: body.basePosition,
                planeNormal: body.planeNormal,
                wasBlocked: true
            )
        }

        let before = supportID
        let locked: (DesignSupportID) -> Bool = { [changeLock] id in
            changeLock?.blocksReturn(to: id, target: target, now: now) ?? false
        }
        let result = resolve(
            lockedDecision(preferred, footprintOn: footprintOn, worldSupports: worldSupports, isLocked: locked),
            body: body,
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
            let lockY = grabPlaneY ?? body.lowestY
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

    /// The other item's top the finger is on, or nil when it is on the dragged body or on nothing,
    /// or when no resting part of the body would land on that top.
    /// The dragged body is judged where it would sit if it stayed on its current support, so a fast
    /// swipe that outruns its last pose is not mistaken for pointing past it.
    private func pointedTop(
        body: DesignDragBody,
        target: DesignDragTarget,
        currentSurface: DesignSupportSurface?,
        activePlaneY: Float,
        worldSupports: [DesignSupportSurface],
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isRoughlyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool
    ) -> DesignSupportID? {
        guard let hit = DesignPointedTop.hit(target: target, draggedID: body.lead.id, otherItems: otherItems),
              hit.supportID != supportID
        else { return nil }

        var staying = body
        if let currentSurface {
            let stayed = resolveOnSupport(
                body: body,
                support: currentSurface,
                targetXZ: target.xz(atY: activePlaneY),
                walls: walls,
                otherItems: items(otherItems, excludingSupport: currentSurface.id),
                isRoughlyValid: isRoughlyValid,
                isFullyValid: isFullyValid
            )
            staying = body.moved(to: stayed.basePosition, planeNormal: stayed.planeNormal)
        }
        let isOnDraggedBody = DesignPointedTop.isFingerOnDraggedBody(
            staying,
            ratherThan: hit,
            target: target,
            grabPlaneY: activePlaneY
        )
        guard !isOnDraggedBody else { return nil }

        // Centring on the finger can still leave every leg of a table off a small top.
        guard let top = surface(for: hit.supportID, in: worldSupports) else { return nil }
        let anchor = Self.candidateAnchor(
            for: top,
            body: body,
            currentID: supportID,
            pointedTop: hit.supportID,
            activePlaneY: activePlaneY,
            grabOffsetXZ: grabOffsetXZ,
            target: target
        )
        let canRest = top.coverage(of: body.supportFootprint(at: anchor.xz)) >= DesignSupportResolver.stackExitOverlap
        return canRest ? hit.supportID : nil
    }

    /// Computes the candidate XZ and drag-plane anchor for a support surface.
    /// - Current support: evaluated at `activePlaneY` so dragging tracks the 3D grab point with zero jump.
    /// - Item top under the finger: keeps the grab offset, or centres the body on the finger when
    ///   that rests more of it on the top (so one grabbed near its edge still lands on it).
    /// - All other surfaces: evaluated at `surface.heightY` with the zero-parallax `grabOffsetXZ`.
    private static func candidateAnchor(
        for surface: DesignSupportSurface,
        body: DesignDragBody,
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
        let centringOffset = body.baseXZ - body.supportFootprint.centroid
        let directAnchor = CandidateAnchor(xz: rawXZ + centringOffset, planeY: surface.heightY, offsetXZ: centringOffset)
        let offsetCoverage = surface.coverage(of: body.supportFootprint(at: surfaceAnchor.xz))
        let directCoverage = surface.coverage(of: body.supportFootprint(at: directAnchor.xz))
        return directCoverage > offsetCoverage + 1e-4 ? directAnchor : surfaceAnchor
    }

    /// A switch straight back to the support just left is held off by `changeLock`.
    private func lockedDecision(
        _ decision: DesignSupportDecision,
        footprintOn: (DesignSupportSurface) -> DesignContactFootprint,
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
        body: DesignDragBody,
        target: DesignDragTarget,
        anchorFor: (DesignSupportSurface) -> CandidateAnchor,
        footprintOn: (DesignSupportSurface) -> DesignContactFootprint,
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
                body: body,
                support: support,
                targetXZ: anchorFor(support).xz,
                walls: walls,
                otherItems: items(otherItems, excludingSupport: support.id),
                isRoughlyValid: isRoughlyValid,
                isFullyValid: isFullyValid
            )

        case .moveTo(let support):
            if support.heightY > body.lowestY + DesignSupportResolver.heightMatchToleranceMeters {
                return resolveClimb(
                    body: body,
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
            if support.heightY < body.lowestY - DesignSupportResolver.heightMatchToleranceMeters {
                return resolveDrop(
                    body: body,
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
                body: body,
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
                    body: body,
                    destination: floor,
                    anchorFor: anchorFor,
                    worldSupports: worldSupports,
                    walls: walls,
                    otherItems: otherItems,
                    isRoughlyValid: isRoughlyValid,
                    isFullyValid: isFullyValid
                )
            }
            return holdAtExit(body: body, support: support, targetXZ: anchorFor(support).xz, blocked: false)
        }
    }

    private mutating func resolveClimb(
        body: DesignDragBody,
        support: DesignSupportSurface,
        anchorFor: (DesignSupportSurface) -> CandidateAnchor,
        footprintOn: (DesignSupportSurface) -> DesignContactFootprint,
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
                        climbingFrom: body.lowestY,
                        pointedTop: pointedTop
                    ) != nil
            }
            .sorted { $0.heightY > $1.heightY }
        candidates.append(contentsOf: higherFallbacks)

        for candidate in candidates {
            let anchor = anchorFor(candidate)
            let climbObstacles = items(otherItems, excludingSupport: candidate.id)
            let fits: (DesignDragBody) -> Bool = { $0.isClear { isFullyValid($0, climbObstacles) } }
            let climbed = body.resting(at: anchor.xz, onSurfaceY: candidate.heightY, normal: candidate.normal)
            guard fits(climbed) else { continue }

            let lifted = body.resting(at: body.baseXZ, onSurfaceY: candidate.heightY, normal: candidate.normal)
            let start = fits(lifted) ? lifted : climbed
            supportID = candidate.id
            grabPlaneY = anchor.planeY
            grabOffsetXZ = anchor.offsetXZ
            return resolveOnSupport(
                body: start,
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
                body: body,
                support: current,
                targetXZ: anchorFor(current).xz,
                walls: walls,
                otherItems: items(otherItems, excludingSupport: current.id),
                isRoughlyValid: isRoughlyValid,
                isFullyValid: isFullyValid
            )
        }
        return DesignDragStepResult(
            basePosition: body.basePosition,
            planeNormal: body.planeNormal,
            wasBlocked: true
        )
    }

    private mutating func resolveDrop(
        body: DesignDragBody,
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
        let exitDirection: SIMD2<Float>
        if let leaving, let leavingFootprint = leaving.footprint {
            exitDirection = body.supportFootprint(at: anchorFor(leaving).xz).centroid - leavingFootprint.centroid
        } else {
            exitDirection = targetXZ - body.baseXZ
        }

        let dropObstacles = items(otherItems, excludingSupport: destination.id)
        let fits: (DesignDragBody) -> Bool = { $0.isClear { isFullyValid($0, dropObstacles) } }

        // Land where the finger is when that spot is clear.
        let atTarget = body.resting(at: targetXZ, onSurfaceY: destination.heightY, normal: destination.normal)
        if fits(atTarget) {
            land(on: destination, planeY: destAnchor.planeY)
            return DesignDragStepResult(basePosition: atTarget.basePosition, planeNormal: destination.normal, wasBlocked: false)
        }

        // Otherwise start just off the support being left (nudged out a little if scan noise
        // is in the way) and slide toward the finger. The drop itself succeeded: not red.
        var starts = [body.baseXZ]
        var nudge = SIMD2<Float>(0, 0)
        if let leavingFootprint = leaving?.footprint {
            starts = body.dropOutlines.map { outline in
                let flush = DesignSupportResolver.flushPositionOffSupport(
                    moving: outline,
                    support: leavingFootprint,
                    direction: exitDirection
                )
                return body.baseXZ + (flush - outline.centroid)
            }
            let length = simd_length(exitDirection)
            if length > 1e-5 { nudge = exitDirection / length * Self.dropNudgeMeters }
        }
        let attempts = simd_length(nudge) > 0 ? Self.dropNudgeSteps : 0
        let landings = starts.flatMap { start in (0...attempts).map { start + nudge * Float($0) } }
        for xz in landings {
            let start = body.resting(at: xz, onSurfaceY: destination.heightY, normal: destination.normal)
            guard fits(start) else { continue }
            land(on: destination, planeY: destAnchor.planeY)
            let slid = resolveOnSupport(
                body: start,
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
            return holdAtExit(body: body, support: leaving, targetXZ: anchorFor(leaving).xz, blocked: true)
        }
        return DesignDragStepResult(
            basePosition: body.basePosition,
            planeNormal: body.planeNormal,
            wasBlocked: true
        )
    }

    private mutating func land(on destination: DesignSupportSurface, planeY: Float) {
        supportID = destination.id
        grabPlaneY = planeY
        fallbackFloorY = destination.id == .floorFallback ? destination.heightY : nil
    }

    /// Parks the body at the exit edge. A clean edge hold is not a block (no red);
    /// `blocked` is true only when a drop was attempted and something real stopped it.
    private mutating func holdAtExit(
        body: DesignDragBody,
        support: DesignSupportSurface,
        targetXZ: SIMD2<Float>,
        blocked: Bool
    ) -> DesignDragStepResult {
        supportID = support.id
        guard let footprint = support.footprint else {
            return DesignDragStepResult(
                basePosition: body.basePosition,
                planeNormal: support.normal,
                wasBlocked: blocked
            )
        }
        let moving = body.supportFootprint
        let clampedCentre = DesignSupportResolver.clampedToExitOverlap(
            moving: moving,
            support: footprint,
            direction: targetXZ - footprint.centroid
        )
        let parked = body.resting(
            at: body.baseXZ + (clampedCentre - moving.centroid),
            onSurfaceY: support.heightY,
            normal: support.normal
        )
        return DesignDragStepResult(
            basePosition: parked.basePosition,
            planeNormal: support.normal,
            wasBlocked: blocked
        )
    }

    private func resolveOnSupport(
        body: DesignDragBody,
        support: DesignSupportSurface,
        targetXZ: SIMD2<Float>,
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isRoughlyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool
    ) -> DesignDragStepResult {
        let start = abs(body.lowestY - support.heightY) < 1e-4
            ? body
            : body.resting(at: body.baseXZ, onSurfaceY: support.heightY, normal: support.normal)
        return DesignManipulationSolver.resolveDragStep(
            body: start,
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
}
