//
//  ARSceneView.Coordinator+DesignCopy.swift
//  Meigan
//
//  Takes a copy of the selected Design Item and hands it to the panel, which previews it.
//

import Foundation
import UIKit

extension ARSceneView.Coordinator {
    func copySelectedDesignItem() {
        let state = designCoordinatorState
        // First, so a rotation that doesn't fit is undone before the pose is read.
        state.manipulationHandler?.cancelActiveManipulation()
        guard let item = state.selectionController.selectedItemID.flatMap(state.session.item(withID:)) else { return }

        state.copiedItem = DesignCopiedItem(id: UUID(), template: DesignPlacementTemplate(copying: item))
        state.selectionController.clearSelection()
        state.editDimensionsBlocked = false
        state.renderer?.setSelectedItems([], isBlockedTint: false)
        // The user asked to see the copy, even if the camera still points at a just-placed item.
        state.previewSuppression = nil
        state.resetFitState()

        let label = DesignItemRenderer.accessibilityLabel(for: item.shape, unit: state.renderer?.labelUnit ?? .centimeters)
        UIAccessibility.post(notification: .announcement, argument: "Copied \(label)")
        publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
    }
}
