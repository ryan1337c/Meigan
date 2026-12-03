//
//  DesignDimensions.swift
//  Meigan
//
//  Validated physical extents (`DesignDimensions`) and unvalidated form input
//  (`DesignDimensionDraft`) for Design Mode. Stored in metres with W=X, D=Z, H=Y.
//

import Foundation
import simd

nonisolated enum DesignAxis: String, CaseIterable, Identifiable, Sendable {
    case width
    case depth
    case height

    var id: String { rawValue }

    var label: String {
        switch self {
        case .width:  return "Width"
        case .depth:  return "Depth"
        case .height: return "Height"
        }
    }
}

nonisolated enum DesignDimensionValidationError: Equatable, Sendable {
    case invalidNumber
    case multipleDecimalPoints
    case nonPositive
    case belowMinimum(minMeters: Double)
    case aboveMaximum(maxMeters: Double)

    /// User-facing caption shown under an invalid Design dimension field.
    func message(unit: DesignInputUnit, locale: Locale = .current) -> String {
        switch self {
        case .multipleDecimalPoints:
            return "Only one decimal point allowed"
        case .nonPositive:
            return "Must be greater than 0"
        case .belowMinimum(let minMeters):
            let amount = unit.formatForInput(meters: minMeters, locale: locale)
            return "Minimum \(amount) \(unit.symbol)"
        case .aboveMaximum(let maxMeters):
            let amount = unit.formatForInput(meters: maxMeters, locale: locale)
            return "Maximum \(amount) \(unit.symbol)"
        case .invalidNumber:
            return "Enter a valid number"
        }
    }
}

nonisolated enum DesignAxisState: Equatable, Sendable {
    case empty
    case valid(meters: Double)
    case invalid(DesignDimensionValidationError)

    var meters: Double? {
        if case .valid(let m) = self { return m }
        return nil
    }

    var isInvalid: Bool {
        if case .invalid = self { return true }
        return false
    }
}

/// Validated physical extents in metres (Width = X left–right, Depth = Z front–back, Height = Y up).
nonisolated struct DesignDimensions: Equatable, Hashable, Sendable {
    static let minMeters: Double = 0.01
    static let maxMeters: Double = 10.0

    let widthMeters: Double
    let depthMeters: Double
    let heightMeters: Double

    init?(widthMeters: Double, depthMeters: Double, heightMeters: Double) {
        let range = Self.minMeters...Self.maxMeters
        guard widthMeters.isFinite, depthMeters.isFinite, heightMeters.isFinite,
              range.contains(widthMeters),
              range.contains(depthMeters),
              range.contains(heightMeters)
        else { return nil }

        self.widthMeters = widthMeters
        self.depthMeters = depthMeters
        self.heightMeters = heightMeters
    }

    /// RealityKit box extent `(X = width, Y = height, Z = depth)` in metres.
    var simdExtent: SIMD3<Float> {
        SIMD3<Float>(Float(widthMeters), Float(heightMeters), Float(depthMeters))
    }

    /// Parses and validates a single dimension text field in the given unit.
    /// Accepts both `.` and the locale's decimal separator without altering the raw input.
    static func parseAxis(
        _ raw: String,
        unit: DesignInputUnit,
        locale: Locale = .current
    ) -> DesignAxisState {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }

        if hasMultipleDecimalSeparators(trimmed, locale: locale) {
            return .invalid(.multipleDecimalPoints)
        }

        guard let value = parseDecimal(trimmed, locale: locale) else {
            return .invalid(.invalidNumber)
        }
        guard value > 0 else {
            return .invalid(.nonPositive)
        }

        let meters = unit.meters(from: value)
        // Small epsilon absorbs binary floating-point rounding at exact boundary literals (e.g. `1` cm = `0.01` m).
        let epsilon = 1e-9
        if meters < minMeters - epsilon {
            return .invalid(.belowMinimum(minMeters: minMeters))
        }
        if meters > maxMeters + epsilon {
            return .invalid(.aboveMaximum(maxMeters: maxMeters))
        }

        let clamped = min(max(meters, minMeters), maxMeters)
        return .valid(meters: clamped)
    }

    private static func hasMultipleDecimalSeparators(_ string: String, locale: Locale) -> Bool {
        let localeSeparator = locale.decimalSeparator ?? "."
        var count = 0
        for character in string {
            if character == "." {
                count += 1
            } else if localeSeparator != ".", String(character) == localeSeparator {
                count += 1
            }
        }
        return count > 1
    }

    private static func parseDecimal(_ trimmed: String, locale: Locale) -> Double? {
        // Reject grouping separators or non-numeric garbage by normalizing only a single decimal separator.
        let localeSeparator = locale.decimalSeparator ?? "."
        let normalized: String
        if localeSeparator != "." && trimmed.contains(localeSeparator) && !trimmed.contains(".") {
            normalized = trimmed.replacingOccurrences(of: localeSeparator, with: ".")
        } else {
            normalized = trimmed
        }

        guard isPlainDecimalLiteral(normalized),
              let value = Double(normalized),
              value.isFinite
        else { return nil }

        return value
    }

    private static func isPlainDecimalLiteral(_ string: String) -> Bool {
        var sawDigit = false
        var sawDot = false
        for (index, scalar) in string.unicodeScalars.enumerated() {
            if scalar == "-" || scalar == "+" {
                guard index == 0 else { return false }
            } else if scalar == "." {
                guard !sawDot else { return false }
                sawDot = true
            } else if scalar >= "0" && scalar <= "9" {
                sawDigit = true
            } else {
                return false
            }
        }
        return sawDigit
    }
}

/// Unvalidated text input and active unit for the Design Mode side panel.
/// Preserves canonical metres across explicit unit switches so boundary values do not
/// become invalid or drift from display rounding.
nonisolated struct DesignDimensionDraft: Equatable, Sendable {
    var unit: DesignInputUnit
    var widthText: String {
        didSet { canonicalMeters[.width] = nil }
    }
    var depthText: String {
        didSet { canonicalMeters[.depth] = nil }
    }
    var heightText: String {
        didSet { canonicalMeters[.height] = nil }
    }

    /// Stored canonical metres preserved across explicit unit switches until the user edits that axis.
    private var canonicalMeters: [DesignAxis: Double] = [:]

    init(
        unit: DesignInputUnit,
        widthText: String = "",
        depthText: String = "",
        heightText: String = ""
    ) {
        self.unit = unit
        self.widthText = widthText
        self.depthText = depthText
        self.heightText = heightText
    }

    subscript(axis: DesignAxis) -> String {
        get {
            switch axis {
            case .width:  return widthText
            case .depth:  return depthText
            case .height: return heightText
            }
        }
        set {
            switch axis {
            case .width:  widthText = newValue
            case .depth:  depthText = newValue
            case .height: heightText = newValue
            }
        }
    }

    func state(for axis: DesignAxis, locale: Locale = .current) -> DesignAxisState {
        if let stored = canonicalMeters[axis] {
            return .valid(meters: stored)
        }
        return DesignDimensions.parseAxis(self[axis], unit: unit, locale: locale)
    }

    func validatedDimensions(locale: Locale = .current) -> DesignDimensions? {
        guard let w = state(for: .width, locale: locale).meters,
              let d = state(for: .depth, locale: locale).meters,
              let h = state(for: .height, locale: locale).meters
        else { return nil }
        return DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h)
    }

    /// Converts each valid axis from its stored metres into `newUnit` and clears blank/invalid axes.
    mutating func switchUnit(to newUnit: DesignInputUnit, locale: Locale = .current) {
        guard newUnit != unit else { return }
        let resolved: [DesignAxis: Double?] = [
            .width: state(for: .width, locale: locale).meters,
            .depth: state(for: .depth, locale: locale).meters,
            .height: state(for: .height, locale: locale).meters
        ]
        unit = newUnit
        for axis in DesignAxis.allCases {
            if let meters = resolved[axis] ?? nil {
                self[axis] = newUnit.formatForInput(meters: meters, locale: locale)
                canonicalMeters[axis] = meters
            } else {
                self[axis] = ""
                canonicalMeters[axis] = nil
            }
        }
    }

    /// Compact summary shown on the collapsed glass pill once all three axes are valid.
    func compactSummary(locale: Locale = .current) -> String? {
        guard let dims = validatedDimensions(locale: locale) else { return nil }
        let w = unit.formatForInput(meters: dims.widthMeters, locale: locale)
        let d = unit.formatForInput(meters: dims.depthMeters, locale: locale)
        let h = unit.formatForInput(meters: dims.heightMeters, locale: locale)
        return "\(w) × \(d) × \(h) \(unit.symbol)"
    }

    /// Creates a draft populated from validated `DesignDimensions` in `unit`, preserving
    /// exact canonical metres until the user edits an axis.
    static func populated(
        from dimensions: DesignDimensions,
        unit: DesignInputUnit,
        locale: Locale = .current
    ) -> DesignDimensionDraft {
        var draft = DesignDimensionDraft(
            unit: unit,
            widthText: unit.formatForInput(meters: dimensions.widthMeters, locale: locale),
            depthText: unit.formatForInput(meters: dimensions.depthMeters, locale: locale),
            heightText: unit.formatForInput(meters: dimensions.heightMeters, locale: locale)
        )
        draft.canonicalMeters[.width] = dimensions.widthMeters
        draft.canonicalMeters[.depth] = dimensions.depthMeters
        draft.canonicalMeters[.height] = dimensions.heightMeters
        return draft
    }
}
