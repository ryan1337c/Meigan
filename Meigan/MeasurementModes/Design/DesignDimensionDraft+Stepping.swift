//
//  DesignDimensionDraft+Stepping.swift
//  Meigan
//
//  Pure stepper / slider editing rules for shape parameters in the Design Mode panel.
//

import Foundation

nonisolated extension DesignDimensionDraft {
    /// Current value in the active unit, or `nil` while the parameter is empty or invalid.
    func displayValue(for parameterID: DesignShapeParameterID, locale: Locale = .current) -> Double? {
        state(for: parameterID, locale: locale).meters.map { unit.value(fromMeters: $0) }
    }

    private var steppableRange: ClosedRange<Double> {
        maxMetersOverride.map(unit.steppableRange(upToMeters:)) ?? unit.steppableRange
    }

    /// Moves the parameter one stepper notch (`direction` > 0 up, < 0 down), snapping to the
    /// unit's step grid and clamping to the valid range. An empty parameter starts at the minimum.
    mutating func step(_ parameterID: DesignShapeParameterID, by direction: Int, locale: Locale = .current) {
        guard direction != 0 else { return }
        let range = steppableRange
        guard let current = displayValue(for: parameterID, locale: locale) else {
            setValue(range.lowerBound, for: parameterID, locale: locale)
            return
        }
        let size = unit.stepSize
        let notches = current / size
        let target = direction > 0
            ? ((notches + 1e-6).rounded(.down) + 1) * size
            : ((notches - 1e-6).rounded(.up) - 1) * size
        setValue(target, for: parameterID, locale: locale)
    }

    /// Writes `value` (in the active unit) clamped to the valid range, formatted for editing.
    mutating func setValue(_ value: Double, for parameterID: DesignShapeParameterID, locale: Locale = .current) {
        guard value.isFinite else { return }
        let range = steppableRange
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        self[parameterID] = unit.formatForInput(
            meters: unit.meters(from: clamped),
            locale: locale,
            maxFractionDigits: unit.inputFractionDigits
        )
    }
}
