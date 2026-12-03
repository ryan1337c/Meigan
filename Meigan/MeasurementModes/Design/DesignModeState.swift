//
//  DesignModeState.swift
//  Meigan
//
//  Session-scoped UI state for Design Mode. Preserves typed dimensions and the
//  in-panel unit across mode switches, independent of later Settings changes.
//

import Foundation

/// Coordinator-reported placement and selection status for Design Mode, consumed by SwiftUI chrome.
nonisolated struct DesignSceneStatus: Equatable, Sendable {
    var placedItemCount: Int = 0
    var hasValidSurface: Bool = false
    var isValidPlacement: Bool = true
    /// True while the ghost is hidden after a place so it does not stack on the new item.
    var isPreviewSuppressed: Bool = false
    var selectedItemID: UUID? = nil
    var selectedItemDimensions: DesignDimensions? = nil
    var selectedItemRotation: DesignRotationDegrees? = nil
    var editDimensionsBlocked: Bool = false
    /// True while the selected item's live rotated pose collides (it reverts on release).
    var rotationBlocked: Bool = false
    var dismissKeypadToken: Int = 0

    var isAtLimit: Bool {
        placedItemCount >= DesignSession.defaultMaxCount
    }
}

/// SwiftUI-to-coordinator input for Design Mode, passed through `ARSceneView` as one value.
nonisolated struct DesignSceneInput: Equatable, Sendable {
    var dimensions: DesignDimensions?
    /// Hides only the live ghost preview; placement logic and placed items are unaffected.
    var isPreviewHidden: Bool = false
    var isKeypadOpen: Bool = false
    /// Non-nil when SwiftUI's `dimensions` represent edits to the selected Design Item.
    var editingItemID: UUID? = nil
    var deleteSelectedToken: Int = 0
    /// Latest Pitch / Yaw / Roll change from the panel; applied once per `token`.
    var rotationEdit: DesignRotationEdit? = nil
}

nonisolated struct DesignModeState: Equatable, Sendable {
    var draft: DesignDimensionDraft
    var isPanelExpanded: Bool = true
    /// Axis currently being typed into with the docked keypad (`nil` hides the keypad).
    var activeAxis: DesignAxis?
    /// Axis shown by the single-axis compact (iPhone) card.
    var selectedAxis: DesignAxis = .width
    /// Pitch / Yaw / Roll controls for the selected item.
    var rotation = DesignRotationEditorState()
    /// iPhone card: shows the rotation controls instead of the dimension controls.
    var isShowingRotation: Bool = false
    /// Live scene status published from `ARSceneView.Coordinator`.
    var sceneStatus = DesignSceneStatus()
    /// When true the ghost preview is hidden. Not persisted; reset when leaving Design Mode.
    var isPreviewHidden: Bool = false
    /// ID of the placed Design Item currently loaded into the panel for live editing.
    private(set) var activeEditItemID: UUID? = nil
    /// Incremented when the user taps the glass Delete button for the selected item.
    var deleteSelectedToken: Int = 0
    private var stashedNewItemDraft: DesignDimensionDraft? = nil
    private var lastHandledDismissKeypadToken: Int = 0
    private var hasSeededInitialUnit: Bool

    init(initialUnit: DesignInputUnit = .centimeters, isSeeded: Bool = false) {
        self.draft = DesignDimensionDraft(unit: initialUnit)
        self.hasSeededInitialUnit = isSeeded
    }

    var isEditingSelectedItem: Bool {
        activeEditItemID != nil
    }

    var isEditDimensionsBlocked: Bool {
        isEditingSelectedItem && (sceneStatus.editDimensionsBlocked || sceneStatus.rotationBlocked)
    }

    /// True while either keypad (dimensions or rotation) is open.
    var isKeypadOpen: Bool {
        activeAxis != nil || rotation.activeAxis != nil
    }

    /// Seeds the panel's starting unit once from Settings (`cm` for Metric, `in` for Imperial).
    /// Subsequent calls are ignored so later Settings changes do not overwrite the Design panel.
    mutating func seedInitialUnitIfNeeded(from measurementUnit: MeasurementUnit) {
        guard !hasSeededInitialUnit else { return }
        hasSeededInitialUnit = true
        draft.unit = DesignInputUnit.defaultUnit(for: measurementUnit)
    }

    func validatedDimensions(locale: Locale = .current) -> DesignDimensions? {
        draft.validatedDimensions(locale: locale)
    }

    func canPlace(locale: Locale = .current) -> Bool {
        validatedDimensions(locale: locale) != nil
    }

    func sceneInput(locale: Locale = .current) -> DesignSceneInput {
        DesignSceneInput(
            dimensions: validatedDimensions(locale: locale),
            isPreviewHidden: isPreviewHidden,
            isKeypadOpen: isKeypadOpen,
            editingItemID: activeEditItemID,
            deleteSelectedToken: deleteSelectedToken,
            rotationEdit: rotation.lastEdit
        )
    }

    /// True when the current live preview passes scene and placed-item fit checks.
    var isValidPlacement: Bool {
        sceneStatus.isValidPlacement
    }

    /// Reconciles SwiftUI panel state with coordinator-published selection and keypad signals.
    mutating func syncFromSceneStatus(_ status: DesignSceneStatus, locale: Locale = .current) {
        if status.dismissKeypadToken != lastHandledDismissKeypadToken {
            lastHandledDismissKeypadToken = status.dismissKeypadToken
            endEditing()
        }

        rotation.sync(itemID: status.selectedItemID, degrees: status.selectedItemRotation)
        guard status.selectedItemID != activeEditItemID else { return }

        if let newID = status.selectedItemID, let dims = status.selectedItemDimensions {
            if activeEditItemID == nil {
                stashedNewItemDraft = draft
            }
            activeEditItemID = newID
            draft = DesignDimensionDraft.populated(from: dims, unit: draft.unit, locale: locale)
            endEditing()
        } else {
            activeEditItemID = nil
            isShowingRotation = false
            if var restored = stashedNewItemDraft {
                if restored.unit != draft.unit {
                    restored.switchUnit(to: draft.unit, locale: locale)
                }
                draft = restored
                stashedNewItemDraft = nil
            }
            endEditing()
        }
    }

    // MARK: - Keypad focus

    mutating func beginEditing(_ axis: DesignAxis) {
        rotation.endTyping()
        activeAxis = axis
        selectedAxis = axis
    }

    mutating func beginEditing(_ axis: DesignRotationAxis) {
        activeAxis = nil
        rotation.beginTyping(axis)
    }

    /// Closes whichever keypad is open; a typed rotation is released (it may revert if it collides).
    mutating func endEditing() {
        activeAxis = nil
        rotation.endTyping()
    }

    mutating func focusNext() {
        guard let next = activeAxis?.next else { return }
        beginEditing(next)
    }

    mutating func focusPrevious() {
        guard let previous = activeAxis?.previous else { return }
        beginEditing(previous)
    }

    /// Collapsing the panel also dismisses the keypad.
    mutating func setPanelExpanded(_ expanded: Bool) {
        isPanelExpanded = expanded
        if !expanded { endEditing() }
    }
}
