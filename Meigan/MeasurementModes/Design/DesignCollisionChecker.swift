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
    private static let wallMeshExclusionMeters: Float = 0.03

    /// Local bounds of one mesh anchor's geometry. ARKit replaces `ARMeshGeometry` on
    /// every anchor update, so holding the instance keys the cache to that exact update
    /// (and keeps its address from being reused by a later geometry).
    private struct CachedAnchorBounds {
        let geometry: ARMeshGeometry
        let localMin: SIMD3<Float>
        let localMax: SIMD3<Float>
    }

    private var anchorBoundsCache: [UUID: CachedAnchorBounds] = [:]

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

        guard let sceneVolume = volume.trimmedCollisionVolume() else {
            #if DEBUG
            DesignWallDiagnostics.endTrace(result: planeResult)
            #endif
            return planeResult
        }

        let volumeAABB = sceneVolume.worldAABB
        let supportingCutoffY = volume.lowestY + DesignPlacementVolume.supportingSurfaceMarginMeters
        let excludedWalls: [DesignWallPlane]
        if case .blockedByWalls(let walls) = planeResult {
            excludedWalls = walls
        } else {
            excludedWalls = []
        }

        var activeMeshIDs = Set<UUID>()
        for anchor in frame.anchors {
            guard let meshAnchor = anchor as? ARMeshAnchor else { continue }
            activeMeshIDs.insert(meshAnchor.identifier)

            guard anchorWorldBoundsOverlap(meshAnchor, targetMin: volumeAABB.min, targetMax: volumeAABB.max) else {
                continue
            }

            if meshAnchorIntersects(
                meshAnchor,
                volume: sceneVolume,
                volumeAABB: volumeAABB,
                supportingCutoffY: supportingCutoffY,
                excludedWalls: excludedWalls
            ) {
                #if DEBUG
                DesignWallDiagnostics.endTrace(result: .blockedWhole)
                #endif
                return .blockedWhole
            }
        }

        // Prune removed mesh anchors from the bounds cache.
        if anchorBoundsCache.count > activeMeshIDs.count {
            anchorBoundsCache = anchorBoundsCache.filter { activeMeshIDs.contains($0.key) }
        }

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
            let p = Self.readFloat3(from: basePtr, byteOffset: i * stride)
            lo = simd_min(lo, p)
            hi = simd_max(hi, p)
        }
        return CachedAnchorBounds(geometry: geometry, localMin: lo, localMax: hi)
    }

    @inline(__always)
    private static func readFloat3(from base: UnsafeRawPointer, byteOffset: Int) -> SIMD3<Float> {
        let x = base.loadUnaligned(fromByteOffset: byteOffset, as: Float.self)
        let y = base.loadUnaligned(fromByteOffset: byteOffset + 4, as: Float.self)
        let z = base.loadUnaligned(fromByteOffset: byteOffset + 8, as: Float.self)
        return SIMD3<Float>(x, y, z)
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

    private func meshAnchorIntersects(
        _ anchor: ARMeshAnchor,
        volume: DesignCollisionVolume,
        volumeAABB: (min: SIMD3<Float>, max: SIMD3<Float>),
        supportingCutoffY: Float,
        excludedWalls: [DesignWallPlane]
    ) -> Bool {
        let geometry = anchor.geometry
        let faces = geometry.faces
        let vertices = geometry.vertices
        guard faces.primitiveType == .triangle,
              faces.indexCountPerPrimitive == 3,
              faces.count > 0,
              vertices.count > 0
        else { return false }

        #if DEBUG
        DesignWallDiagnostics.noteMeshAnchorTested(triangleCount: faces.count)
        #endif

        let t = anchor.transform
        let vBase = vertices.buffer.contents().advanced(by: vertices.offset)
        let vStride = vertices.stride
        let vCount = vertices.count
        let fBase = faces.buffer.contents()
        let bytesPerIndex = faces.bytesPerIndex

        @inline(__always)
        func vertexWorld(_ index: Int) -> SIMD3<Float> {
            let local = Self.readFloat3(from: vBase, byteOffset: index * vStride)
            let w = t * SIMD4<Float>(local.x, local.y, local.z, 1)
            return SIMD3<Float>(w.x, w.y, w.z)
        }

        @inline(__always)
        func faceIndex(_ offset: Int) -> Int {
            if bytesPerIndex == 4 {
                return Int(fBase.loadUnaligned(fromByteOffset: offset * 4, as: UInt32.self))
            } else {
                return Int(fBase.loadUnaligned(fromByteOffset: offset * 2, as: UInt16.self))
            }
        }

        for face in 0..<faces.count {
            let base = face * 3
            let i0 = faceIndex(base)
            let i1 = faceIndex(base + 1)
            let i2 = faceIndex(base + 2)
            guard i0 < vCount, i1 < vCount, i2 < vCount else { continue }

            let v0 = vertexWorld(i0)
            let v1 = vertexWorld(i1)
            let v2 = vertexWorld(i2)

            // Ignore only nearly-horizontal floor/table triangles within 1.5 cm of the support.
            // Vertical baseboard or wall triangles in that band still count.
            let triMaxY = max(v0.y, max(v1.y, v2.y))
            if triMaxY <= supportingCutoffY {
                let edge0 = v1 - v0
                let edge1 = v2 - v0
                let triNormal = simd_cross(edge0, edge1)
                let triLen = simd_length(triNormal)
                if triLen > 1e-8, abs(triNormal.y / triLen) >= DesignItem.minHorizontalNormalY {
                    continue
                }
            }

            // Fast AABB rejection before SAT.
            if triMaxY < volumeAABB.min.y || min(v0.y, min(v1.y, v2.y)) > volumeAABB.max.y { continue }
            if max(v0.x, max(v1.x, v2.x)) < volumeAABB.min.x || min(v0.x, min(v1.x, v2.x)) > volumeAABB.max.x { continue }
            if max(v0.z, max(v1.z, v2.z)) < volumeAABB.min.z || min(v0.z, min(v1.z, v2.z)) > volumeAABB.max.z { continue }

            // When wall planes already split the preview, ignore only triangles on those wall surfaces (±3 cm within bounds).
            if !excludedWalls.isEmpty {
                let tol = Self.wallMeshExclusionMeters
                let belongsToExcludedWall = excludedWalls.contains { wall in
                    Self.vertexLiesOnWallSurface(v0, wall: wall, tolerance: tol)
                        && Self.vertexLiesOnWallSurface(v1, wall: wall, tolerance: tol)
                        && Self.vertexLiesOnWallSurface(v2, wall: wall, tolerance: tol)
                }
                if belongsToExcludedWall { continue }
            }

            if DesignCollisionGeometry.volumeIntersectsTriangle(volume, v0, v1, v2) {
                #if DEBUG
                DesignWallDiagnostics.noteMeshHit(id: anchor.identifier, point: (v0 + v1 + v2) / 3)
                #endif
                return true
            }
        }

        return false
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
