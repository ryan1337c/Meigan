//
//  DesignModeState+Copy.swift
//  Meigan
//
//  Panel state for copying: when Copy is offered, and whether + places copies.
//

import Foundation
import simd

/// A copy taken from a placed Design Item, published to the panel to preview.
nonisolated struct DesignCopiedItem: Equatable, Sendable {
    /// Distinguishes copying the same item twice.
    let id: UUID
    let template: DesignPlacementTemplate
}

/// What the panel remembers while + places copies.
nonisolated struct DesignCopyMode: Equatable, Sendable {
    /// The size the user had for new items, given back when copying ends.
    let newItemDraft: DesignDimensionDraft
    let template: DesignPlacementTemplate
}

nonisolated extension DesignModeState {
    /// One item only; assemblies can't be copied yet.
    var canCopySelection: Bool { isEditingSelectedItem }

    var isCopying: Bool { copyMode != nil }

    /// Shape shown on the Shape Picker: the copied one, or the one chosen for new items.
    var previewedShapeKind: DesignShapeKind { isCopying ? draft.shapeKind : selectedShapeKind }

    /// What the preview shows and + places: a new item, or the copy at the size shown in the panel.
    func placementTemplate(locale: Locale = .current) -> DesignPlacementTemplate? {
        let tilt = copyMode?.template.parts.first?.tilt ?? DesignPlacementTemplate.uprightTilt
        return validatedShape(locale: locale).map { DesignPlacementTemplate(shape: $0, tilt: tilt) }
    }

    /// Asks the coordinator to copy the selected item, which also deselects it.
    mutating func copySelection() {
        guard canCopySelection else { return }
        copySelectedToken += 1
    }
}
