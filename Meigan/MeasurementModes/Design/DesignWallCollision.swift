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
        expanded(wall, downToY: volume.lowestY - DesignWallPlane.downwardMarginMeters)
    }

    /// True when the OBB overlaps the wall's thickened, downward-extended slab.
    /// Tilted boxes use their world Y range and XZ shadow (conservative near the wall's top edge).
    static func obbIntersectsSlab(_ obb: DesignOBB, wall: DesignWallPlane, extendDownToY: Float) -> Bool {
        let expandedWall = expanded(wall, downToY: extendDownToY)
        let bounds = obb.worldAABB
        let itemMinY = bounds.min.y
        let itemMaxY = bounds.max.y
        if itemMaxY < expandedWall.minY || itemMinY > expandedWall.maxY { return false }
        return !separatedInXZ(obb: obb, wall: expandedWall)
    }

    /// True when a shape collision volume overlaps the wall's thickened, downward-extended slab.
    static func volumeIntersectsSlab(
        _ volume: DesignCollisionVolume,
        wall: DesignWallPlane,
        extendDownToY: Float
    ) -> Bool {
        switch volume {
        case .orientedBox(let box):
            return obbIntersectsSlab(box, wall: wall, extendDownToY: extendDownToY)
        case .compoundBoxes(let boxes):
            return boxes.contains { obbIntersectsSlab($0, wall: wall, extendDownToY: extendDownToY) }
        case .convexHull(let hull):
            return hullIntersectsSlab(hull, wall: wall, extendDownToY: extendDownToY)
        case .compoundHulls(let hulls):
            return hulls.contains { hullIntersectsSlab($0, wall: wall, extendDownToY: extendDownToY) }
        }
    }

    private static func hullIntersectsSlab(
        _ hull: DesignConvexHull,
        wall: DesignWallPlane,
        extendDownToY: Float
    ) -> Bool {
        let expandedWall = expanded(wall, downToY: extendDownToY)
        let bounds = hull.worldAABB
        if bounds.max.y < expandedWall.minY || bounds.min.y > expandedWall.maxY { return false }
        return !separatedInXZ(hull: hull, wall: expandedWall)
    }

    /// Signed distance from the volume centre to the wall mid-plane (positive = along `wall.normal`).
    static func centreSignedDistance(_ volume: DesignPlacementVolume, wall: DesignWallPlane) -> Float {
        let expandedWall = expanded(wall, for: volume)
        return simd_dot(volume.center - expandedWall.center, wall.normal)
    }

    /// Half-extent of the volume projected onto `normal`.
    static func projectedRadius(_ volume: DesignPlacementVolume, onto normal: SIMD3<Float>) -> Float {
        let interval = volume.shape.collisionVolume(at: volume.pose).projectedInterval(onto: normal)
        return (interval.max - interval.min) * 0.5
    }

    /// Depth of the volume inside this wall's bounded slab, or 0 if it does not overlap.
    static func penetrationDepth(_ volume: DesignPlacementVolume, wall: DesignWallPlane) -> Float {
        let downToY = volume.lowestY - DesignWallPlane.downwardMarginMeters
        guard obbIntersectsSlab(volume.obb, wall: wall, extendDownToY: downToY) else { return 0 }

        let expandedWall = expanded(wall, downToY: downToY)
        let collision = volume.shape.collisionVolume(at: volume.pose)
        let bounds = collision.worldAABB
        if bounds.max.y < expandedWall.minY || bounds.min.y > expandedWall.maxY { return 0 }

        let normalInterval = collision.projectedInterval(onto: wall.normal)
        let wallNormalProj = simd_dot(expandedWall.center, wall.normal)
        let exitPositive = (wallNormalProj + expandedWall.halfThickness) - normalInterval.min
        let exitNegative = normalInterval.max - (wallNormalProj - expandedWall.halfThickness)
        let overlapAlongNormal = min(exitPositive, exitNegative)
        guard overlapAlongNormal > 0 else { return 0 }

        let u2 = xz(wall.tangentU)
        guard simd_length_squared(u2) > 1e-10 else { return 0 }
        let uDir = simd_normalize(u2)
        let uDir3 = SIMD3<Float>(uDir.x, 0, uDir.y)
        let uInterval = collision.projectedInterval(onto: uDir3)
        let wallUProj = simd_dot(expandedWall.center, uDir3)
        guard uInterval.max > wallUProj - expandedWall.halfWidth,
              uInterval.min < wallUProj + expandedWall.halfWidth
        else { return 0 }
        return overlapAlongNormal
    }

    /// Depth inside each wall, then inside each placed item (0 when clear), in the order given.
    static func overlapDepths(
        volume: DesignPlacementVolume,
        walls: [DesignWallPlane],
        placedItems: [DesignItem]
    ) -> [Float] {
        walls.map { penetrationDepth(volume, wall: $0) }
            + placedItems.map { penetrationDepth(volume: volume, walls: [], placedItems: [$0]) }
    }

    /// Maximum wall-slab penetration plus a placed-item overlap term.
    static func penetrationDepth(
        volume: DesignPlacementVolume,
        walls: [DesignWallPlane],
        placedItems: [DesignItem]
    ) -> Float {
        var depth: Float = 0
        for wall in walls {
            depth = max(depth, penetrationDepth(volume, wall: wall))
        }
        let candidateOBB = volume.obb
        for item in placedItems {
            guard DesignCollisionGeometry.obbsOverlap(candidateOBB, DesignPlacementVolume(item: item).obb) else { continue }
            depth = max(depth, DesignPlacedItemOverlap.penetrationDepth(volume, item))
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

    /// Offset that pushes `volumes`, moving together, out of the wall slabs they overlap.
    /// The body leaves each wall on the side most of it is on.
    static func depenetrationOffset(
        of volumes: [DesignPlacementVolume],
        walls: [DesignWallPlane]
    ) -> SIMD3<Float> {
        var offset = SIMD3<Float>.zero
        for _ in 0..<depenetrationIterations {
            let current = volumes.map {
                DesignPlacementVolume(basePosition: $0.basePosition + offset, orientation: $0.orientation, shape: $0.shape)
            }
            guard let (wall, depth) = deepestWall(current, walls: walls), depth > 0 else { break }
            var side = current.reduce(Float(0)) { $0 + centreSignedDistance($1, wall: wall) } / Float(current.count)
            if abs(side) < 1e-5 { side = 1 }
            offset += wall.normal * ((side > 0 ? 1 : -1) * (depth + depenetrationClearanceMeters))
        }
        return offset
    }

    // MARK: - Private

    private static func startIntersectsOrPathCrosses(
        from start: DesignPlacementVolume,
        to candidate: DesignPlacementVolume,
        wall: DesignWallPlane
    ) -> Bool {
        let startDistance = simd_dot(start.center - wall.center, wall.normal)
        let startSide: Float = startDistance >= 0 ? 1 : -1
        let candidateDistance = simd_dot(candidate.center - wall.center, wall.normal)
        let switchedSide = startSide * candidateDistance < 0

        if !switchedSide {
            let maxBand = candidate.obb.projectedRadius(onto: wall.normal) + DesignWallPlane.slabThicknessMeters * 0.5
            guard abs(candidateDistance) < maxBand else { return false }
        }

        // Crossing only applies when the start pose is clear of this slab.
        guard penetrationDepth(start, wall: wall) <= 0 else { return false }

        let candidateIntersects = penetrationDepth(candidate, wall: wall) > 0
        guard candidateIntersects || switchedSide else { return false }
        return xzPathHitsWall(from: start, to: candidate, wall: wall)
    }

    private static func xzPathHitsWall(
        from start: DesignPlacementVolume,
        to candidate: DesignPlacementVolume,
        wall: DesignWallPlane
    ) -> Bool {
        let downToY = min(start.lowestY, candidate.lowestY) - DesignWallPlane.downwardMarginMeters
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

    /// 2D SAT between the box's XZ shadow and the wall slab's XZ rectangle. The shadow's
    /// edge normals are perpendicular to the box axes projected onto XZ.
    private static func separatedInXZ(obb: DesignOBB, wall: ExpandedWall) -> Bool {
        let n2 = xz(wall.normal)
        let u2 = xz(wall.tangentU)
        guard simd_length_squared(n2) > 1e-10, simd_length_squared(u2) > 1e-10 else { return true }
        let nDir = simd_normalize(n2)
        let uDir = simd_normalize(u2)
        let delta = SIMD2<Float>(obb.center.x - wall.center.x, obb.center.z - wall.center.z)

        func separated(along dir: SIMD2<Float>) -> Bool {
            let boxR = obb.projectedRadius(onto: SIMD3<Float>(dir.x, 0, dir.y))
            let wallR = abs(simd_dot(uDir, dir)) * wall.halfWidth + abs(simd_dot(nDir, dir)) * wall.halfThickness
            return abs(simd_dot(delta, dir)) >= boxR + wallR
        }

        if separated(along: nDir) || separated(along: uDir) { return true }
        for axis in [obb.axisX, obb.axisY, obb.axisZ] {
            let projected = xz(axis)
            guard simd_length_squared(projected) > 1e-8 else { continue }
            let edgeNormal = simd_normalize(SIMD2<Float>(-projected.y, projected.x))
            if separated(along: edgeNormal) { return true }
        }
        return false
    }

    /// 2D SAT between a convex hull's XZ shadow and the wall slab's XZ rectangle.
    /// For upright hulls, horizontal `faceNormals` already have precomputed intervals in
    /// `hull.local.faceIntervals`, avoiding vertex loops completely. Tilted hulls test the
    /// XZ projections of `hull.local.edgeDirections` directly without rebuilding a 2D hull.
    private static func separatedInXZ(hull: DesignConvexHull, wall: ExpandedWall) -> Bool {
        guard !hull.isEmpty else { return true }
        let n2 = xz(wall.normal)
        let u2 = xz(wall.tangentU)
        guard simd_length_squared(n2) > 1e-10, simd_length_squared(u2) > 1e-10 else { return true }
        let nDir = simd_normalize(n2)
        let uDir = simd_normalize(u2)
        let wallCenter2 = SIMD2<Float>(wall.center.x, wall.center.z)

        func separated(hullInterval: (min: Float, max: Float), along dir: SIMD2<Float>) -> Bool {
            let wallCenterProj = simd_dot(wallCenter2, dir)
            let wallR = abs(simd_dot(uDir, dir)) * wall.halfWidth + abs(simd_dot(nDir, dir)) * wall.halfThickness
            return hullInterval.max <= wallCenterProj - wallR || hullInterval.min >= wallCenterProj + wallR
        }

        func separated(along dir: SIMD2<Float>) -> Bool {
            separated(
                hullInterval: hull.projectedInterval(onto: SIMD3<Float>(dir.x, 0, dir.y)),
                along: dir
            )
        }

        if separated(along: nDir) || separated(along: uDir) { return true }

        let rot = hull.orientation
        let worldUp = simd_act(rot, SIMD3<Float>(0, 1, 0))
        if abs(worldUp.y) > 0.999 {
            let localNormals = hull.local.xzEdgeNormals
            let localIntervals = hull.local.xzEdgeIntervals
            let origin = hull.effectiveOrigin
            let scale = hull.scale
            for i in 0..<localNormals.count {
                let localN = localNormals[i]
                let worldN = simd_act(rot, SIMD3<Float>(localN.x, 0, localN.y))
                let dir = SIMD2<Float>(worldN.x, worldN.z)
                let shift = origin.x * dir.x + origin.z * dir.y
                let interval = localIntervals[i]
                if separated(hullInterval: (interval.x * scale + shift, interval.y * scale + shift), along: dir) {
                    return true
                }
            }
            return false
        }

        let edges = hull.local.edgeDirections
        for i in 0..<edges.count {
            let worldEdge = simd_act(rot, edges[i])
            let projected = SIMD2<Float>(worldEdge.x, worldEdge.z)
            let lenSq = simd_length_squared(projected)
            guard lenSq > 1e-8 else { continue }
            let invLen = 1 / sqrtf(lenSq)
            let edgeNormal = SIMD2<Float>(-projected.y * invLen, projected.x * invLen)
            if separated(along: edgeNormal) { return true }
        }
        return false
    }

    private static func deepestWall(
        _ volumes: [DesignPlacementVolume],
        walls: [DesignWallPlane]
    ) -> (DesignWallPlane, Float)? {
        var best: (DesignWallPlane, Float)?
        for wall in walls {
            let depth = volumes.reduce(Float(0)) { max($0, penetrationDepth($1, wall: wall)) }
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
        return projectedRadius(volume, onto: SIMD3<Float>(dir.x, 0, dir.y))
    }
}
