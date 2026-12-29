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
    /// Tilt every copy keeps, whatever size it is changed to.
    let tilt: simd_quatf
}

nonisolated extension DesignModeState {
    /// One item only; assemblies can't be copied yet.
    var canCopySelection: Bool { isEditingSelectedItem }

    var isCopying: Bool { copyMode != nil }

    /// Shape shown on the Shape Picker: the copied one, or the one chosen for new items.
    var previewedShapeKind: DesignShapeKind { isCopying ? draft.shapeKind : selectedShapeKind }

    /// Asks the coordinator to copy the selected item, which also deselects it.
    mutating func copySelection() {
        guard canCopySelection else { return }
        copySelectedToken += 1
    }
}
