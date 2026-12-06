//
//  DesignLabelStyle.swift
//  Meigan
//
//  Distance scale and billboard updates for Design-mode dimension labels on placed
//  items. Uses the same cached pill/text meshes as Ruler and Flatten, but a Design-only
//  scale so the labels are smaller and shrink as the camera moves away, down to a
//  readable floor. Shared `MeasurementLabelStyle` constants are left unchanged.
//

import Foundation
import RealityKit
import simd

enum DesignLabelStyle {
    /// Camera distance at which `nearScale` is applied. Same reference as `MeasurementLabelStyle`.
    static let referenceCameraDistanceMeters: Float = 0.65

    /// World scale at the reference distance.
    /// Previously Design used the shared fixed-screen scaler, which is 1.0 at 0.65 m.
    static let nearScale: Float = 0.58

    /// Floor, expressed as the world scale that would be used at the reference distance.
    /// The shared scaler kept a nearly constant on-screen size (world-scale cap 12) out to
    /// about 7.8 m, so far-away Design labels looked as large as near ones.
    static let minimumScale: Float = 0.34

    /// World scale grows with `distance^exponent`, so on-screen size shrinks gradually
    /// instead of staying constant. One `sqrt` per visible label; no mesh rebuild.
    static let distanceExponent: Float = 0.5

    /// World scale for a label `distanceMeters` from the camera.
    /// Close: on-screen size is capped at `nearScale`.
    /// Mid-range: constant world size is relaxed by `distanceExponent` so the label shrinks.
    /// Far: on-screen size is floored at `minimumScale`.
    static func uniformScale(distanceMeters distance: Float) -> Float {
        let ref = referenceCameraDistanceMeters
        let ratio = max(distance, 1e-4) / ref
        let scaled = nearScale * powf(ratio, distanceExponent)
        let screenFloor = minimumScale * ratio
        let screenCeiling = nearScale * ratio
        return min(max(scaled, screenFloor), screenCeiling)
    }

    static func uniformScale(cameraWorld: SIMD3<Float>, labelWorldPosition: SIMD3<Float>) -> Float {
        uniformScale(distanceMeters: simd_distance(cameraWorld, labelWorldPosition))
    }

    /// Positions, orients, and scales already-built label entities. No mesh work.
    static func updateBillboards(
        labels: [Entity],
        segments: [DesignEdgeSegment],
        cameraWorld: SIMD3<Float>,
        cameraUp: SIMD3<Float>
    ) {
        guard labels.count == segments.count else { return }
        for (labelRoot, segment) in zip(labels, segments) {
            let labelPos = ARSceneView.Coordinator.measurementLabelWorldPosition(
                segmentFrom: segment.start,
                segmentTo: segment.end,
                cameraWorld: cameraWorld,
                meshClearance: true
            )
            labelRoot.setPosition(labelPos, relativeTo: nil)
            let scale = uniformScale(cameraWorld: cameraWorld, labelWorldPosition: labelPos)
            labelRoot.scale = SIMD3<Float>(repeating: scale)
            labelRoot.setOrientation(
                ARSceneView.Coordinator.measurementLabelViewAlignedQuaternion(
                    labelPosition: labelPos,
                    segmentFrom: segment.start,
                    segmentTo: segment.end,
                    cameraWorld: cameraWorld,
                    cameraUpWorld: cameraUp
                ),
                relativeTo: nil
            )
        }
    }
}
