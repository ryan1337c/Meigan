//
//  DesignCollisionChecker.swift
//  Meigan
//
//  Scene collision checkers for Design Mode:
//  - `PlaneDesignCollisionChecker`: vertical `ARPlaneAnchor`s + already-placed Design Items (all devices).
//  - `LiDARDesignCollisionChecker`: the scene-reconstruction mesh is the primary wall source
//    on LiDAR devices; vertical-plane slabs are the fallback where the mesh has holes.
//

import ARKit
import Foundation
import simd

/// Tests whether a candidate Design Item volume fits in the real AR scene and clear of placed items.
protocol DesignCollisionChecker: AnyObject {
    func checkFit(
        volume: DesignPlacementVolume,
        in frame: ARFrame,
        cameraPosition: SIMD3<Float>,
        placedItems: [DesignItem]
    ) -> DesignFitResult

    /// Same check as `checkFit(volume:in:...)`, but reuses pre-extracted `walls`.
    /// Pass `meshFrame: nil` to skip the LiDAR mesh test (cheap walls-and-items only).
    func checkFit(
        volume: DesignPlacementVolume,
        walls: [DesignWallPlane],
        placedItems: [DesignItem],
        meshFrame: ARFrame?,
        cameraPosition: SIMD3<Float>
    ) -> DesignFitResult
}

/// Plane-only collision checker used on non-LiDAR devices (and as the first pass on LiDAR devices).
final class PlaneDesignCollisionChecker: DesignCollisionChecker {
    func checkFit(
        volume: DesignPlacementVolume,
        in frame: ARFrame,
        cameraPosition: SIMD3<Float>,
        placedItems: [DesignItem]
    ) -> DesignFitResult {
        let walls = Self.extractVerticalWalls(from: frame.anchors, cameraPosition: cameraPosition)
        return checkFit(
            volume: volume,
            walls: walls,
            placedItems: placedItems,
            meshFrame: nil,
            cameraPosition: cameraPosition
        )
    }

    func checkFit(
        volume: DesignPlacementVolume,
        walls: [DesignWallPlane],
        placedItems: [DesignItem],
        meshFrame: ARFrame?,
        cameraPosition: SIMD3<Float>
    ) -> DesignFitResult {
        _ = meshFrame
        _ = cameraPosition
        #if DEBUG
        DesignWallDiagnostics.beginTrace(volume: volume, walls: walls, meshFrame: nil)
        #endif
        let result = DesignCollisionGeometry.evaluateWallsAndPlacedItems(
            volume: volume,
            walls: walls,
            placedItems: placedItems
        )
        #if DEBUG
        DesignWallDiagnostics.endTrace(result: result)
        #endif
        return result
    }

    static func extractVerticalWalls(
        from anchors: [ARAnchor],
        cameraPosition: SIMD3<Float>
    ) -> [DesignWallPlane] {
        var walls: [DesignWallPlane] = []
        for anchor in anchors {
            guard let plane = anchor as? ARPlaneAnchor, plane.alignment == .vertical else { continue }
            let extent = plane.planeExtent
            let halfW = extent.width * 0.5
            let halfH = extent.height * 0.5
            guard halfW > 1e-3, halfH > 1e-3 else { continue }

            let t = plane.transform
            let localCenter = SIMD4<Float>(plane.center.x, plane.center.y, plane.center.z, 1)
            let worldCenter4 = t * localCenter
            let worldCenter = SIMD3<Float>(worldCenter4.x, worldCenter4.y, worldCenter4.z)

            let rawNormal = SIMD3<Float>(t.columns.1.x, t.columns.1.y, t.columns.1.z)
            guard simd_length_squared(rawNormal) > 1e-6 else { continue }
            var normal = simd_normalize(rawNormal)
            if simd_dot(normal, cameraPosition - worldCenter) < 0 {
                normal = -normal
            }

            let rotY = simd_quatf(angle: extent.rotationOnYAxis, axis: SIMD3<Float>(0, 1, 0))
            let localU = simd_act(rotY, SIMD3<Float>(1, 0, 0))
            let localV = simd_act(rotY, SIMD3<Float>(0, 0, 1))
            let rawU4 = t * SIMD4<Float>(localU.x, localU.y, localU.z, 0)
            let rawV4 = t * SIMD4<Float>(localV.x, localV.y, localV.z, 0)
            let rawU = SIMD3<Float>(rawU4.x, rawU4.y, rawU4.z)
            let rawV = SIMD3<Float>(rawV4.x, rawV4.y, rawV4.z)
            guard simd_length_squared(rawU) > 1e-6, simd_length_squared(rawV) > 1e-6 else { continue }

            walls.append(DesignWallPlane(
                center: worldCenter,
                normal: normal,
                tangentU: simd_normalize(rawU),
                tangentV: simd_normalize(rawV),
                halfWidth: halfW,
                halfHeight: halfH
            ))
        }
        return walls
    }
}

/// LiDAR collision checker. The reconstruction mesh is authoritative: any overlapping
/// mesh triangle blocks the whole volume, whatever the planes say. Vertical-plane slabs
/// are the fallback where the mesh has holes, and they decide the preview's blue/red
/// split. The supporting surface (1.5 cm) is filtered out, and so are mesh triangles
/// on a wall that already splits the preview (3 cm), so the split stays.
final class LiDARDesignCollisionChecker: DesignCollisionChecker {
    /// Local bounds of one mesh anchor's geometry. ARKit replaces `ARMeshGeometry` on
    /// every anchor update, so holding the instance keys the cache to that exact update
    /// (and keeps its address from being reused by a later geometry).
    private struct CachedAnchorBounds {
        let geometry: ARMeshGeometry
        let localMin: SIMD3<Float>
        let localMax: SIMD3<Float>
    }

    private var anchorBoundsCache: [UUID: CachedAnchorBounds] = [:]
    private let triangleCache = DesignMeshTriangleCache()

    func checkFit(
        volume: DesignPlacementVolume,
        in frame: ARFrame,
        cameraPosition: SIMD3<Float>,
        placedItems: [DesignItem]
    ) -> DesignFitResult {
        let walls = PlaneDesignCollisionChecker.extractVerticalWalls(
            from: frame.anchors,
            cameraPosition: cameraPosition
        )
        return checkFit(
            volume: volume,
            walls: walls,
            placedItems: placedItems,
            meshFrame: frame,
            cameraPosition: cameraPosition
        )
    }

    func checkFit(
        volume: DesignPlacementVolume,
        walls: [DesignWallPlane],
        placedItems: [DesignItem],
        meshFrame: ARFrame?,
        cameraPosition: SIMD3<Float>
    ) -> DesignFitResult {
        _ = cameraPosition
        #if DEBUG
        DesignWallDiagnostics.beginTrace(volume: volume, walls: walls, meshFrame: meshFrame)
        #endif
        // Placed items and fully blocking walls end the check early; otherwise the mesh decides.
        let planeResult = DesignCollisionGeometry.evaluateWallsAndPlacedItems(
            volume: volume,
            walls: walls,
            placedItems: placedItems
        )
        if case .blockedWhole = planeResult {
            #if DEBUG
            DesignWallDiagnostics.endTrace(result: .blockedWhole)
            #endif
            return .blockedWhole
        }

        guard let frame = meshFrame else {
            #if DEBUG
            DesignWallDiagnostics.endTrace(result: planeResult)
            #endif
            return planeResult
        }

        let excludedWalls: [DesignWallPlane]
        if case .blockedByWalls(let walls) = planeResult {
            excludedWalls = walls
        } else {
            excludedWalls = []
        }
        guard let meshCheck = DesignSceneMeshCheck(
            volume: volume, excludedWalls: excludedWalls, placedItems: placedItems
        ) else {
            #if DEBUG
            DesignWallDiagnostics.endTrace(result: planeResult)
            #endif
            return planeResult
        }

        let meshAnchors = frame.anchors.compactMap { $0 as? ARMeshAnchor }
        let activeMeshIDs = Set(meshAnchors.map(\.identifier))
        var nearbyIDs: [UUID] = []
        var nearbyMeshes: [DesignMeshTriangles] = []
        for anchor in meshAnchors
        where anchorWorldBoundsOverlap(anchor, targetMin: meshCheck.bounds.min, targetMax: meshCheck.bounds.max) {
            guard let triangles = triangleCache.triangles(for: anchor) else { continue }
            #if DEBUG
            DesignWallDiagnostics.noteMeshAnchorTested(triangleCount: triangles.sourceFaceCount)
            #endif
            nearbyIDs.append(anchor.identifier)
            nearbyMeshes.append(triangles)
        }

        if let hit = meshCheck.firstHit(in: nearbyMeshes) {
            #if DEBUG
            DesignWallDiagnostics.noteMeshHit(id: nearbyIDs[hit.meshIndex], point: hit.point)
            DesignWallDiagnostics.endTrace(result: .blockedWhole)
            #endif
            return .blockedWhole
        }

        // Prune removed mesh anchors from the bounds cache.
        if anchorBoundsCache.count > activeMeshIDs.count {
            anchorBoundsCache = anchorBoundsCache.filter { activeMeshIDs.contains($0.key) }
        }
        triangleCache.prune(keeping: activeMeshIDs)

        // No mesh triangle overlaps: fall back to the vertical-plane verdict.
        #if DEBUG
        DesignWallDiagnostics.endTrace(result: planeResult)
        #endif
        return planeResult
    }

    private func anchorWorldBoundsOverlap(
        _ anchor: ARMeshAnchor,
        targetMin: SIMD3<Float>,
        targetMax: SIMD3<Float>
    ) -> Bool {
        let geometry = anchor.geometry
        let vertices = geometry.vertices
        guard vertices.count > 0 else { return false }

        let localBounds: CachedAnchorBounds
        if let cached = anchorBoundsCache[anchor.identifier], cached.geometry === geometry {
            localBounds = cached
        } else {
            let computed = computeLocalBounds(of: geometry)
            anchorBoundsCache[anchor.identifier] = computed
            localBounds = computed
        }

        let (worldMin, worldMax) = transformAABB(
            localMin: localBounds.localMin,
            localMax: localBounds.localMax,
            by: anchor.transform
        )
        return DesignCollisionGeometry.aabbsOverlap(
            minA: worldMin, maxA: worldMax,
            minB: targetMin, maxB: targetMax
        )
    }

    private func computeLocalBounds(of geometry: ARMeshGeometry) -> CachedAnchorBounds {
        let vertices = geometry.vertices
        let basePtr = vertices.buffer.contents().advanced(by: vertices.offset)
        let stride = vertices.stride
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)

        for i in 0..<vertices.count {
            let p = DesignMeshTriangles.readFloat3(from: basePtr, byteOffset: i * stride)
            lo = simd_min(lo, p)
            hi = simd_max(hi, p)
        }
        return CachedAnchorBounds(geometry: geometry, localMin: lo, localMax: hi)
    }

    private func transformAABB(
        localMin: SIMD3<Float>,
        localMax: SIMD3<Float>,
        by t: simd_float4x4
    ) -> (SIMD3<Float>, SIMD3<Float>) {
        let c = (localMin + localMax) * 0.5
        let e = (localMax - localMin) * 0.5
        let wc4 = t * SIMD4<Float>(c.x, c.y, c.z, 1)
        let wc = SIMD3<Float>(wc4.x, wc4.y, wc4.z)

        let col0 = SIMD3<Float>(abs(t.columns.0.x), abs(t.columns.0.y), abs(t.columns.0.z))
        let col1 = SIMD3<Float>(abs(t.columns.1.x), abs(t.columns.1.y), abs(t.columns.1.z))
        let col2 = SIMD3<Float>(abs(t.columns.2.x), abs(t.columns.2.y), abs(t.columns.2.z))
        let we = col0 * e.x + col1 * e.y + col2 * e.z

        return (wc - we, wc + we)
    }
}
