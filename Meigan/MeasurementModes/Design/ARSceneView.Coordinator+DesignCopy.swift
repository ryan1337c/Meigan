//
//  ARSceneView.Coordinator+DesignCopy.swift
//  Meigan
//
//  Takes a copy of the selected Design Item or Design Assembly and hands it to the panel,
//  which previews it.
//

import Foundation
import UIKit

extension ARSceneView.Coordinator {
    func copyDesignSelection() {
        let state = designCoordinatorState
        // First, so a rotation that doesn't fit is undone before the poses are read.
        state.manipulationHandler?.cancelActiveManipulation()
        guard let selection = state.selectionController.selection else { return }
        let items = state.session.items.filter { selection.itemIDs.contains($0.id) }
        guard let template = DesignPlacementTemplate(copying: items, touchedItemID: selection.touchedItemID) else { return }

        let copied = DesignCopiedSelection(id: UUID(), template: template, assembly: state.selectedAssemblySummary())
        state.copiedSelection = copied
        state.selectionController.clearSelection()
        state.editDimensionsBlocked = false
        state.renderer?.setSelectedItems([], isBlockedTint: false)
        // The user asked to see the copy, even if the camera still points at a just-placed item.
        state.previewSuppression = nil
        state.resetFitState()

        UIAccessibility.post(notification: .announcement, argument: announcement(for: copied))
        publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
    }

    private func announcement(for copied: DesignCopiedSelection) -> String {
        let state = designCoordinatorState
        let unit = state.renderer?.labelUnit ?? .centimeters
        let parts = copied.template.parts
        let name = copied.assembly?.spokenDescription(unit: unit)
            ?? DesignItemRenderer.accessibilityLabel(for: parts[0].shape, unit: unit)
        let shortage = DesignSlotShortage(needed: parts.count, left: state.session.slotsLeft)
        return ["Copied \(name)", shortage?.message].compactMap { $0 }.joined(separator: ". ")
    }
}
