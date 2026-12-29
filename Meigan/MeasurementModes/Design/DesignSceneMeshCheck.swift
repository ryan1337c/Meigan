//
//  DesignSceneMeshCheck.swift
//  Meigan
//
//  Decides whether scanned triangles block one Design Item. Takes plain triangles rather than
//  AR anchors, so tests can build a scanned room.
//
//  The surface an item stands on is uneven, so the item is checked slightly raised. That also
//  raises its top, so a hit only counts if the item where it really is touches something too.
//  Bumps in that surface don't count as "something" if the raised item clears them.
//

import Foundation
import simd

struct DesignSceneMeshCheck {
    private typealias Bounds = (min: SIMD3<Float>, max: SIMD3<Float>)
    private typealias Hit = (meshIndex: Int, point: SIMD3<Float>)

    private static let wallMeshExclusionMeters: Float = 0.03
    /// Nearly horizontal triangles up to this far above the support may be bumps in it.
    private static let highestBumpMeters = 2 * DesignPlacementVolume.supportingSurfaceMarginMeters

    /// Item volume with the supporting-surface margin cleared, by raising it unless it is an upright box.
    private let clearedVolume: DesignCollisionVolume
    /// The item where it really is, or `nil` if `clearedVolume` doesn't reach above it.
    private let actualVolume: DesignCollisionVolume?
    /// Holds everything that can block the item, for skipping meshes that are nowhere near.
    let bounds: (min: SIMD3<Float>, max: SIMD3<Float>)
    private let supportY: Float
    private let excludedWalls: [DesignWallPlane]
    private let occupied: DesignOccupiedPrisms

    /// `nil` if the item is too low to tell apart from the surface it stands on.
    /// - Parameter excludedWalls: Walls that already split the preview; their triangles are ignored.
    init?(volume: DesignPlacementVolume, excludedWalls: [DesignWallPlane] = [], placedItems: [DesignItem] = []) {
        guard let clearedVolume = volume.trimmedCollisionVolume() else { return nil }
        self.clearedVolume = clearedVolume
        let isTrimmedFromBelow = volume.isUpright && volume.shape.collidesAsOrientedBox
        actualVolume = isTrimmedFromBelow ? nil : volume.shape.collisionVolume(at: volume.pose)
        var bounds = clearedVolume.worldAABB
        if let actual = actualVolume?.worldAABB {
            bounds = (simd_min(bounds.min, actual.min), simd_max(bounds.max, actual.max))
        }
        self.bounds = bounds
        supportY = volume.lowestY
        self.excludedWalls = excludedWalls
        occupied = DesignOccupiedPrisms(items: placedItems)
    }

    /// Centre of the first triangle found blocking the item, and the index of its mesh.
    func firstHit(in meshes: [DesignMeshTriangles]) -> (meshIndex: Int, point: SIMD3<Float>)? {
        let raisedHit = firstTriangle(touching: clearedVolume, in: meshes)
        guard raisedHit != nil, let actualVolume else { return raisedHit }
        guard let hit = firstTriangle(touching: actualVolume, in: meshes) else { return nil }
        // Something low that also stops the raised item is an object, not a bump.
        if firstTriangle(touching: clearedVolume, in: meshes, where: isPossibleBump) != nil { return hit }
        return firstTriangle(touching: actualVolume, in: meshes) { !isPossibleBump($0, $1, $2) }
    }

    private func firstTriangle(
        touching volume: DesignCollisionVolume,
        in meshes: [DesignMeshTriangles],
        where isIncluded: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>) -> Bool = { _, _, _ in true }
    ) -> Hit? {
        // Each volume's own bounds: an item lower than the margin lies wholly below its raised copy.
        let bounds = volume.worldAABB
        for (index, mesh) in meshes.enumerated() {
            var point: SIMD3<Float>?
            let isHit = mesh.containsTriangle(overlappingMin: bounds.min, max: bounds.max) { v0, v1, v2 in
                guard isObstacle(v0, v1, v2, within: bounds), isIncluded(v0, v1, v2),
                      DesignCollisionGeometry.volumeIntersectsTriangle(volume, v0, v1, v2)
                else { return false }
                point = (v0 + v1 + v2) / 3
                return true
            }
            if isHit, let point { return (index, point) }
        }
        return nil
    }

    private func isPossibleBump(_ v0: SIMD3<Float>, _ v1: SIMD3<Float>, _ v2: SIMD3<Float>) -> Bool {
        isNearlyHorizontal(v0, v1, v2, upTo: supportY + Self.highestBumpMeters)
    }

    /// True for a floor-like triangle that lies wholly at or below `height`.
    private func isNearlyHorizontal(
        _ v0: SIMD3<Float>, _ v1: SIMD3<Float>, _ v2: SIMD3<Float>, upTo height: Float
    ) -> Bool {
        guard max(v0.y, max(v1.y, v2.y)) <= height else { return false }
        let normal = simd_cross(v1 - v0, v2 - v0)
        let length = simd_length(normal)
        return length > 1e-8 && abs(normal.y / length) >= DesignItem.minHorizontalNormalY
    }

    /// False for the surface the item stands on, and for scan data that something else covers.
    private func isObstacle(
        _ v0: SIMD3<Float>, _ v1: SIMD3<Float>, _ v2: SIMD3<Float>, within bounds: Bounds
    ) -> Bool {
        // Ignore only nearly-horizontal floor/table triangles within 1.5 cm of the support.
        // Vertical baseboard or wall triangles in that band still count.
        let supportingCutoffY = supportY + DesignPlacementVolume.supportingSurfaceMarginMeters
        if isNearlyHorizontal(v0, v1, v2, upTo: supportingCutoffY) { return false }

        // Fast AABB rejection before SAT.
        if max(v0.y, max(v1.y, v2.y)) < bounds.min.y || min(v0.y, min(v1.y, v2.y)) > bounds.max.y { return false }
        if max(v0.x, max(v1.x, v2.x)) < bounds.min.x || min(v0.x, min(v1.x, v2.x)) > bounds.max.x { return false }
        if max(v0.z, max(v1.z, v2.z)) < bounds.min.z || min(v0.z, min(v1.z, v2.z)) > bounds.max.z { return false }

        // Leftover scan noise under or inside a placed obstacle item; the item test covers that space.
        if !occupied.isEmpty, occupied.contains((v0 + v1 + v2) / 3) { return false }

        // When wall planes already split the preview, ignore only triangles on those wall surfaces (±3 cm within bounds).
        if !excludedWalls.isEmpty {
            let tol = Self.wallMeshExclusionMeters
            let belongsToExcludedWall = excludedWalls.contains { wall in
                Self.vertexLiesOnWallSurface(v0, wall: wall, tolerance: tol)
                    && Self.vertexLiesOnWallSurface(v1, wall: wall, tolerance: tol)
                    && Self.vertexLiesOnWallSurface(v2, wall: wall, tolerance: tol)
            }
            if belongsToExcludedWall { return false }
        }

        return true
    }

    private static func vertexLiesOnWallSurface(
        _ point: SIMD3<Float>,
        wall: DesignWallPlane,
        tolerance: Float
    ) -> Bool {
        guard abs(wall.signedDistance(to: point)) <= tolerance else { return false }
        let rel = point - wall.center
        return abs(simd_dot(rel, wall.tangentU)) <= (wall.halfWidth + tolerance)
            && abs(simd_dot(rel, wall.tangentV)) <= (wall.halfHeight + tolerance)
    }
}
