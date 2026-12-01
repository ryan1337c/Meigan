//
//  DesignModeState.swift
//  Meigan
//
//  Session-scoped UI state for Design Mode. Preserves typed dimensions and the
//  in-panel unit across mode switches, independent of later Settings changes.
//

import Foundation

/// Coordinator-reported placement status for Design Mode, consumed by SwiftUI chrome.
nonisolated struct DesignSceneStatus: Equatable, Sendable {
    var placedItemCount: Int = 0
    var hasValidSurface: Bool = false
    var isValidPlacement: Bool = true

    var isAtLimit: Bool {
        placedItemCount >= DesignSession.defaultMaxCount
    }
}

/// SwiftUI-to-coordinator input for Design Mode, passed through `ARSceneView` as one value.
nonisolated struct DesignSceneInput: Equatable, Sendable {
    var dimensions: DesignDimensions?
    /// Hides only the live ghost preview; placement logic and placed items are unaffected.
    var isPreviewHidden: Bool = false
}

nonisolated struct DesignModeState: Equatable, Sendable {
    var draft: DesignDimensionDraft
    var isPanelExpanded: Bool = true
    /// Axis currently being typed into with the docked keypad (`nil` hides the keypad).
    var activeAxis: DesignAxis?
    /// Axis shown by the single-axis compact (iPhone) card.
    var selectedAxis: DesignAxis = .width
    /// Live scene status published from `ARSceneView.Coordinator`.
    var sceneStatus = DesignSceneStatus()
    /// When true the ghost preview is hidden. Not persisted; reset when leaving Design Mode.
    var isPreviewHidden: Bool = false
    private var hasSeededInitialUnit: Bool

    init(initialUnit: DesignInputUnit = .centimeters, isSeeded: Bool = false) {
        self.draft = DesignDimensionDraft(unit: initialUnit)
        self.hasSeededInitialUnit = isSeeded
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
        DesignSceneInput(dimensions: validatedDimensions(locale: locale), isPreviewHidden: isPreviewHidden)
    }

    /// True when the current live preview passes scene and placed-item fit checks.
    var isValidPlacement: Bool {
        sceneStatus.isValidPlacement
    }

    // MARK: - Keypad focus

    mutating func beginEditing(_ axis: DesignAxis) {
        activeAxis = axis
        selectedAxis = axis
    }

    mutating func endEditing() {
        activeAxis = nil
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
