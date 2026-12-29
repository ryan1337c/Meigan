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
    var pinchController: DesignPinchController?
    var lastProcessedRotationEditToken = 0
    var ignoredRotationEditToken = 0
    /// What the preview shows and + places; `nil` while the panel's size is incomplete.
    var placementTemplate: DesignPlacementTemplate?
    var isKeypadOpen = false
    var isPanelExpanded = true
    var lastProcessedDeleteToken = 0
    var lastProcessedCopyToken = 0
    var lastProcessedAssemblyResizeToken = 0
    var copiedSelection: DesignCopiedSelection?
    var dismissKeypadToken = 0
    var collapsePanelToken = 0
    var editDimensionsBlocked = false
    /// Last panel size applied to the selected item, kept until the panel shows the item's real size.
    var handledResize: DesignHandledResize?
    var resizeSerial = 0
    /// Counts sizes set by a pinch, so panel input from before the latest one can be told apart.
    var sceneResizeSerial = 0
    var lastPreviewYaw: Float = 0
    var fitHysteresis = DesignFitHysteresis()
    var lastEvaluatedVolumes: [DesignPlacementVolume]?
    var lastPublishedStatus = DesignSceneStatus()
    /// After a place, the ghost stays hidden until the reticle moves off what was placed.
    var previewSuppression: DesignPreviewSuppression?
    private var assemblyBoundsMemo = DesignAssemblyBoundsMemo()
    private var assemblyResizeBlocksMemo = DesignAssemblyResizeBlocksMemo()

    init() {
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            self.collisionChecker = LiDARDesignCollisionChecker()
        } else {
            self.collisionChecker = PlaneDesignCollisionChecker()
        }
    }

    func resetFitState() {
        fitHysteresis.reset()
        lastEvaluatedVolumes = nil
    }

    /// Overall bounds of the selected Design Assembly; `nil` for one item or no selection.
    func selectedAssemblyBounds() -> DesignAssemblyBounds? {
        guard let selection = selectionController.selection, selection.singleItemID == nil else { return nil }
        let parts = session.items(withIDs: selection.itemIDs)
        return assemblyBoundsMemo.bounds(of: parts, touchedItemID: selection.touchedItemID)
    }

    func selectedAssemblySummary() -> DesignAssemblySummary? {
        guard let bounds = selectedAssemblyBounds() else { return nil }
        let itemIDs = selectionController.selectedItemIDs
        let parts = session.items(withIDs: itemIDs)
        guard let contacts = selectionController.assemblyContacts, let layout = selectionController.assemblyLayout else {
            return DesignAssemblySummary(itemIDs: itemIDs, bounds: bounds)
        }
        return DesignAssemblySummary(
            itemIDs: itemIDs,
            bounds: bounds,
            resizeBlocks: assemblyResizeBlocksMemo.blocks(of: parts, contacts: contacts, layout: layout)
        )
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
        setupDesignPinch()
        designCoordinatorState.manipulationHandler = DesignManipulationHandler(coordinator: self, arView: arView)
    }

    func setupDesignRotation() {
        designCoordinatorState.rotationController = DesignRotationController(coordinator: self)
        designCoordinatorState.joystickController = DesignJoystickController(coordinator: self)
    }

    func setupDesignPinch() {
        designCoordinatorState.pinchController = DesignPinchController(coordinator: self)
    }

    func syncDesignInputFromSwiftUI(_ input: DesignSceneInput) {
        let state = designCoordinatorState
        state.isKeypadOpen = input.isKeypadOpen
        state.isPanelExpanded = input.isPanelExpanded
        state.renderer?.setPreviewHidden(input.isPreviewHidden)
        state.renderer?.setLabelUnit(input.unit)

        if let request = input.deleteRequest, request.token != state.lastProcessedDeleteToken {
            state.lastProcessedDeleteToken = request.token
            deleteSelectedDesignItems(request)
            return
        }

        if input.copySelectedToken != state.lastProcessedCopyToken {
            state.lastProcessedCopyToken = input.copySelectedToken
            copyDesignSelection()
            return
        }

        if let edit = input.rotationEdit, edit.token != state.lastProcessedRotationEditToken {
            state.lastProcessedRotationEditToken = edit.token
            if state.manipulationHandler?.isDragging == true || state.pinchController?.isPinching == true {
                state.ignoredRotationEditToken = edit.token
                publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
            } else if edit.itemID == state.selectionController.selectedItemID {
                state.rotationController?.apply(edit)
            }
        }

        if let request = input.assemblyResize { applyAssemblyResize(request) }

        state.joystickController?.setDeflection(input.joystickDeflection)

        if let editingID = input.editingItemID,
           editingID == state.selectionController.selectedItemID {
            let isOutdated = input.shownSceneResizeSerial != state.sceneResizeSerial
            guard !isOutdated, state.pinchController?.isPinching != true else { return }
            applyEditedShapeToSelectedItem(input.shape, itemID: editingID)
        } else {
            syncPlacementTemplate(input.placementTemplate)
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

    /// Resizes the selected item to the panel's size, or as close to it as fits.
    private func applyEditedShapeToSelectedItem(_ shape: DesignShape?, itemID: UUID) {
        let state = designCoordinatorState
        guard let shape,
              let item = state.session.item(withID: itemID),
              shape.kind == item.shape.kind,
              shape != item.shape
        else {
            state.handledResize = nil
            if state.editDimensionsBlocked {
                state.editDimensionsBlocked = false
                publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
            }
            return
        }

        // SwiftUI resends the same input on every update; a request that stopped at contact is done.
        if let handled = state.handledResize, handled.itemID == itemID, handled.requestedShape == shape {
            return
        }

        let resized = DesignAssemblyGeometry.resize(item, to: shape, fit: currentDesignFit(excluding: [itemID]))
        if resized != item, let updated = state.session.update(resized) {
            state.renderer?.updatePlacedItem(updated)
        }
        // Steppers and sliders show the real size straight away, so only typed text can be too big.
        state.editDimensionsBlocked = state.isKeypadOpen && resized.shape != shape
        state.resizeSerial += 1
        state.handledResize = DesignHandledResize(itemID: itemID, requestedShape: shape, serial: state.resizeSerial)
        publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
    }

    /// Fit check against the scene as it is now, ignoring the items being changed.
    /// Without an AR frame only placed items count.
    func currentDesignFit(excluding changedIDs: Set<UUID>) -> DesignAssemblyFit {
        let obstacles = designCoordinatorState.session.items.filter { !changedIDs.contains($0.id) }
        let checker = designCoordinatorState.collisionChecker
        let frame = arView?.session.currentFrame
        let column = frame?.camera.transform.columns.3 ?? .zero
        let cameraPosition = SIMD3<Float>(column.x, column.y, column.z)
        let walls = frame.map {
            PlaneDesignCollisionChecker.extractVerticalWalls(from: $0.anchors, cameraPosition: cameraPosition)
        } ?? []

        return DesignAssemblyFit(
            isClear: { item in
                checker.checkFit(
                    volume: DesignPlacementVolume(item: item),
                    walls: walls,
                    placedItems: obstacles,
                    meshFrame: frame,
                    cameraPosition: cameraPosition
                ).isValid
            },
            overlapDepths: { item in
                DesignWallCollision.overlapDepths(
                    volume: DesignPlacementVolume(item: item),
                    walls: walls,
                    placedItems: obstacles
                )
            }
        )
    }

    private func deleteSelectedDesignItems(_ request: DesignDeleteRequest) {
        let state = designCoordinatorState
        // The selection may have changed after the panel sent this.
        guard state.selectionController.selectedItemIDs == request.itemIDs else { return }
        state.manipulationHandler?.cancelActiveManipulation()
        for itemID in request.itemIDs {
            state.session.remove(id: itemID)
            state.renderer?.removePlacedItem(id: itemID)
        }
        state.selectionController.clearSelection()
        state.editDimensionsBlocked = false
        state.resetFitState()
        announceDeletion(request.announcement)
        publishDesignSceneStatus(
            hasValidSurface: isDesignMode && hasHorizontalDesignSurface,
            isValidPlacement: true
        )
    }

    private func announceDeletion(_ text: String) {
        let announcement = NSMutableAttributedString(string: text)
        // The confirmation closes at the same moment, and moving focus would cut off normal speech.
        if #available(iOS 17.0, *) {
            announcement.addAttribute(
                .accessibilitySpeechAnnouncementPriority,
                value: UIAccessibilityPriority.high,
                range: NSRange(location: 0, length: announcement.length)
            )
        }
        UIAccessibility.post(notification: .announcement, argument: announcement)
    }

    private func syncPlacementTemplate(_ template: DesignPlacementTemplate?) {
        let changed = designCoordinatorState.placementTemplate != template
        designCoordinatorState.placementTemplate = template
        if template == nil {
            designCoordinatorState.renderer?.hidePreview()
            designCoordinatorState.resetFitState()
            publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
        } else if changed {
            designCoordinatorState.resetFitState()
        }
    }

    func updateDesignPlacedBillboards(camWorld: SIMD3<Float>, camUp: SIMD3<Float>) {
        let state = designCoordinatorState
        state.updateAssemblyLabels()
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
        state.copiedSelection = nil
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
        state.updateAssemblyLabels()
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
            handledResize: state.handledResize,
            handledAssemblyResizeToken: state.lastProcessedAssemblyResizeToken,
            copiedSelection: state.copiedSelection,
            sceneResizeSerial: state.sceneResizeSerial,
            ignoredRotationEditToken: state.ignoredRotationEditToken,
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
