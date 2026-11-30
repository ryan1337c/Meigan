//
//  ARSceneView.Coordinator+Design.swift
//  Meigan
//
//  Design Mode coordinator state and wiring kept in an extension so `ARSceneView.swift`
//  stays under the 500-line cap.
//

import Foundation
import RealityKit
import simd

/// Groups Design Mode's coordinator-owned state so `ARSceneView.Coordinator` stays lean.
@MainActor
final class DesignCoordinatorState {
    let session = DesignSession()
    var renderer: DesignItemRenderer?
    var appliedDimensions: DesignDimensions?
    var lastPreviewYaw: Float = 0
    var lastPublishedStatus = DesignSceneStatus()
}

extension ARSceneView.Coordinator {
    var isDesignMode: Bool {
        appliedMeasurementModeRaw == ARFooterFeature.design.rawValue
    }

    var hasHorizontalDesignSurface: Bool {
        latestReticleSurfaceNormal.map(DesignItem.isHorizontalUpwardSurface(normal:)) ?? false
    }

    func setupDesignRenderer(in arView: ARView) {
        designCoordinatorState.renderer = DesignItemRenderer(in: arView)
    }

    func syncDesignDimensionsFromSwiftUI(_ dimensions: DesignDimensions?) {
        designCoordinatorState.appliedDimensions = dimensions
        if dimensions == nil {
            designCoordinatorState.renderer?.hidePreview()
        }
    }

    func updateDesignPlacedBillboards(camWorld: SIMD3<Float>, camUp: SIMD3<Float>) {
        designCoordinatorState.renderer?.updatePlacedBillboards(
            cameraWorld: camWorld,
            cameraUp: camUp
        )
    }

    func rebuildDesignItemLabels(unit: MeasurementUnit) {
        designCoordinatorState.renderer?.rebuildLabels(unit: unit)
    }

    func onRingHiddenForDesign() {
        designCoordinatorState.renderer?.hidePreview()
        publishDesignSceneStatus(hasValidSurface: false)
    }

    func clearDesignSessionAndVisuals() {
        designCoordinatorState.session.clear()
        designCoordinatorState.renderer?.clearAll()
        publishDesignSceneStatus(hasValidSurface: isDesignMode && hasHorizontalDesignSurface)
    }

    func publishDesignSceneStatus(hasValidSurface: Bool) {
        let next = DesignSceneStatus(
            placedItemCount: designCoordinatorState.session.count,
            hasValidSurface: hasValidSurface
        )
        guard next != designCoordinatorState.lastPublishedStatus else { return }
        designCoordinatorState.lastPublishedStatus = next
        DispatchQueue.main.async {
            self.designSceneStatus = next
        }
    }
}
