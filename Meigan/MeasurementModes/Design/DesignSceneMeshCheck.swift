//
//  DesignSceneMeshCheck.swift
//  Meigan
//
//  Decides whether scanned triangles block one Design Item. Takes plain triangles rather than
//  AR anchors, so tests can build a scanned room.
//
//  The surface an item stands on is uneven, so the item is checked slightly raised. That also
//  raises its top, so a hit only counts if the item where it really is touches something too.
//

import Foundation
import simd

struct DesignSceneMeshCheck {
    private static let wallMeshExclusionMeters: Float = 0.03

    /// Item volume with the supporting-surface margin cleared, by raising it unless it is an upright box.
    private let clearedVolume: DesignCollisionVolume
    /// The item where it really is, or `nil` if `clearedVolume` doesn't reach above it.
    private let actualVolume: DesignCollisionVolume?
    /// Holds everything that can block the item: from above the margin up to the item's real top.
    let bounds: (min: SIMD3<Float>, max: SIMD3<Float>)
    /// Nearly horizontal triangles up to this height are the surface the item stands on.
    private let supportingCutoffY: Float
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
        if let actualVolume { bounds.max.y = actualVolume.worldAABB.max.y }
        self.bounds = bounds
        supportingCutoffY = volume.lowestY + DesignPlacementVolume.supportingSurfaceMarginMeters
        self.excludedWalls = excludedWalls
        occupied = DesignOccupiedPrisms(items: placedItems)
    }

    /// Centre of the first triangle found blocking the item, and the index of its mesh.
    func firstHit(in meshes: [DesignMeshTriangles]) -> (meshIndex: Int, point: SIMD3<Float>)? {
        let hit = firstTriangle(touching: clearedVolume, in: meshes)
        guard hit != nil, let actualVolume else { return hit }
        return firstTriangle(touching: actualVolume, in: meshes)
    }

    private func firstTriangle(
        touching volume: DesignCollisionVolume,
        in meshes: [DesignMeshTriangles]
    ) -> (meshIndex: Int, point: SIMD3<Float>)? {
        for (index, mesh) in meshes.enumerated() {
            var point: SIMD3<Float>?
            let isHit = mesh.containsTriangle(overlappingMin: bounds.min, max: bounds.max) { v0, v1, v2 in
                guard isObstacle(v0, v1, v2),
                      DesignCollisionGeometry.volumeIntersectsTriangle(volume, v0, v1, v2)
                else { return false }
                point = (v0 + v1 + v2) / 3
                return true
            }
            if isHit, let point { return (index, point) }
        }
        return nil
    }

    /// False for the surface the item stands on, and for scan data that something else covers.
    private func isObstacle(_ v0: SIMD3<Float>, _ v1: SIMD3<Float>, _ v2: SIMD3<Float>) -> Bool {
        // Ignore only nearly-horizontal floor/table triangles within 1.5 cm of the support.
        // Vertical baseboard or wall triangles in that band still count.
        let triMaxY = max(v0.y, max(v1.y, v2.y))
        if triMaxY <= supportingCutoffY {
            let triNormal = simd_cross(v1 - v0, v2 - v0)
            let triLen = simd_length(triNormal)
            if triLen > 1e-8, abs(triNormal.y / triLen) >= DesignItem.minHorizontalNormalY {
                return false
            }
        }

        // Fast AABB rejection before SAT.
        if triMaxY < bounds.min.y || min(v0.y, min(v1.y, v2.y)) > bounds.max.y { return false }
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
