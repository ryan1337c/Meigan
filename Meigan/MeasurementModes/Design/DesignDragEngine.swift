//
//  DesignDragEngine.swift
//  Meigan
//
//  One-finger drag support + collision stepping: overlap hysteresis chooses the
//  support (real plane, mesh band, or item face), then the solver slides on that plane.
//

import Foundation
import simd

@MainActor
struct DesignDragEngine {
    var grabOffsetXZ = SIMD2<Float>(0, 0)
    var supportID: DesignSupportID?

    /// Starts a drag. If `item` already overlaps, it is depenetrated first and the
    /// repaired pose is returned so the grab offset stays attached to the clear box.
    mutating func begin(
        item: DesignItem,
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
            baseY: current.basePosition.y,
            supports: worldSupports
        )
        if let planeHit {
            grabOffsetXZ = SIMD2<Float>(current.basePosition.x - planeHit.x, current.basePosition.z - planeHit.z)
        } else {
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
        return item.basePosition.y
    }

    mutating func step(
        item: DesignItem,
        targetXZ: SIMD2<Float>,
        worldSupports: [DesignSupportSurface],
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isRoughlyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool
    ) -> DesignDragStepResult {
        let moving = item.shape.footprint(at: item.pose).movedToCenter(targetXZ)
        guard let decision = DesignSupportResolver.preferredSupport(
            movingFootprint: moving,
            current: supportID,
            supports: worldSupports
        ) else {
            return DesignDragStepResult(
                basePosition: item.basePosition,
                planeNormal: item.planeNormal,
                wasBlocked: true
            )
        }

        switch decision {
        case .remain(let support):
            supportID = support.id
            return resolveOnSupport(
                item: item,
                support: support,
                targetXZ: targetXZ,
                walls: walls,
                otherItems: items(otherItems, excludingSupport: support.id),
                isRoughlyValid: isRoughlyValid,
                isFullyValid: isFullyValid
            )

        case .moveTo(let support):
            if support.heightY > item.basePosition.y + DesignSupportResolver.heightMatchToleranceMeters {
                return resolveClimb(
                    item: item,
                    support: support,
                    targetXZ: targetXZ,
                    worldSupports: worldSupports,
                    walls: walls,
                    otherItems: otherItems,
                    isRoughlyValid: isRoughlyValid,
                    isFullyValid: isFullyValid
                )
            }
            if support.heightY < item.basePosition.y - DesignSupportResolver.heightMatchToleranceMeters {
                return resolveDrop(
                    item: item,
                    destination: support,
                    targetXZ: targetXZ,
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
                targetXZ: targetXZ,
                walls: walls,
                otherItems: items(otherItems, excludingSupport: support.id),
                isRoughlyValid: isRoughlyValid,
                isFullyValid: isFullyValid
            )

        case .holdAtExit(let support):
            return holdAtExit(item: item, support: support, targetXZ: targetXZ)
        }
    }

    // MARK: - Private

    private mutating func resolveClimb(
        item: DesignItem,
        support: DesignSupportSurface,
        targetXZ: SIMD2<Float>,
        worldSupports: [DesignSupportSurface],
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isRoughlyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool
    ) -> DesignDragStepResult {
        let climbObstacles = items(otherItems, excludingSupport: support.id)
        let climbed = pose(item, x: targetXZ.x, y: support.heightY, z: targetXZ.y, normal: support.normal)
        if isFullyValid(DesignPlacementVolume(item: climbed), climbObstacles) {
            let lifted = pose(item, x: item.basePosition.x, y: support.heightY, z: item.basePosition.z, normal: support.normal)
            let startItem = isFullyValid(DesignPlacementVolume(item: lifted), climbObstacles) ? lifted : climbed
            supportID = support.id
            return resolveOnSupport(
                item: startItem,
                support: support,
                targetXZ: targetXZ,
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
                targetXZ: targetXZ,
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
        targetXZ: SIMD2<Float>,
        worldSupports: [DesignSupportSurface],
        walls: [DesignWallPlane],
        otherItems: [DesignItem],
        isRoughlyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume, [DesignItem]) -> Bool
    ) -> DesignDragStepResult {
        let leaving = surface(for: supportID, in: worldSupports)
        let moving = item.shape.footprint(at: item.pose)
        let exitDirection: SIMD2<Float>
        if let leavingFootprint = leaving?.footprint {
            exitDirection = targetXZ - leavingFootprint.centroid
        } else {
            exitDirection = targetXZ - moving.centroid
        }

        var startItem = pose(item, x: item.basePosition.x, y: destination.heightY, z: item.basePosition.z, normal: destination.normal)
        if let leavingFootprint = leaving?.footprint {
            let flushXZ = DesignSupportResolver.flushPositionOffSupport(
                moving: moving,
                support: leavingFootprint,
                direction: exitDirection
            )
            startItem = pose(item, x: flushXZ.x, y: destination.heightY, z: flushXZ.y, normal: destination.normal)
        }

        let dropObstacles = items(otherItems, excludingSupport: destination.id)
        if isFullyValid(DesignPlacementVolume(item: startItem), dropObstacles) {
            supportID = destination.id
            return resolveOnSupport(
                item: startItem,
                support: destination,
                targetXZ: targetXZ,
                walls: walls,
                otherItems: dropObstacles,
                isRoughlyValid: isRoughlyValid,
                isFullyValid: isFullyValid
            )
        }

        if let leaving {
            return holdAtExit(item: item, support: leaving, targetXZ: targetXZ)
        }
        return DesignDragStepResult(
            basePosition: item.basePosition,
            planeNormal: item.planeNormal,
            wasBlocked: true
        )
    }

    private mutating func holdAtExit(
        item: DesignItem,
        support: DesignSupportSurface,
        targetXZ: SIMD2<Float>
    ) -> DesignDragStepResult {
        supportID = support.id
        guard let footprint = support.footprint else {
            return DesignDragStepResult(
                basePosition: item.basePosition,
                planeNormal: support.normal,
                wasBlocked: true
            )
        }
        let moving = item.shape.footprint(at: item.pose)
        let clampedXZ = DesignSupportResolver.clampedToExitOverlap(
            moving: moving,
            support: footprint,
            direction: targetXZ - footprint.centroid
        )
        return DesignDragStepResult(
            basePosition: SIMD3<Float>(clampedXZ.x, support.heightY, clampedXZ.y),
            planeNormal: support.normal,
            wasBlocked: true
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
        let start = abs(item.basePosition.y - support.heightY) < 1e-4
            ? item
            : pose(item, x: item.basePosition.x, y: support.heightY, z: item.basePosition.z, normal: support.normal)
        return DesignManipulationSolver.resolveDragStep(
            item: start,
            targetPosition: SIMD3<Float>(targetXZ.x, support.heightY, targetXZ.y),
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

    private func pose(_ item: DesignItem, x: Float, y: Float, z: Float, normal: SIMD3<Float>) -> DesignItem {
        DesignItem(
            id: item.id,
            kind: item.kind,
            dimensions: item.dimensions,
            basePosition: SIMD3<Float>(x, y, z),
            yaw: item.yaw,
            planeNormal: normal
        )
    }
}
