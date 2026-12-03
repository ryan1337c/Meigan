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
import UIKit
import simd

/// Groups Design Mode's coordinator-owned state so `ARSceneView.Coordinator` stays lean.
@MainActor
final class DesignCoordinatorState {
    let session = DesignSession()
    let selectionController = DesignSelectionController()
    let collisionChecker: any DesignCollisionChecker
    var renderer: DesignItemRenderer?
    var manipulationHandler: DesignManipulationHandler?
    var rotationController: DesignRotationController?
    var lastProcessedRotationEditToken = 0
    var appliedDimensions: DesignDimensions?
    var isKeypadOpen = false
    var lastProcessedDeleteToken = 0
    var dismissKeypadToken = 0
    var editDimensionsBlocked = false
    var lastPreviewYaw: Float = 0
    var fitHysteresis = DesignFitHysteresis()
    var lastEvaluatedVolume: DesignPlacementVolume?
    var lastPublishedStatus = DesignSceneStatus()
    /// After a place, the ghost stays hidden until the reticle moves off this item.
    var previewSuppression: DesignPreviewSuppression?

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
        designCoordinatorState.rotationController = DesignRotationController(coordinator: self)
        designCoordinatorState.manipulationHandler = DesignManipulationHandler(coordinator: self, arView: arView)
    }

    func syncDesignInputFromSwiftUI(_ input: DesignSceneInput) {
        let state = designCoordinatorState
        state.isKeypadOpen = input.isKeypadOpen
        state.renderer?.setPreviewHidden(input.isPreviewHidden)

        if input.deleteSelectedToken != state.lastProcessedDeleteToken {
            state.lastProcessedDeleteToken = input.deleteSelectedToken
            deleteSelectedDesignItem()
            return
        }

        if let edit = input.rotationEdit, edit.token != state.lastProcessedRotationEditToken {
            state.lastProcessedRotationEditToken = edit.token
            if edit.itemID == state.selectionController.selectedItemID {
                state.rotationController?.apply(edit)
            }
        }

        if let editingID = input.editingItemID,
           editingID == state.selectionController.selectedItemID {
            applyEditedDimensionsToSelectedItem(input.dimensions, itemID: editingID)
        } else {
            syncDesignDimensionsFromSwiftUI(input.dimensions)
        }
    }

    func handleDesignSceneTap(hitItemID: UUID?) {
        let state = designCoordinatorState
        let action = state.selectionController.resolveTap(
            hitItemID: hitItemID,
            isKeypadOpen: state.isKeypadOpen
        )

        switch action {
        case .none:
            return

        case .dismissKeypad:
            state.dismissKeypadToken += 1
            publishDesignSceneStatus(
                hasValidSurface: hasHorizontalDesignSurface,
                isValidPlacement: state.fitHysteresis.committedResult.isValid
            )

        case .select(let id):
            state.editDimensionsBlocked = false
            state.manipulationHandler?.cancelActiveManipulation()
            state.renderer?.hidePreview()
            ringEntity?.isEnabled = false
            state.renderer?.setSelectedItem(id: id, isBlockedTint: false)
            if hapticFeedbackEnabled {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
            if let item = state.session.item(withID: id) {
                let unit = MeasurementUnit.from(storage: measurementUnitRaw)
                let label = DesignItemRenderer.accessibilityLabel(for: item.shape.boundingDimensions, unit: unit)
                UIAccessibility.post(notification: .announcement, argument: "Selected \(label)")
            }
            publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)

        case .deselect:
            state.editDimensionsBlocked = false
            state.manipulationHandler?.cancelActiveManipulation()
            state.renderer?.setSelectedItem(id: nil, isBlockedTint: false)
            state.resetFitState()
            UIAccessibility.post(notification: .announcement, argument: "Selection cleared")
            publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
        }
    }

    private func applyEditedDimensionsToSelectedItem(_ dimensions: DesignDimensions?, itemID: UUID) {
        let state = designCoordinatorState
        guard let dimensions,
              let item = state.session.item(withID: itemID)
        else {
            if state.editDimensionsBlocked {
                state.editDimensionsBlocked = false
                publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
            }
            return
        }

        guard dimensions != item.shape.boundingDimensions else {
            if state.editDimensionsBlocked {
                state.editDimensionsBlocked = false
                publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
            }
            return
        }

        // Resize about the same contact height so a tilted item stays resting on its support.
        let resized = DesignItem(
            id: item.id,
            dimensions: dimensions,
            basePosition: item.basePosition,
            orientation: item.orientation,
            planeNormal: item.planeNormal
        ).reoriented(to: item.orientation, contactY: item.lowestY)
        let candidateVolume = DesignPlacementVolume(item: resized)
        let otherItems = state.session.items.filter { $0.id != itemID }
        let fits: Bool
        if let frame = arView?.session.currentFrame {
            let ct = frame.camera.transform
            let camPos = SIMD3<Float>(ct.columns.3.x, ct.columns.3.y, ct.columns.3.z)
            fits = state.collisionChecker.checkFit(
                volume: candidateVolume,
                in: frame,
                cameraPosition: camPos,
                placedItems: otherItems
            ).isValid
        } else {
            fits = DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                volume: candidateVolume,
                walls: [],
                placedItems: otherItems
            ).isValid
        }

        if fits {
            state.editDimensionsBlocked = false
            if let updated = state.session.update(resized) {
                let unit = MeasurementUnit.from(storage: measurementUnitRaw)
                state.renderer?.updatePlacedItem(updated, unit: unit)
            }
        } else {
            state.editDimensionsBlocked = true
        }

        publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
    }

    private func deleteSelectedDesignItem() {
        let state = designCoordinatorState
        guard let selectedID = state.selectionController.selectedItemID else { return }
        state.manipulationHandler?.cancelActiveManipulation()
        state.session.remove(id: selectedID)
        state.renderer?.removePlacedItem(id: selectedID)
        state.selectionController.clearSelection()
        state.editDimensionsBlocked = false
        state.resetFitState()
        UIAccessibility.post(notification: .announcement, argument: "Design item deleted")
        publishDesignSceneStatus(
            hasValidSurface: isDesignMode && hasHorizontalDesignSurface,
            isValidPlacement: true
        )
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
        let state = designCoordinatorState
        state.manipulationHandler?.cancelActiveManipulation()
        state.selectionController.clearSelection()
        state.editDimensionsBlocked = false
        state.session.clear()
        state.renderer?.clearAll()
        state.previewSuppression = nil
        state.resetFitState()
        publishDesignSceneStatus(
            hasValidSurface: isDesignMode && hasHorizontalDesignSurface,
            isValidPlacement: true
        )
    }

    func publishDesignSceneStatus(hasValidSurface: Bool, isValidPlacement: Bool) {
        let state = designCoordinatorState
        let selectedID = state.selectionController.selectedItemID
        let selectedItem = selectedID.flatMap { state.session.item(withID: $0) }
        let next = DesignSceneStatus(
            placedItemCount: state.session.count,
            hasValidSurface: hasValidSurface,
            isValidPlacement: isValidPlacement,
            isPreviewSuppressed: state.previewSuppression != nil,
            selectedItemID: selectedID,
            selectedItemDimensions: selectedItem?.shape.boundingDimensions,
            selectedItemRotation: selectedItem.map { DesignRotationDegrees(DesignOrientation.euler(of: $0.orientation)) },
            editDimensionsBlocked: state.editDimensionsBlocked,
            rotationBlocked: state.rotationController?.isShowingBlocked ?? false,
            dismissKeypadToken: state.dismissKeypadToken
        )
        guard next != state.lastPublishedStatus else { return }
        state.lastPublishedStatus = next
        DispatchQueue.main.async {
            self.designSceneStatus = next
        }
    }
}
