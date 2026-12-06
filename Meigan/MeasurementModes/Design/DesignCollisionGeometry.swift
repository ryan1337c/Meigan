//
//  DesignCollisionGeometry.swift
//  Meigan
//
//  Pure nonisolated 3D collision math (OBB–OBB, OBB–triangle, OBB–bounded-wall)
//  and 2D footprint clipping for splitting a preview box along a vertical wall plane.
//

import Foundation
import simd

/// 2D footprint split of a Design Item's XZ rectangle along one or more vertical wall planes.
/// Vertices are in item-local XZ (`x = width`, `y = depth`).
nonisolated struct DesignFootprintSplit: Equatable, Sendable {
    let clearPolygon: [SIMD2<Float>]
    let blockedPolygons: [[SIMD2<Float>]]
}

nonisolated enum DesignCollisionGeometry {
    /// AABB–AABB overlap test.
    static func aabbsOverlap(
        minA: SIMD3<Float>, maxA: SIMD3<Float>,
        minB: SIMD3<Float>, maxB: SIMD3<Float>
    ) -> Bool {
        minA.x <= maxB.x && maxA.x >= minB.x &&
        minA.y <= maxB.y && maxA.y >= minB.y &&
        minA.z <= maxB.z && maxA.z >= minB.z
    }

    /// Exact 3D SAT overlap test for two OBBs in any orientation (15 axes).
    /// Touching faces count as separated so flush stacking and side-by-side placement are allowed.
    static func obbsOverlap(_ a: DesignOBB, _ b: DesignOBB) -> Bool {
        let delta = b.center - a.center
        let aAxes = [a.axisX, a.axisY, a.axisZ]
        let bAxes = [b.axisX, b.axisY, b.axisZ]

        func separated(on axis: SIMD3<Float>) -> Bool {
            abs(simd_dot(delta, axis)) >= a.projectedRadius(onto: axis) + b.projectedRadius(onto: axis)
        }

        for axis in aAxes + bAxes where separated(on: axis) {
            return false
        }
        // Edge–edge axes; near-parallel pairs are already covered by the face axes.
        for edgeA in aAxes {
            for edgeB in bAxes {
                let axis = simd_cross(edgeA, edgeB)
                guard simd_length_squared(axis) > 1e-6 else { continue }
                if separated(on: simd_normalize(axis)) { return false }
            }
        }
        return true
    }

    /// Exact 3D SAT intersection test between an OBB and a world-space triangle.
    static func obbIntersectsTriangle(
        _ obb: DesignOBB,
        _ v0World: SIMD3<Float>,
        _ v1World: SIMD3<Float>,
        _ v2World: SIMD3<Float>
    ) -> Bool {
        let v0 = obb.toLocal(v0World)
        let v1 = obb.toLocal(v1World)
        let v2 = obb.toLocal(v2World)
        let h = obb.halfExtents

        // 1. Three AABB face normals (X, Y, Z)
        if max(v0.x, max(v1.x, v2.x)) < -h.x || min(v0.x, min(v1.x, v2.x)) > h.x { return false }
        if max(v0.y, max(v1.y, v2.y)) < -h.y || min(v0.y, min(v1.y, v2.y)) > h.y { return false }
        if max(v0.z, max(v1.z, v2.z)) < -h.z || min(v0.z, min(v1.z, v2.z)) > h.z { return false }

        let e0 = v1 - v0
        let e1 = v2 - v1
        let e2 = v0 - v2

        // 2. Triangle plane normal
        let normal = simd_cross(e0, v2 - v0)
        if simd_length_squared(normal) > 1e-10 {
            let r = h.x * abs(normal.x) + h.y * abs(normal.y) + h.z * abs(normal.z)
            let d = simd_dot(normal, v0)
            if abs(d) > r { return false }
        }

        // 3. Nine edge cross-product axes: {X, Y, Z} × {e0, e1, e2}
        let edges = (e0, e1, e2)
        func separatedOnAxis(_ axis: SIMD3<Float>) -> Bool {
            if simd_length_squared(axis) < 1e-10 { return false }
            let p0 = simd_dot(v0, axis)
            let p1 = simd_dot(v1, axis)
            let p2 = simd_dot(v2, axis)
            let r = h.x * abs(axis.x) + h.y * abs(axis.y) + h.z * abs(axis.z)
            return min(p0, min(p1, p2)) > r || max(p0, max(p1, p2)) < -r
        }

        for e in [edges.0, edges.1, edges.2] {
            if separatedOnAxis(SIMD3<Float>(0, -e.z, e.y)) { return false } // X × e
            if separatedOnAxis(SIMD3<Float>(e.z, 0, -e.x)) { return false } // Y × e
            if separatedOnAxis(SIMD3<Float>(-e.y, e.x, 0)) { return false } // Z × e
        }

        return true
    }

    /// Tests whether a trimmed scene-collision OBB intersects a bounded vertical wall slab
    /// (thickened, and extended down to the bottom of the OBB).
    static func obbIntersectsWall(_ obb: DesignOBB, wall: DesignWallPlane) -> Bool {
        let extendDownToY = obb.worldAABB.min.y - DesignWallPlane.downwardMarginMeters
        return DesignWallCollision.obbIntersectsSlab(obb, wall: wall, extendDownToY: extendDownToY)
    }

    /// Tests whether a trimmed scene-collision volume intersects a bounded vertical wall slab.
    static func volumeIntersectsWall(_ volume: DesignCollisionVolume, wall: DesignWallPlane) -> Bool {
        let extendDownToY = volume.worldAABB.min.y - DesignWallPlane.downwardMarginMeters
        return DesignWallCollision.volumeIntersectsSlab(volume, wall: wall, extendDownToY: extendDownToY)
    }

    /// Exact intersection test between a shape collision volume and a world-space triangle.
    static func volumeIntersectsTriangle(
        _ volume: DesignCollisionVolume,
        _ v0: SIMD3<Float>,
        _ v1: SIMD3<Float>,
        _ v2: SIMD3<Float>
    ) -> Bool {
        switch volume {
        case .orientedBox(let box):
            return obbIntersectsTriangle(box, v0, v1, v2)
        case .compoundBoxes(let boxes):
            return boxes.contains { obbIntersectsTriangle($0, v0, v1, v2) }
        case .convexHull(let hull):
            return DesignConvexSAT.intersectsTriangle(hull, v0, v1, v2)
        case .compoundHulls(let hulls):
            return hulls.contains { DesignConvexSAT.intersectsTriangle($0, v0, v1, v2) }
        }
    }

    /// Overlap test for shape collision volumes. Box-vs-box goes straight to `obbsOverlap`;
    /// compound boxes and convex hulls run an AABB broad phase followed by 3D convex SAT.
    static func volumesOverlap(_ a: DesignCollisionVolume, _ b: DesignCollisionVolume) -> Bool {
        if case (.orientedBox(let boxA), .orientedBox(let boxB)) = (a, b) {
            return obbsOverlap(boxA, boxB)
        }
        let boundsA = a.worldAABB
        let boundsB = b.worldAABB
        guard aabbsOverlap(minA: boundsA.min, maxA: boundsA.max, minB: boundsB.min, maxB: boundsB.max) else {
            return false
        }
        let partsA = a.convexParts
        let partsB = b.convexParts
        let prunePairs = partsA.count > 1 || partsB.count > 1
        for partA in partsA {
            for partB in partsB {
                if prunePairs, !partBoundsOverlap(partA, partB) { continue }
                if DesignConvexSAT.overlaps(partA, partB) {
                    return true
                }
            }
        }
        return false
    }

    /// Per-part AABB rejection for compound volumes (e.g. the torus's 12 segment hulls).
    private static func partBoundsOverlap(_ a: DesignConvexHull, _ b: DesignConvexHull) -> Bool {
        let boundsA = a.worldAABB
        let boundsB = b.worldAABB
        return aabbsOverlap(minA: boundsA.min, maxA: boundsA.max, minB: boundsB.min, maxB: boundsB.max)
    }

    /// Deepest part-pair minimum SAT overlap between two collision volumes, or `0` if separated.
    static func volumeOverlapDepth(_ a: DesignCollisionVolume, _ b: DesignCollisionVolume) -> Float {
        let boundsA = a.worldAABB
        let boundsB = b.worldAABB
        guard aabbsOverlap(minA: boundsA.min, maxA: boundsA.max, minB: boundsB.min, maxB: boundsB.max) else {
            return 0
        }
        var deepest: Float = 0
        let partsA = a.convexParts
        let partsB = b.convexParts
        let prunePairs = partsA.count > 1 || partsB.count > 1
        for partA in partsA {
            for partB in partsB {
                if prunePairs, !partBoundsOverlap(partA, partB) { continue }
                if let depth = DesignConvexSAT.overlapDepth(partA, partB), depth > deepest {
                    deepest = depth
                }
            }
        }
        return deepest
    }

    /// Evaluates walls + placed items (pure, testable seam shared by both collision checkers).
    /// Returns:
    /// - `.valid` if no wall or placed item blocks the volume.
    /// - `.blockedByWalls(walls)` if one or more walls split the volume with both clear and blocked sides.
    /// - `.blockedWhole` if a placed item overlaps, or the whole volume is behind a wall.
    static func evaluateWallsAndPlacedItems(
        volume: DesignPlacementVolume,
        walls: [DesignWallPlane],
        placedItems: [DesignItem]
    ) -> DesignFitResult {
        // 1. Placed Design Items (bounding-OBB broad phase, then exact volume overlap with 0.5 mm skin)
        let candidateOBB = volume.obb
        for item in placedItems {
            let itemOBB = DesignPlacementVolume(item: item).obb
            guard obbsOverlap(candidateOBB, itemOBB) else { continue }
            if DesignPlacedItemOverlap.overlaps(volume, item) {
                return .blockedWhole
            }
        }

        // 2. Bounded vertical wall planes (respecting 1.5 cm supporting-surface margin).
        // Run the cheap OBB broad phase first so clear walls skip shape-level collision checks.
        guard !walls.isEmpty, let broadOBB = volume.trimmedForSceneCollision() else {
            return .valid
        }

        var hitWalls: [DesignWallPlane] = []
        if volume.shape.collidesAsOrientedBox {
            for wall in walls where obbIntersectsWall(broadOBB, wall: wall) {
                hitWalls.append(wall)
            }
        } else {
            var sceneVolume: DesignCollisionVolume?
            for wall in walls {
                guard obbIntersectsWall(broadOBB, wall: wall) else { continue }
                let exact = sceneVolume ?? volume.trimmedCollisionVolume()
                guard let exact else { return .valid }
                sceneVolume = exact
                if volumeIntersectsWall(exact, wall: wall) {
                    hitWalls.append(wall)
                }
            }
        }

        guard !hitWalls.isEmpty else { return .valid }

        // Split the footprint sequentially by every intersecting wall so corners color all
        // past-wall slices coral red while keeping the in-room portion sky blue.
        if let split = splitFootprint(volume: volume, byWalls: hitWalls) {
            let clearArea = polygonArea(split.clearPolygon)
            let blockedArea = split.blockedPolygons.reduce(Float(0)) { $0 + polygonArea($1) }
            if clearArea > 1e-6 && blockedArea > 1e-6 {
                return .blockedByWalls(hitWalls)
            }
            return blockedArea > clearArea ? .blockedWhole : .valid
        }

        return .blockedWhole
    }

    /// Splits a volume's local XZ footprint sequentially across one or more vertical wall planes
    /// into a clear polygon and disjoint blocked polygons.
    /// Tilted volumes have no flat footprint to split and return `nil` (treated as fully blocked).
    static func splitFootprint(
        volume: DesignPlacementVolume,
        byWalls walls: [DesignWallPlane]
    ) -> DesignFootprintSplit? {
        guard !walls.isEmpty, volume.isUpright else { return nil }

        let baseXZ = SIMD2<Float>(volume.basePosition.x, volume.basePosition.z)
        let axisX2 = SIMD2<Float>(volume.axisX.x, volume.axisX.z)
        let axisZ2 = SIMD2<Float>(volume.axisZ.x, volume.axisZ.z)
        var remainingClear = volume.shape.footprint(at: volume.pose).vertices.map { worldPoint in
            let rel = worldPoint - baseXZ
            return SIMD2<Float>(simd_dot(rel, axisX2), simd_dot(rel, axisZ2))
        }
        guard remainingClear.count >= 3 else { return nil }
        var blockedPolys: [[SIMD2<Float>]] = []

        for wall in walls {
            guard remainingClear.count >= 3 else { break }
            let nx = simd_dot(wall.normal, volume.axisX)
            let nz = simd_dot(wall.normal, volume.axisZ)
            let len = hypotf(nx, nz)
            guard len > 1e-5 else { continue }
            let n2 = SIMD2<Float>(nx / len, nz / len)
            let dBase = simd_dot(volume.basePosition - wall.center, wall.normal) / len

            let nextClear = clipPolygon(remainingClear, normal: n2, offset: dBase)
            let wallBlocked = clipPolygon(remainingClear, normal: -n2, offset: -dBase)
            if wallBlocked.count >= 3, polygonArea(wallBlocked) > 1e-6 {
                blockedPolys.append(wallBlocked)
            }
            remainingClear = nextClear
        }

        return DesignFootprintSplit(clearPolygon: remainingClear, blockedPolygons: blockedPolys)
    }

    /// Sutherland–Hodgman half-plane clip keeping points with `dot(normal, p) + offset >= 0`.
    static func clipPolygon(
        _ polygon: [SIMD2<Float>],
        normal: SIMD2<Float>,
        offset: Float
    ) -> [SIMD2<Float>] {
        guard !polygon.isEmpty else { return [] }
        var output: [SIMD2<Float>] = []
        output.reserveCapacity(polygon.count + 1)

        let eps: Float = 1e-6
        for i in 0..<polygon.count {
            let a = polygon[i]
            let b = polygon[(i + 1) % polygon.count]
            let da = simd_dot(normal, a) + offset
            let db = simd_dot(normal, b) + offset
            let aInside = da >= -eps
            let bInside = db >= -eps

            if aInside {
                output.append(a)
                if !bInside {
                    let denom = da - db
                    if abs(denom) > 1e-7 {
                        let t = min(max(da / denom, 0), 1)
                        output.append(a + (b - a) * t)
                    }
                }
            } else if bInside {
                let denom = da - db
                if abs(denom) > 1e-7 {
                    let t = min(max(da / denom, 0), 1)
                    output.append(a + (b - a) * t)
                }
            }
        }

        // Remove near-duplicate consecutive vertices
        var cleaned: [SIMD2<Float>] = []
        for p in output {
            if let last = cleaned.last, simd_distance(last, p) < 1e-5 { continue }
            cleaned.append(p)
        }
        if cleaned.count >= 2, simd_distance(cleaned[0], cleaned[cleaned.count - 1]) < 1e-5 {
            cleaned.removeLast()
        }
        return cleaned.count >= 3 ? cleaned : []
    }

    static func polygonArea(_ polygon: [SIMD2<Float>]) -> Float {
        guard polygon.count >= 3 else { return 0 }
        var sum: Float = 0
        for i in 0..<polygon.count {
            let a = polygon[i]
            let b = polygon[(i + 1) % polygon.count]
            sum += a.x * b.y - b.x * a.y
        }
        return abs(sum) * 0.5
    }
}
