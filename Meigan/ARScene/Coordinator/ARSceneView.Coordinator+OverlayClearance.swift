//
//  ARSceneView.Coordinator+OverlayClearance.swift
//  Meigan
//
//  Per-frame display-only update. In Design on LiDAR (scene-mesh occlusion on),
//  overlay geometry is nudged toward the camera so it clears the mesh. In Ruler,
//  Flatten, and Identify occlusion is off, so geometry sits on the measured points.
//

import RealityKit
import simd

extension ARSceneView.Coordinator {
    /// True in Design on a LiDAR device, where scene-mesh occlusion is kept on.
    var isMeshClearanceEnabled: Bool {
        OverlaySceneMeshClearance.isMeshClearanceEnabled(
            occlusionEnabled: ARSceneRenderPolicy.meshOcclusionEnabled(forModeRaw: appliedMeasurementModeRaw)
        )
    }

    /// Refreshes display poses for lines, points, and Flatten fills. Safe every frame;
    /// with clearance off it simply keeps them on the measured positions.
    func updateOverlaySceneMeshClearance(cameraWorld: SIMD3<Float>) {
        updateCommittedLineDisplay(cameraWorld: cameraWorld)
        updateVertexMarkerDisplay(cameraWorld: cameraWorld)
        currentMode.refreshFlattenFillDisplay(cameraWorld: cameraWorld)
    }

    func updateCommittedLineDisplay(cameraWorld: SIMD3<Float>) {
        guard let container = committedLinesContainer else { return }
        let segs = committedSegments.filter { $0.lengthMeters > 1e-5 }
        let beams = Array(container.children)
        guard beams.count == segs.count else { return }
        let clearance = isMeshClearanceEnabled
        for (beam, seg) in zip(beams, segs) {
            OverlaySceneMeshClearance.applySegment(
                start: seg.start,
                end: seg.end,
                to: beam,
                cameraWorld: cameraWorld,
                meshClearance: clearance
            )
        }
    }

    func updateVertexMarkerDisplay(cameraWorld: SIMD3<Float>) {
        guard let container = vertexMarkersContainer else { return }
        var positions: [SIMD3<Float>] = []
        for s in committedSegments {
            positions.append(s.start)
            positions.append(s.end)
        }
        if let draft = draftSegmentStart {
            positions.append(draft)
        }
        let deduped = Self.dedupeWorldPositions(positions, tolerance: 0.005)
        let markers = Array(container.children)
        guard markers.count == deduped.count else { return }
        let clearance = isMeshClearanceEnabled
        for (marker, measured) in zip(markers, deduped) {
            OverlaySceneMeshClearance.applyPoint(
                measured: measured,
                to: marker,
                cameraWorld: cameraWorld,
                meshClearance: clearance
            )
        }
    }
}
