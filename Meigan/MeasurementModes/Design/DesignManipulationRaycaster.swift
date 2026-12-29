//
//  DesignManipulationRaycaster.swift
//  Meigan
//
//  Hit-testing, ray–plane helpers, and world-support gathering (AR plane footprints
//  and a LiDAR downward sample grid) for Design Mode gesture input.
//

import ARKit
import RealityKit
import UIKit
import simd

@MainActor
enum DesignManipulationRaycaster {
    /// Resolves a screen point to a placed Design Item id and its 3D world hit position
    /// by walking the RealityKit hit-test tree.
    static func placedItemHit(
        at point: CGPoint,
        in arView: ARView,
        renderer: DesignItemRenderer?
    ) -> (id: UUID, position: SIMD3<Float>)? {
        guard let renderer else { return nil }
        for hit in arView.hitTest(point) {
            if let id = renderer.placedItemID(for: hit.entity) {
                return (id: id, position: hit.position)
            }
        }
        return nil
    }

    /// Resolves a screen point to a placed Design Item id by walking the RealityKit hit-test tree.
    static func placedItemID(
        at point: CGPoint,
        in arView: ARView,
        renderer: DesignItemRenderer?
    ) -> UUID? {
        placedItemHit(at: point, in: arView, renderer: renderer)?.id
    }

    /// `true` if any of the recognizer's current touches hits `selectedID`.
    static func anyTouch(
        of recognizer: UIGestureRecognizer,
        in arView: ARView,
        hitsSelected selectedID: UUID,
        renderer: DesignItemRenderer?
    ) -> Bool {
        let touchCount = max(recognizer.numberOfTouches, 1)
        if recognizer.numberOfTouches == 0 {
            return placedItemID(at: recognizer.location(in: arView), in: arView, renderer: renderer) == selectedID
        }
        for index in 0..<touchCount {
            let point = recognizer.location(ofTouch: index, in: arView)
            if placedItemID(at: point, in: arView, renderer: renderer) == selectedID {
                return true
            }
        }
        return false
    }

    /// Intersects a screen ray with the horizontal plane `y = planeY`.
    static func intersection(
        at point: CGPoint,
        in arView: ARView,
        planeY: Float
    ) -> SIMD3<Float>? {
        guard let ray = arView.ray(through: point) else { return nil }
        return DesignManipulationSolver.rayPlaneIntersection(
            rayOrigin: ray.origin,
            rayDirection: ray.direction,
            planeY: planeY
        )
    }

    /// Horizontal `ARPlaneAnchor`s as snap candidates (footprint + plane equation).
    static func planeSnapCandidates(from anchors: [ARAnchor]) -> [DesignSurfaceSnapper.PlaneCandidate] {
        horizontalPlaneRecords(from: anchors).map(\.candidate)
    }

    /// Snaps a nearly-horizontal Design hit onto a containing tracked plane when in-band.
    static func snappedBasePosition(hit: SIMD3<Float>, anchors: [ARAnchor]) -> SIMD3<Float> {
        DesignSurfaceSnapper.snappedBasePosition(hit: hit, planes: planeSnapCandidates(from: anchors))
    }

    /// Horizontal `ARPlaneAnchor`s as bounded support surfaces, using boundary vertices
    /// when available and the plane extent rectangle otherwise.
    /// `heightY` is the plane-equation height at `reference` (the item footprint centre).
    static func horizontalPlaneSupports(
        from anchors: [ARAnchor],
        atXZ reference: SIMD2<Float>
    ) -> [DesignSupportSurface] {
        horizontalPlaneRecords(from: anchors).compactMap { record in
            let candidate = record.candidate
            guard let heightY = DesignSurfaceSnapper.planeHeightY(
                atXZ: reference,
                planePoint: candidate.pointOnPlane,
                normal: candidate.normal
            ) else { return nil }
            return DesignSupportSurface(
                id: .plane(record.id),
                heightY: heightY,
                normal: candidate.normal,
                footprint: candidate.footprint
            )
        }
    }

    /// Maximum perimeter vertices sampled for LiDAR downward mesh support probing, so
    /// every shape (box, cylinder, or arbitrary future polygon) executes O(1) raycasts per frame.
    nonisolated static let maxMeshSupportPerimeterSamples: Int = 8

    /// Returns the centroid plus up to `maxPerimeterSamples` evenly spaced perimeter vertices.
    nonisolated static func meshSupportSamplePoints(
        for footprint: DesignXZPolygon,
        maxPerimeterSamples: Int = maxMeshSupportPerimeterSamples
    ) -> [SIMD2<Float>] {
        let verts = footprint.vertices
        guard !verts.isEmpty else { return [] }
        var samples: [SIMD2<Float>] = []
        if verts.count <= maxPerimeterSamples {
            samples.reserveCapacity(verts.count + 1)
            samples.append(footprint.centroid)
            samples.append(contentsOf: verts)
            return samples
        }
        let count = max(maxPerimeterSamples, 1)
        samples.reserveCapacity(count + 1)
        samples.append(footprint.centroid)
        for i in 0..<count {
            let index = (i * verts.count) / count
            samples.append(verts[index])
        }
        return samples
    }

    /// Samples under every outline, sharing the perimeter samples between them.
    nonisolated static func meshSupportSamplePoints(for footprint: some DesignMovingFootprint) -> [SIMD2<Float>] {
        let outlines = footprint.outlines
        let perimeterSamples = maxMeshSupportPerimeterSamples / max(outlines.count, 1)
        guard perimeterSamples > 0 else { return outlines.map(\.centroid) }
        return outlines.flatMap { meshSupportSamplePoints(for: $0, maxPerimeterSamples: perimeterSamples) }
    }

    /// LiDAR downward samples (centre + bounded perimeter vertices of `footprint`) grouped
    /// into height bands. Hits (and finished bands) in the same-surface band of a tracked
    /// plane are omitted so the resolver cannot climb onto inflated floor mesh.
    static func meshSupports(
        in arView: ARView,
        under footprint: some DesignMovingFootprint,
        probeY: Float,
        ignoring planes: [DesignSurfaceSnapper.PlaneCandidate]
    ) -> [DesignSupportSurface] {
        guard ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) else { return [] }
        let samples = meshSupportSamplePoints(for: footprint)
        guard !samples.isEmpty else { return [] }

        // Rays start high enough to find a bed or table top when climbing, but take the first
        // upward-facing surface no higher than `maxClimb` above the current support. Ceilings,
        // undersides, and side walls above or between are skipped, so a drop off a support
        // finds the floor even when the origin is above a ceiling.
        let originOffset: Float = 2.0
        let maxClimb: Float = 1.5
        let rayLength: Float = 14
        var hitsByBand: [Int: [SIMD3<Float>]] = [:]

        for sample in samples {
            let origin = SIMD3<Float>(sample.x, probeY + originOffset, sample.y)
            let hits = arView.scene.raycast(
                origin: origin,
                direction: SIMD3<Float>(0, -1, 0),
                length: rayLength,
                query: .all,
                mask: .sceneUnderstanding
            )
            let firstSupport = hits
                .filter { $0.position.y <= probeY + maxClimb && DesignItem.isHorizontalUpwardSurface(normal: $0.normal) }
                .max { $0.position.y < $1.position.y }
            guard let hit = firstSupport else { continue }
            let hitXZ = SIMD2<Float>(hit.position.x, hit.position.z)
            if DesignSurfaceSnapper.matchingHeightY(hitY: hit.position.y, atXZ: hitXZ, planes: planes) != nil {
                continue
            }
            let band = quantizedBandMillimetres(hit.position.y)
            hitsByBand[band, default: []].append(hit.position)
        }

        let sampleCount = Float(samples.count)
        var supports: [DesignSupportSurface] = []
        for (band, hits) in hitsByBand {
            let fraction = Float(hits.count) / sampleCount
            guard fraction > 0 else { continue }
            let heightY = hits.reduce(Float(0)) { $0 + $1.y } / Float(hits.count)
            if DesignSurfaceSnapper.matchingHeightY(hitY: heightY, atXZ: footprint.centroid, planes: planes) != nil {
                continue
            }
            let points = hits.map { SIMD2<Float>($0.x, $0.z) }
            let hull = DesignPolygonGeometry.convexHull(points)
            supports.append(
                DesignSupportSurface(
                    id: .meshSurface(bandMillimetres: band),
                    heightY: heightY,
                    normal: SIMD3<Float>(0, 1, 0),
                    footprint: hull.count >= 3 ? DesignXZPolygon(vertices: hull) : nil,
                    coverageOverride: fraction
                )
            )
        }
        return supports
    }

    // MARK: - Private

    private struct HorizontalPlaneRecord {
        let id: UUID
        let candidate: DesignSurfaceSnapper.PlaneCandidate
    }

    private static func horizontalPlaneRecords(from anchors: [ARAnchor]) -> [HorizontalPlaneRecord] {
        var records: [HorizontalPlaneRecord] = []
        for anchor in anchors {
            guard let plane = anchor as? ARPlaneAnchor, plane.alignment == .horizontal else { continue }
            let transform = plane.transform
            let rawNormal = SIMD3<Float>(transform.columns.1.x, transform.columns.1.y, transform.columns.1.z)
            guard simd_length_squared(rawNormal) > 1e-6 else { continue }
            var normal = simd_normalize(rawNormal)
            if normal.y < 0 { normal = -normal }
            guard DesignItem.isHorizontalUpwardSurface(normal: normal) else { continue }
            guard let footprint = footprint(for: plane), footprint.vertices.count >= 3, footprint.area > 1e-4 else {
                continue
            }
            let localCenter = SIMD4<Float>(plane.center.x, plane.center.y, plane.center.z, 1)
            let worldCenter = transform * localCenter
            let pointOnPlane = SIMD3<Float>(worldCenter.x, worldCenter.y, worldCenter.z)
            records.append(
                HorizontalPlaneRecord(
                    id: plane.identifier,
                    candidate: DesignSurfaceSnapper.PlaneCandidate(
                        pointOnPlane: pointOnPlane,
                        normal: normal,
                        footprint: footprint
                    )
                )
            )
        }
        return records
    }

    private static func footprint(for plane: ARPlaneAnchor) -> DesignXZPolygon? {
        let transform = plane.transform
        // Swift overlay: `boundaryVertices` is `[simd_float3]` in the plane's local space.
        let boundary = plane.geometry.boundaryVertices
        if boundary.count >= 3 {
            var points: [SIMD2<Float>] = []
            points.reserveCapacity(boundary.count)
            for vertex in boundary {
                let world = transform * SIMD4<Float>(vertex.x, vertex.y, vertex.z, 1)
                points.append(SIMD2<Float>(world.x, world.z))
            }
            let hull = DesignPolygonGeometry.convexHull(points)
            if hull.count >= 3 { return DesignXZPolygon(vertices: hull) }
        }

        let extent = plane.planeExtent
        let halfWidth = extent.width * 0.5
        let halfDepth = extent.height * 0.5
        guard halfWidth > 1e-3, halfDepth > 1e-3 else { return nil }

        let rotation = simd_quatf(angle: extent.rotationOnYAxis, axis: SIMD3<Float>(0, 1, 0))
        let localU = simd_act(rotation, SIMD3<Float>(1, 0, 0))
        let localV = simd_act(rotation, SIMD3<Float>(0, 0, 1))
        let center = SIMD3<Float>(plane.center.x, plane.center.y, plane.center.z)
        let signs: [(Float, Float)] = [(1, 1), (-1, 1), (-1, -1), (1, -1)]
        var corners: [SIMD2<Float>] = []
        corners.reserveCapacity(4)
        for (signU, signV) in signs {
            let local = center + localU * halfWidth * signU + localV * halfDepth * signV
            let world = transform * SIMD4<Float>(local.x, local.y, local.z, 1)
            corners.append(SIMD2<Float>(world.x, world.z))
        }
        return DesignXZPolygon(vertices: corners)
    }

    private static func quantizedBandMillimetres(_ y: Float) -> Int {
        let millimetres = Int((y * 1000).rounded())
        return (millimetres / 20) * 20
    }
}
