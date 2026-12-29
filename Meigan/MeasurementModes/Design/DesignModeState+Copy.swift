//
//  DesignModeState+Copy.swift
//  Meigan
//
//  Panel state for copying: when Copy is offered, what + places, and whether there is room for it.
//

import Foundation

/// A copy taken from the selection, published to the panel to preview.
nonisolated struct DesignCopiedSelection: Equatable, Sendable {
    /// Distinguishes copying the same selection twice.
    let id: UUID
    let template: DesignPlacementTemplate
    /// Set only when a Design Assembly was copied.
    let assembly: DesignAssemblySummary?
}

/// What the panel remembers while + places copies.
nonisolated struct DesignCopyMode: Equatable, Sendable {
    /// The size the user had for new items, given back when copying ends.
    let newItemDraft: DesignDimensionDraft
    let copied: DesignCopiedSelection
}

nonisolated extension DesignModeState {
    var canCopySelection: Bool { hasSelection }

    var isCopying: Bool { copyMode != nil }

    /// The assembly being previewed; `nil` while something is selected or one item is copied.
    var previewedAssembly: DesignAssemblySummary? {
        hasSelection ? nil : copyMode?.copied.assembly
    }

    /// Shape shown on the Shape Picker: the copied one, or the one chosen for new items.
    /// `nil` while an assembly is previewed.
    var previewedShapeKind: DesignShapeKind? {
        guard previewedAssembly == nil else { return nil }
        return isCopying ? draft.shapeKind : selectedShapeKind
    }

    /// What the preview shows and + places: a new item, the copied item at the size shown in the
    /// panel, or the copied assembly exactly as it was. `nil` while the size is incomplete.
    func placementTemplate(locale: Locale = .current) -> DesignPlacementTemplate? {
        if let copied = copyMode?.copied, copied.assembly != nil { return copied.template }
        let tilt = copyMode?.copied.template.parts.first?.tilt ?? DesignPlacementTemplate.uprightTilt
        return validatedShape(locale: locale).map { DesignPlacementTemplate(shape: $0, tilt: tilt) }
    }

    /// Asks the coordinator to copy what is selected, which also deselects it.
    mutating func copySelection() {
        guard canCopySelection else { return }
        copySelectedToken += 1
    }

    // MARK: - Room for the next placement

    var hasRoomToPlace: Bool { sceneStatus.slotsLeft >= nextPlacementPartCount }

    /// Why + can't place anything more, or `nil` if it can or something is selected.
    var placementLimitMessage: String? {
        guard !hasSelection, !hasRoomToPlace else { return nil }
        if nextPlacementPartCount > 1 {
            return DesignSlotShortage(needed: nextPlacementPartCount, left: sceneStatus.slotsLeft)?.message
        }
        return "Maximum of \(DesignSession.defaultMaxCount) items placed — tap Clear All to start over"
    }

    private var nextPlacementPartCount: Int { copyMode?.copied.template.parts.count ?? 1 }
}
