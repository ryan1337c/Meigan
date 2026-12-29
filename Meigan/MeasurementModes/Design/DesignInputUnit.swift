//
//  DesignInputUnit.swift
//  Meigan
//
//  Linear input unit for the Design Mode side panel. Seeded once from Settings on
//  session start and switched independently in-panel thereafter.
//

import Foundation

nonisolated enum DesignInputUnit: String, CaseIterable, Identifiable, Sendable {
    case centimeters = "cm"
    case meters = "m"
    case inches = "in"
    case feet = "ft"

    var id: String { rawValue }
    var symbol: String { rawValue }

    var metersPerUnit: Double {
        switch self {
        case .centimeters: return 0.01
        case .meters:      return 1.0
        case .inches:      return 0.0254
        case .feet:        return 0.3048
        }
    }

    var switchFractionDigits: Int {
        switch self {
        case .centimeters, .inches: return 1
        case .meters, .feet:        return 2
        }
    }

    /// Amount one -/+ stepper tap changes the value by, in this unit.
    var stepSize: Double {
        switch self {
        case .centimeters: return 0.5
        case .meters:      return 0.01
        case .inches:      return 0.25
        case .feet:        return 0.05
        }
    }

    /// Fraction digits the keypad accepts and steppers write in this unit.
    var inputFractionDigits: Int {
        switch self {
        case .centimeters: return 1
        case .meters:      return 3
        case .inches, .feet: return 2
        }
    }

    /// Valid Design range snapped inward to the step grid, so stepped or clamped values
    /// never format to a number just outside `DesignDimensions.minMeters...maxMeters`.
    var steppableRange: ClosedRange<Double> { steppableRange(upToMeters: DesignDimensions.maxMeters) }

    func steppableRange(upToMeters maxMeters: Double) -> ClosedRange<Double> {
        let lower = (value(fromMeters: DesignDimensions.minMeters) / stepSize - 1e-6).rounded(.up) * stepSize
        let upper = (value(fromMeters: maxMeters) / stepSize + 1e-6).rounded(.down) * stepSize
        return lower...upper
    }

    /// Practical slider span (furniture-sized). Typed values may exceed it up to the valid maximum.
    var sliderRange: ClosedRange<Double> {
        let upper: Double
        switch self {
        case .centimeters: upper = 300
        case .meters:      upper = 3
        case .inches:      upper = 120
        case .feet:        upper = 10
        }
        return steppableRange.lowerBound...upper
    }

    /// Human-readable valid range for inline error hints (`0.01 m ... 10.0 m`).
    var rangeHint: String {
        switch self {
        case .centimeters: return "1–1000 cm"
        case .meters:      return "0.01–10 m"
        case .inches:      return "0.4–393.7 in"
        case .feet:        return "0.04–32.8 ft"
        }
    }

    static func defaultUnit(for measurementUnit: MeasurementUnit) -> DesignInputUnit {
        switch measurementUnit {
        case .metric:   return .centimeters
        case .imperial: return .inches
        }
    }

    func meters(from value: Double) -> Double {
        value * metersPerUnit
    }

    func value(fromMeters meters: Double) -> Double {
        meters / metersPerUnit
    }

    /// 3D mesh readout in this unit. Always uses this unit (no cm/m or in/ft auto-switch)
    /// and an ASCII space so RealityKit `generateText` stays on the cached font.
    func formatForMesh3D(meters: Double) -> String {
        String(format: "%.\(switchFractionDigits)f \(symbol)", value(fromMeters: meters))
    }

    func formatForMesh3D(meters: Float) -> String {
        formatForMesh3D(meters: Double(meters))
    }

    /// Formats a stored metre length for display inside a numeric input field after an explicit
    /// unit switch, trimming trailing zeros so values stay clean to edit.
    func formatForInput(meters: Double, locale: Locale = .current, maxFractionDigits: Int? = nil) -> String {
        let converted = value(fromMeters: meters)
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = maxFractionDigits ?? switchFractionDigits
        formatter.roundingMode = .halfUp
        return formatter.string(from: NSNumber(value: converted)) ?? ""
    }
}
