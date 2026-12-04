//
//  OverlaySceneMeshClearance.swift
//  Meigan
//
//  Shared display-only offset so measurement overlay geometry (lines, points,
//  Flatten fill, labels, crosshair, Design edges) sits just in front of a
//  LiDAR scene-reconstruction mesh. Stored / measured positions are never changed.
//  Non-LiDAR devices have no scene mesh, so the offset is zero.
//
//  ModelSortGroupComponent can draw after the depth pre-pass, but it is iOS 18+
//  (not 16.4) and would also punch overlays through real furniture. A small
//  camera-facing bias works on every supported OS and keeps fill, lines, and
//  points on the same display points.
//

import ARKit
import RealityKit
import simd

enum OverlaySceneMeshClearance {
    /// A few millimeters, plus a little with distance so depth precision at range still wins.
    static let baseMeters: Float = 0.004
    static let perMeter: Float = 0.002

    /// Extra toward-camera shift for a billboard that must sit in front of its line.
    /// Applied on every device (this is line-vs-label sorting, not a LiDAR concern).
    static let labelExtraMeters: Float = MeasurementLabelStyle.labelTowardCameraBiasMeters

    /// Camera-facing mesh clearance is only useful while scene-mesh occlusion is on
    /// (Design on a LiDAR device). With occlusion off, geometry sits on the measured point.
    static func isMeshClearanceEnabled(occlusionEnabled: Bool) -> Bool {
        occlusionEnabled && ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)
    }

    static func clearanceMeters(distance: Float, meshClearance: Bool) -> Float {
        guard isMeshClearanceEnabled(occlusionEnabled: meshClearance) else { return 0 }
        return baseMeters + perMeter * max(0, distance)
    }

    /// Display position for `measured`. `extraMeters` is added on all devices (labels).
    /// `meshClearance` should be true only in modes that keep mesh occlusion (Design).
    static func displayPosition(
        of measured: SIMD3<Float>,
        cameraWorld: SIMD3<Float>,
        meshClearance: Bool = false,
        extraMeters: Float = 0
    ) -> SIMD3<Float> {
        let toCamera = cameraWorld - measured
        let distance = simd_length(toCamera)
        let total = clearanceMeters(distance: distance, meshClearance: meshClearance) + extraMeters
        guard total > 0, distance > 1e-5 else { return measured }
        return measured + (toCamera / distance) * total
    }

    static func displayPoints(
        _ points: [SIMD3<Float>],
        cameraWorld: SIMD3<Float>,
        meshClearance: Bool
    ) -> [SIMD3<Float>] {
        points.map { displayPosition(of: $0, cameraWorld: cameraWorld, meshClearance: meshClearance) }
    }

    /// Places a Y-axis beam (the dashed-line mesh) between the *displayed* endpoints.
    static func applySegment(
        start: SIMD3<Float>,
        end: SIMD3<Float>,
        to entity: Entity,
        cameraWorld: SIMD3<Float>,
        meshClearance: Bool
    ) {
        let a = displayPosition(of: start, cameraWorld: cameraWorld, meshClearance: meshClearance)
        let b = displayPosition(of: end, cameraWorld: cameraWorld, meshClearance: meshClearance)
        let delta = b - a
        let len = simd_length(delta)
        guard len > 1e-5 else {
            entity.isEnabled = false
            return
        }
        entity.position = a + delta * 0.5
        entity.orientation = ARSceneView.Coordinator.quatAligningPositiveY(to: delta / len)
        entity.scale = SIMD3<Float>(entity.scale.x, len, entity.scale.z)
        entity.isEnabled = true
    }

    static func applyPoint(
        measured: SIMD3<Float>,
        to entity: Entity,
        cameraWorld: SIMD3<Float>,
        meshClearance: Bool
    ) {
        entity.position = displayPosition(of: measured, cameraWorld: cameraWorld, meshClearance: meshClearance)
    }

    /// Same world-space translation applied to every child, so a rigid wireframe stays together.
    static func uniformOffset(
        around measured: SIMD3<Float>,
        cameraWorld: SIMD3<Float>,
        meshClearance: Bool
    ) -> SIMD3<Float> {
        displayPosition(of: measured, cameraWorld: cameraWorld, meshClearance: meshClearance) - measured
    }
}


/// Measured Flatten-fill corners, used to rebuild the display mesh as the camera moves.
struct OverlayMeasuredPolygonComponent: Component, Equatable {
    var points: [SIMD3<Float>]
}
