//
//  ARSceneView.Coordinator+RulerWarmup.swift
//  Meigan
//
//  Launch-time warm-up for the first Ruler placement: loads the label font, builds the pill and
//  sample text meshes, prepares haptics, and draws a sub-pixel line, dotted line, marker and label
//  for a moment so RealityKit compiles their pipelines behind the coaching overlay. Same idea as
//  `FlattenFillMaterial.prewarm`.
//

import ARKit
import RealityKit
import UIKit

extension ARSceneView.Coordinator {
    static let rulerWarmupDuration: TimeInterval = 0.6
    /// Whole warm-up group scale: ~2 mm for the 8 cm label, far below one pixel for the dots.
    private static let rulerWarmupScale: Float = 0.02

    func prewarmRulerPlacement(in arView: ARView) {
        // Defer one turn so the view appears first; the heavy text work then runs under the coaching overlay.
        DispatchQueue.main.async { [weak self, weak arView] in
            guard let self, let arView,
                  let dashMesh = self.lineDashSegmentMesh,
                  let markerMesh = self.markerSphereMesh
            else { return }

            MeasurementHaptics.prepare()
            let unit = MeasurementUnit.from(storage: self.measurementUnitRaw)
            let samples = [0.05, 0.5, 1.5].map {
                MeasurementUnit.formatDistanceForMesh3D(meters: Float($0), unit: unit)
            }
            MeasurementLabelCache.warm(sampleTexts: samples)

            let group = Entity()
            group.scale = SIMD3<Float>(repeating: Self.rulerWarmupScale)
            group.position = [0, 0, -0.5]

            let line = ModelEntity(mesh: dashMesh, materials: [MeasurementOverlayMaterials.committedLine])
            line.scale = SIMD3<Float>(1, 0.5, 1)
            let dotted = ModelEntity(mesh: dashMesh, materials: [MeasurementOverlayMaterials.dottedLine])
            dotted.scale = SIMD3<Float>(1, 0.5, 1)
            dotted.position = [0.1, 0, 0]
            let marker = ModelEntity(mesh: markerMesh, materials: [MeasurementOverlayMaterials.marker])
            marker.position = [-0.1, 0, 0]
            let label = Self.makeMeasurementLabelStack(displayText: samples[1])
            label.position = [0, 0.2, 0]
            for entity in [line, dotted, marker, label] { group.addChild(entity) }

            let anchor = AnchorEntity(.camera)
            anchor.addChild(group)
            arView.scene.addAnchor(anchor)
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.rulerWarmupDuration) { [weak anchor] in
                anchor?.removeFromParent()
            }
        }
    }
}
