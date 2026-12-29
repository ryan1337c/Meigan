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
    var joystickController: DesignJoystickController?
    var lastProcessedRotationEditToken = 0
    var appliedShape: DesignShape?
    var isKeypadOpen = false
    var isPanelExpanded = true
    var lastProcessedDeleteToken = 0
    var dismissKeypadToken = 0
    var collapsePanelToken = 0
    var editDimensionsBlocked = false
    var lastPreviewYaw: Float = 0
    var fitHysteresis = DesignFitHysteresis()
    var lastEvaluatedVolume: DesignPlacementVolume?
    var lastPublishedStatus = DesignSceneStatus()
    /// After a place, the ghost stays hidden until the reticle moves off this item.
    var previewSuppression: DesignPreviewSuppression?
    private var assemblyBoundsMemo = DesignAssemblyBoundsMemo()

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

    /// Overall bounds of the selected Design Assembly; `nil` for one item or no selection.
    func selectedAssemblyBounds() -> DesignAssemblyBounds? {
        guard let selection = selectionController.selection, selection.singleItemID == nil else { return nil }
        let parts = session.items.filter { selection.itemIDs.contains($0.id) }
        return assemblyBoundsMemo.bounds(of: parts, touchedItemID: selection.touchedItemID)
    }

    func selectedAssemblySummary() -> DesignAssemblySummary? {
        selectedAssemblyBounds().map {
            DesignAssemblySummary(partCount: selectionController.selectedItemIDs.count, bounds: $0)
        }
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
        setupDesignRotation()
        designCoordinatorState.manipulationHandler = DesignManipulationHandler(coordinator: self, arView: arView)
    }

    func setupDesignRotation() {
        designCoordinatorState.rotationController = DesignRotationController(coordinator: self)
        designCoordinatorState.joystickController = DesignJoystickController(coordinator: self)
    }

    func syncDesignInputFromSwiftUI(_ input: DesignSceneInput) {
        let state = designCoordinatorState
        state.isKeypadOpen = input.isKeypadOpen
        state.isPanelExpanded = input.isPanelExpanded
        state.renderer?.setPreviewHidden(input.isPreviewHidden)
        state.renderer?.setLabelUnit(input.unit)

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

        state.joystickController?.setDeflection(input.joystickDeflection)

        if let editingID = input.editingItemID,
           editingID == state.selectionController.selectedItemID {
            applyEditedShapeToSelectedItem(input.shape, itemID: editingID)
        } else {
            syncDesignShapeFromSwiftUI(input.shape)
        }
    }

    func handleDesignSceneTap(hitItemID: UUID?) {
        let state = designCoordinatorState
        let action = state.selectionController.resolveTap(
            hitItemID: hitItemID,
            isKeypadOpen: state.isKeypadOpen,
            isPanelExpanded: state.isPanelExpanded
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

        case .collapsePanel:
            state.collapsePanelToken += 1
            publishDesignSceneStatus(
                hasValidSurface: hasHorizontalDesignSurface,
                isValidPlacement: state.fitHysteresis.committedResult.isValid
            )

        case .select:
            if hapticFeedbackEnabled {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
            showNewDesignSelection()

        case .deselect:
            state.editDimensionsBlocked = false
            state.manipulationHandler?.cancelActiveManipulation()
            state.renderer?.setSelectedItems([], isBlockedTint: false)
            state.resetFitState()
            state.collapsePanelToken += 1
            UIAccessibility.post(notification: .announcement, argument: "Selection cleared")
            publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
        }
    }

    /// Holding an item selects the whole Design Assembly it belongs to.
    func handleDesignSceneHold(hitItemID: UUID) {
        let state = designCoordinatorState
        state.selectionController.selectAssembly(touching: hitItemID, in: state.session.items)
        if hapticFeedbackEnabled {
            MeasurementHaptics.medium()
        }
        showNewDesignSelection()
    }

    /// Highlights, announces and publishes the selection the controller just made.
    private func showNewDesignSelection() {
        let state = designCoordinatorState
        state.editDimensionsBlocked = false
        state.manipulationHandler?.cancelActiveManipulation()
        state.renderer?.hidePreview()
        hideReticleVisuals()
        state.renderer?.setSelectedItems(state.selectionController.selectedItemIDs, isBlockedTint: false)

        let unit = state.renderer?.labelUnit ?? .centimeters
        if let assembly = state.selectedAssemblySummary() {
            UIAccessibility.post(notification: .announcement, argument: assembly.announcement(unit: unit))
        } else if let item = state.selectionController.selectedItemID.flatMap(state.session.item(withID:)) {
            let label = DesignItemRenderer.accessibilityLabel(for: item.shape, unit: unit)
            UIAccessibility.post(notification: .announcement, argument: "Selected \(label)")
        }
        publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
    }

    private func applyEditedShapeToSelectedItem(_ shape: DesignShape?, itemID: UUID) {
        let state = designCoordinatorState
        guard let shape,
              let item = state.session.item(withID: itemID),
              shape.kind == item.shape.kind
        else {
            if state.editDimensionsBlocked {
                state.editDimensionsBlocked = false
                publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
            }
            return
        }

        guard shape != item.shape else {
            if state.editDimensionsBlocked {
                state.editDimensionsBlocked = false
                publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
            }
            return
        }

        // Resize about the same contact height so a tilted item stays resting on its support.
        let resized = item
            .with(shape: shape)
            .reoriented(to: item.orientation, contactY: item.lowestY)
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
                state.renderer?.updatePlacedItem(updated)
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

    func syncDesignShapeFromSwiftUI(_ shape: DesignShape?) {
        let changed = designCoordinatorState.appliedShape != shape
        designCoordinatorState.appliedShape = shape
        if shape == nil {
            designCoordinatorState.renderer?.hidePreview()
            designCoordinatorState.resetFitState()
            publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
        } else if changed {
            designCoordinatorState.resetFitState()
        }
    }

    func updateDesignPlacedBillboards(camWorld: SIMD3<Float>, camUp: SIMD3<Float>) {
        let state = designCoordinatorState
        state.renderer?.setAssemblyBounds(state.selectedAssemblyBounds())
        state.renderer?.updatePlacedBillboards(
            cameraWorld: camWorld,
            cameraUp: camUp
        )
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
            selectedItemShape: selectedItem?.shape,
            selectedItemDimensions: selectedItem?.shape.boundingDimensions,
            selectedItemRotation: selectedItem.map { DesignRotationDegrees(DesignOrientation.euler(of: $0.orientation)) },
            selectedAssembly: state.selectedAssemblySummary(),
            editDimensionsBlocked: state.editDimensionsBlocked,
            rotationBlocked: state.rotationController?.isShowingBlocked ?? false,
            dismissKeypadToken: state.dismissKeypadToken,
            collapsePanelToken: state.collapsePanelToken
        )
        guard next != state.lastPublishedStatus else { return }
        state.lastPublishedStatus = next
        DispatchQueue.main.async {
            self.designSceneStatus = next
        }
    }
}
