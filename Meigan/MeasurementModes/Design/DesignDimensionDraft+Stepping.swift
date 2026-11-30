//
//  DesignDimensionDraft+Stepping.swift
//  Meigan
//
//  Pure stepper / slider editing rules and axis navigation for the Design Mode panel.
//

import Foundation

nonisolated extension DesignAxis {
    var next: DesignAxis? {
        switch self {
        case .width:  return .depth
        case .depth:  return .height
        case .height: return nil
        }
    }

    var previous: DesignAxis? {
        switch self {
        case .width:  return nil
        case .depth:  return .width
        case .height: return .depth
        }
    }
}

nonisolated extension DesignDimensionDraft {
    /// Current value in the active unit, or `nil` while the axis is empty or invalid.
    func displayValue(for axis: DesignAxis, locale: Locale = .current) -> Double? {
        state(for: axis, locale: locale).meters.map { unit.value(fromMeters: $0) }
    }

    /// Moves the axis one stepper notch (`direction` > 0 up, < 0 down), snapping to the
    /// unit's step grid and clamping to the valid range. An empty axis starts at the minimum.
    mutating func step(_ axis: DesignAxis, by direction: Int, locale: Locale = .current) {
        guard direction != 0 else { return }
        let range = unit.steppableRange
        guard let current = displayValue(for: axis, locale: locale) else {
            setValue(range.lowerBound, for: axis, locale: locale)
            return
        }
        let size = unit.stepSize
        let notches = current / size
        let target = direction > 0
            ? ((notches + 1e-6).rounded(.down) + 1) * size
            : ((notches - 1e-6).rounded(.up) - 1) * size
        setValue(target, for: axis, locale: locale)
    }

    /// Writes `value` (in the active unit) clamped to the valid range, formatted for editing.
    mutating func setValue(_ value: Double, for axis: DesignAxis, locale: Locale = .current) {
        guard value.isFinite else { return }
        let range = unit.steppableRange
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        self[axis] = unit.formatForInput(
            meters: unit.meters(from: clamped),
            locale: locale,
            maxFractionDigits: unit.inputFractionDigits
        )
    }
}
