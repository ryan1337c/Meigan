//
//  DesignWallCollision.swift
//  Meigan
//
//  Bounded wall slabs, start-side crossing, penetration depth, and depenetration
//  for Design Item drag. Preview footprint splits still use the mid-plane.
//

import Foundation
import simd

nonisolated enum DesignWallCollision {
    /// Separation added when pushing a volume out of a wall slab.
    static let depenetrationClearanceMeters: Float = 0.002
    private static let depenetrationIterations = 4

    /// Wall rectangle extended downward to `downToY` and given a collision thickness.
    nonisolated struct ExpandedWall: Equatable, Sendable {
        let wall: DesignWallPlane
        let center: SIMD3<Float>
        let halfWidth: Float
        let halfHeight: Float
        let halfThickness: Float
        let minY: Float
        let maxY: Float

        var normal: SIMD3<Float> { wall.normal }
        var tangentU: SIMD3<Float> { wall.tangentU }
    }

    static func expanded(_ wall: DesignWallPlane, downToY: Float) -> ExpandedWall {
        let halfT = DesignWallPlane.slabThicknessMeters * 0.5
        let v = wall.tangentV
        let topY = wall.center.y + abs(v.y) * wall.halfHeight
        let currentBottomY = wall.center.y - abs(v.y) * wall.halfHeight
        let bottomY = min(currentBottomY, downToY)
        let height = max(topY - bottomY, wall.halfHeight * 2)
        let midY = (topY + bottomY) * 0.5
        // Shift along +Y only; vertical walls stay on the same plane.
        let center = SIMD3<Float>(wall.center.x, midY, wall.center.z)
        return ExpandedWall(
            wall: wall,
            center: center,
            halfWidth: wall.halfWidth,
            halfHeight: height * 0.5,
            halfThickness: halfT,
            minY: bottomY,
            maxY: topY
        )
    }

    static func expanded(_ wall: DesignWallPlane, for volume: DesignPlacementVolume) -> ExpandedWall {
        expanded(wall, downToY: volume.basePosition.y - DesignWallPlane.downwardMarginMeters)
    }

    /// True when the upright OBB overlaps the wall's thickened, downward-extended slab.
    static func obbIntersectsSlab(_ obb: DesignOBB, wall: DesignWallPlane, extendDownToY: Float) -> Bool {
        let expandedWall = expanded(wall, downToY: extendDownToY)
        let itemMinY = obb.center.y - obb.halfExtents.y
        let itemMaxY = obb.center.y + obb.halfExtents.y
        if itemMaxY < expandedWall.minY || itemMinY > expandedWall.maxY { return false }
        return !separatedInXZ(obb: obb, wall: expandedWall)
    }

    /// Signed distance from the volume centre to the wall mid-plane (positive = along `wall.normal`).
    static func centreSignedDistance(_ volume: DesignPlacementVolume, wall: DesignWallPlane) -> Float {
        let expandedWall = expanded(wall, for: volume)
        return simd_dot(volume.center - expandedWall.center, wall.normal)
    }

    /// Half-extent of the volume projected onto the wall normal.
    static func projectedRadius(_ volume: DesignPlacementVolume, onto normal: SIMD3<Float>) -> Float {
        abs(simd_dot(volume.axisX, normal)) * volume.halfWidth
            + abs(simd_dot(volume.axisY, normal)) * volume.halfHeight
            + abs(simd_dot(volume.axisZ, normal)) * volume.halfDepth
    }

    /// Depth of the volume inside this wall's bounded slab, or 0 if it does not overlap.
    static func penetrationDepth(_ volume: DesignPlacementVolume, wall: DesignWallPlane) -> Float {
        let expandedWall = expanded(wall, for: volume)
        let itemMinY = volume.basePosition.y
        let itemMaxY = volume.basePosition.y + Float(volume.dimensions.heightMeters)
        if itemMaxY < expandedWall.minY || itemMinY > expandedWall.maxY { return 0 }

        let radius = projectedRadius(volume, onto: wall.normal)
        let distance = simd_dot(volume.center - expandedWall.center, wall.normal)
        let overlapAlongNormal = radius + expandedWall.halfThickness - abs(distance)
        guard overlapAlongNormal > 0 else { return 0 }

        let delta = SIMD2<Float>(
            volume.center.x - expandedWall.center.x,
            volume.center.z - expandedWall.center.z
        )
        let u2 = xz(wall.tangentU)
        guard simd_length_squared(u2) > 1e-10 else { return 0 }
        let uDir = simd_normalize(u2)
        let alongU = abs(simd_dot(delta, uDir))
        let radiusU = xzRadius(volume, along: uDir)
        guard alongU < radiusU + expandedWall.halfWidth else { return 0 }
        return overlapAlongNormal
    }

    /// Maximum wall-slab penetration plus a conservative placed-item term.
    static func penetrationDepth(
        volume: DesignPlacementVolume,
        walls: [DesignWallPlane],
        placedItems: [DesignItem]
    ) -> Float {
        var depth: Float = 0
        for wall in walls {
            depth = max(depth, penetrationDepth(volume, wall: wall))
        }
        let candidate = DesignBoxGeometry(dimensions: volume.dimensions)
            .collisionVolume(at: DesignItemPose(basePosition: volume.basePosition, yaw: volume.yaw))
            .inset(by: DesignPlacementVolume.placedItemOverlapToleranceMeters)
        for item in placedItems {
            if DesignCollisionGeometry.volumesOverlap(candidate, item.shape.collisionVolume(at: item.pose)) {
                let other = DesignPlacementVolume(item: item)
                let delta = volume.center - other.center
                let overlapX = volume.halfWidth + other.halfWidth - abs(simd_dot(delta, volume.axisX))
                let overlapZ = volume.halfDepth + other.halfDepth - abs(simd_dot(delta, volume.axisZ))
                let overlapY = volume.halfHeight + other.halfHeight - abs(delta.y)
                if overlapX > 0, overlapZ > 0, overlapY > 0 {
                    depth = max(depth, min(overlapX, min(overlapZ, overlapY)))
                }
            }
        }
        return depth
    }

    /// True when `candidate` is on the opposite side of a bounded wall from `start`,
    /// or the path from `start` to `candidate` passes through that wall's slab.
    /// Start-side is the side `start` occupies, not merely the camera-facing normal.
    static func crossesStartSide(
        from start: DesignPlacementVolume,
        to candidate: DesignPlacementVolume,
        walls: [DesignWallPlane]
    ) -> Bool {
        for wall in walls {
            if startIntersectsOrPathCrosses(from: start, to: candidate, wall: wall) { return true }
        }
        return false
    }

    /// Pushes `volume` out of overlapping wall slabs along each wall's nearest exit normal.
    static func depenetrate(
        _ volume: DesignPlacementVolume,
        walls: [DesignWallPlane]
    ) -> DesignPlacementVolume {
        var current = volume
        for _ in 0..<depenetrationIterations {
            guard let (wall, depth) = deepestWall(current, walls: walls), depth > 0 else { break }
            let expandedWall = expanded(wall, for: current)
            var side = simd_dot(current.center - expandedWall.center, wall.normal)
            if abs(side) < 1e-5 { side = 1 }
            let direction = wall.normal * (side > 0 ? 1 : -1)
            let travel = depth + depenetrationClearanceMeters
            current = DesignPlacementVolume(
                basePosition: current.basePosition + direction * travel,
                yaw: current.yaw,
                dimensions: current.dimensions
            )
        }
        return current
    }

    // MARK: - Private

    private static func startIntersectsOrPathCrosses(
        from start: DesignPlacementVolume,
        to candidate: DesignPlacementVolume,
        wall: DesignWallPlane
    ) -> Bool {
        // Crossing only applies when the start pose is clear of this slab.
        guard penetrationDepth(start, wall: wall) <= 0 else { return false }

        let startDistance = centreSignedDistance(start, wall: wall)
        let startSide: Float = startDistance >= 0 ? 1 : -1
        let candidateDistance = centreSignedDistance(candidate, wall: wall)
        let candidateIntersects = penetrationDepth(candidate, wall: wall) > 0
        let switchedSide = startSide * candidateDistance < 0

        guard candidateIntersects || switchedSide else { return false }
        return xzPathHitsWall(from: start, to: candidate, wall: wall)
    }

    private static func xzPathHitsWall(
        from start: DesignPlacementVolume,
        to candidate: DesignPlacementVolume,
        wall: DesignWallPlane
    ) -> Bool {
        let downToY = min(
            start.basePosition.y,
            candidate.basePosition.y
        ) - DesignWallPlane.downwardMarginMeters
        let expandedWall = expanded(wall, downToY: downToY)
        let n2 = xz(wall.normal)
        let u2 = xz(wall.tangentU)
        guard simd_length_squared(n2) > 1e-10, simd_length_squared(u2) > 1e-10 else { return false }
        let nDir = simd_normalize(n2)
        let uDir = simd_normalize(u2)
        let radius = max(xzRadius(start, along: nDir), xzRadius(candidate, along: nDir))
        let halfBand = expandedWall.halfThickness + radius
        let startP = SIMD2<Float>(start.basePosition.x, start.basePosition.z)
        let endP = SIMD2<Float>(candidate.basePosition.x, candidate.basePosition.z)
        let origin = SIMD2<Float>(expandedWall.center.x, expandedWall.center.z)
        let startN = simd_dot(startP - origin, nDir)
        let endN = simd_dot(endP - origin, nDir)

        // Segment vs infinite thick line; then reject if the hit is past the wall ends.
        if startN * endN > 0, abs(startN) > halfBand, abs(endN) > halfBand {
            return false
        }
        let span = endN - startN
        let t: Float
        if abs(span) < 1e-8 {
            t = 0.5
        } else if startN * endN <= 0 {
            t = min(1, max(0, -startN / span))
        } else {
            // Both on one side but entering the band: clamp to the nearer edge.
            t = abs(startN) <= abs(endN) ? 0 : 1
        }
        let hit = startP + (endP - startP) * t
        let alongU = abs(simd_dot(hit - origin, uDir))
        let radiusU = max(xzRadius(start, along: uDir), xzRadius(candidate, along: uDir))
        return alongU <= expandedWall.halfWidth + radiusU
    }

    private static func separatedInXZ(obb: DesignOBB, wall: ExpandedWall) -> Bool {
        let n2 = xz(wall.normal)
        let u2 = xz(wall.tangentU)
        guard simd_length_squared(n2) > 1e-10, simd_length_squared(u2) > 1e-10 else { return true }
        let nDir = simd_normalize(n2)
        let uDir = simd_normalize(u2)
        let axisX = xz(obb.axisX)
        let axisZ = xz(obb.axisZ)
        let hx = obb.halfExtents.x
        let hz = obb.halfExtents.z
        let delta = SIMD2<Float>(obb.center.x - wall.center.x, obb.center.z - wall.center.z)

        func radius(_ axis: SIMD2<Float>) -> Float {
            let dir = simd_length_squared(axis) > 1e-10 ? simd_normalize(axis) : axis
            return abs(simd_dot(axisX, dir)) * hx + abs(simd_dot(axisZ, dir)) * hz
        }

        if abs(simd_dot(delta, nDir)) >= radius(nDir) + wall.halfThickness { return true }
        if abs(simd_dot(delta, uDir)) >= radius(uDir) + wall.halfWidth { return true }
        if simd_length_squared(axisX) > 1e-10 {
            let dir = simd_normalize(axisX)
            let wallR = abs(simd_dot(uDir, dir)) * wall.halfWidth + abs(simd_dot(nDir, dir)) * wall.halfThickness
            if abs(simd_dot(delta, dir)) >= radius(dir) + wallR { return true }
        }
        if simd_length_squared(axisZ) > 1e-10 {
            let dir = simd_normalize(axisZ)
            let wallR = abs(simd_dot(uDir, dir)) * wall.halfWidth + abs(simd_dot(nDir, dir)) * wall.halfThickness
            if abs(simd_dot(delta, dir)) >= radius(dir) + wallR { return true }
        }
        return false
    }

    private static func deepestWall(
        _ volume: DesignPlacementVolume,
        walls: [DesignWallPlane]
    ) -> (DesignWallPlane, Float)? {
        var best: (DesignWallPlane, Float)?
        for wall in walls {
            let depth = penetrationDepth(volume, wall: wall)
            if depth > 0, depth > (best?.1 ?? 0) {
                best = (wall, depth)
            }
        }
        return best
    }

    private static func xz(_ v: SIMD3<Float>) -> SIMD2<Float> {
        SIMD2<Float>(v.x, v.z)
    }

    private static func xzRadius(_ volume: DesignPlacementVolume, along direction: SIMD2<Float>) -> Float {
        let dir = simd_length_squared(direction) > 1e-10 ? simd_normalize(direction) : direction
        let axisX = xz(volume.axisX)
        let axisZ = xz(volume.axisZ)
        return abs(simd_dot(axisX, dir)) * volume.halfWidth + abs(simd_dot(axisZ, dir)) * volume.halfDepth
    }
}
