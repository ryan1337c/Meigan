//
//  ARSceneView.Coordinator+Design.swift
//  Meigan
//
//  Design Mode coordinator state and wiring kept in an extension so `ARSceneView.swift`
//  stays under the 500-line cap.
//

import ARKit
import Foundation
import RealityKit
import simd

/// Groups Design Mode's coordinator-owned state so `ARSceneView.Coordinator` stays lean.
@MainActor
final class DesignCoordinatorState {
    let session = DesignSession()
    let collisionChecker: any DesignCollisionChecker
    var renderer: DesignItemRenderer?
    var appliedDimensions: DesignDimensions?
    var lastPreviewYaw: Float = 0
    var fitHysteresis = DesignFitHysteresis()
    var lastEvaluatedVolume: DesignPlacementVolume?
    var lastPublishedStatus = DesignSceneStatus()

    init() {
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            self.collisionChecker = LiDARDesignCollisionChecker()
        } else {
            self.collisionChecker = PlaneDesignCollisionChecker()
        }
    }

    func resetFitState() {
        fitHysteresis.reset()
        lastEvaluatedVolume = nil
    }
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

    func syncDesignInputFromSwiftUI(_ input: DesignSceneInput) {
        designCoordinatorState.renderer?.setPreviewHidden(input.isPreviewHidden)
        syncDesignDimensionsFromSwiftUI(input.dimensions)
    }

    func syncDesignDimensionsFromSwiftUI(_ dimensions: DesignDimensions?) {
        let changed = designCoordinatorState.appliedDimensions != dimensions
        designCoordinatorState.appliedDimensions = dimensions
        if dimensions == nil {
            designCoordinatorState.renderer?.hidePreview()
            designCoordinatorState.resetFitState()
            publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
        } else if changed {
            designCoordinatorState.resetFitState()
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
        designCoordinatorState.resetFitState()
        publishDesignSceneStatus(hasValidSurface: false, isValidPlacement: true)
    }

    func clearDesignSessionAndVisuals() {
        designCoordinatorState.session.clear()
        designCoordinatorState.renderer?.clearAll()
        designCoordinatorState.resetFitState()
        publishDesignSceneStatus(
            hasValidSurface: isDesignMode && hasHorizontalDesignSurface,
            isValidPlacement: true
        )
    }

    func publishDesignSceneStatus(hasValidSurface: Bool, isValidPlacement: Bool) {
        let next = DesignSceneStatus(
            placedItemCount: designCoordinatorState.session.count,
            hasValidSurface: hasValidSurface,
            isValidPlacement: isValidPlacement
        )
        guard next != designCoordinatorState.lastPublishedStatus else { return }
        designCoordinatorState.lastPublishedStatus = next
        DispatchQueue.main.async {
            self.designSceneStatus = next
        }
    }
}
