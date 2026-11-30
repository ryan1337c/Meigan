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

    var isAtLimit: Bool {
        placedItemCount >= DesignSession.defaultMaxCount
    }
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
