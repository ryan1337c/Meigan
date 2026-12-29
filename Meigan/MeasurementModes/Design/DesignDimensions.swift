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
    /// Half the thinnest possible part. Nothing can be stepped over in strides this long, and a part
    /// stacked on another starts higher than this.
    static let halfMinMeters: Double = minMeters / 2
    static let defaultWidthMeters: Double = 0.25
    static let defaultDepthMeters: Double = 0.25
    static let defaultHeightMeters: Double = 0.25
    /// Starting box size in the catalog and a new Design session (0.25 m per axis).
    static let defaultDimensions = DesignDimensions(
        widthMeters: defaultWidthMeters,
        depthMeters: defaultDepthMeters,
        heightMeters: defaultHeightMeters
    )!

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

    /// Parses and validates a single dimension text field in the given unit and range.
    /// Accepts both `.` and the locale's decimal separator without altering the raw input.
    static func parseAxis(
        _ raw: String,
        unit: DesignInputUnit,
        minMeters: Double = DesignDimensions.minMeters,
        maxMeters: Double = DesignDimensions.maxMeters,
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
/// Driven by `shapeKind`'s `parameterSchema` and preserves canonical metres across
/// explicit unit switches so boundary values do not become invalid or drift.
nonisolated struct DesignDimensionDraft: Equatable, Sendable {
    var shapeKind: DesignShapeKind
    var unit: DesignInputUnit
    /// Replaces each parameter's own maximum, for sizes that aren't one item's.
    let maxMetersOverride: Double?
    private var texts: [DesignShapeParameterID: String]
    /// Stored canonical metres preserved across explicit unit switches until the user edits that parameter.
    private var canonicalMeters: [DesignShapeParameterID: Double] = [:]

    var parameterSchema: [DesignShapeParameterDescriptor] {
        DesignShapeCatalog.entry(for: shapeKind).defaultShape.parameterSchema
    }

    init(unit: DesignInputUnit, shapeKind: DesignShapeKind, maxMetersOverride: Double? = nil) {
        self.maxMetersOverride = maxMetersOverride
        self.shapeKind = shapeKind
        self.unit = unit
        self.texts = [:]
    }

    /// Draft filled from the catalog default for `shapeKind`, formatted in `unit`.
    static func populatedWithCatalogDefaults(
        shapeKind: DesignShapeKind,
        unit: DesignInputUnit,
        locale: Locale = .current
    ) -> DesignDimensionDraft {
        populated(from: DesignShapeCatalog.entry(for: shapeKind).defaultShape, unit: unit, locale: locale)
    }

    init(
        unit: DesignInputUnit,
        widthText: String = "",
        depthText: String = "",
        heightText: String = ""
    ) {
        self.maxMetersOverride = nil
        self.shapeKind = .box
        self.unit = unit
        self.texts = [
            .width: widthText,
            .depth: depthText,
            .height: heightText
        ]
    }

    var widthText: String {
        get { self[.width] }
        set { self[.width] = newValue }
    }

    var depthText: String {
        get { self[.depth] }
        set { self[.depth] = newValue }
    }

    var heightText: String {
        get { self[.height] }
        set { self[.height] = newValue }
    }

    subscript(parameterID: DesignShapeParameterID) -> String {
        get { texts[parameterID] ?? "" }
        set {
            texts[parameterID] = newValue
            canonicalMeters[parameterID] = nil
        }
    }

    func state(for parameterID: DesignShapeParameterID, locale: Locale = .current) -> DesignAxisState {
        if let stored = canonicalMeters[parameterID] {
            return .valid(meters: stored)
        }
        let descriptor = parameterSchema.first { $0.id == parameterID }
        return DesignDimensions.parseAxis(
            self[parameterID],
            unit: unit,
            minMeters: descriptor?.min ?? DesignDimensions.minMeters,
            maxMeters: maxMetersOverride ?? descriptor?.max ?? DesignDimensions.maxMeters,
            locale: locale
        )
    }

    /// Validates every parameter in `parameterSchema` and applies them through `DesignShape.updatingParameter`.
    func validatedShape(locale: Locale = .current) -> DesignShape? {
        var shape = DesignShapeCatalog.entry(for: shapeKind).defaultShape
        for descriptor in parameterSchema {
            guard let meters = state(for: descriptor.id, locale: locale).meters,
                  let updated = shape.updatingParameter(id: descriptor.id, value: meters)
            else { return nil }
            shape = updated
        }
        return shape
    }

    func validatedDimensions(locale: Locale = .current) -> DesignDimensions? {
        validatedShape(locale: locale)?.boundingDimensions
    }

    /// Converts each valid parameter from its stored metres into `newUnit` and clears blank/invalid fields.
    mutating func switchUnit(to newUnit: DesignInputUnit, locale: Locale = .current) {
        guard newUnit != unit else { return }
        let schema = parameterSchema
        var resolved: [DesignShapeParameterID: Double?] = [:]
        for descriptor in schema {
            resolved[descriptor.id] = state(for: descriptor.id, locale: locale).meters
        }
        unit = newUnit
        for descriptor in schema {
            if let meters = resolved[descriptor.id] ?? nil {
                self[descriptor.id] = newUnit.formatForInput(meters: meters, locale: locale)
                canonicalMeters[descriptor.id] = meters
            } else {
                self[descriptor.id] = ""
                canonicalMeters[descriptor.id] = nil
            }
        }
    }

    /// Compact summary shown on the collapsed glass pill once all parameters are valid.
    func compactSummary(locale: Locale = .current) -> String? {
        validatedShape(locale: locale)?.compactSummary(unit: unit, locale: locale)
    }

    /// Creates a draft populated from a validated `DesignShape` in `unit`, preserving
    /// exact canonical metres until the user edits a parameter.
    static func populated(
        from shape: DesignShape,
        unit: DesignInputUnit,
        locale: Locale = .current
    ) -> DesignDimensionDraft {
        var draft = DesignDimensionDraft(unit: unit, shapeKind: shape.kind)
        for descriptor in shape.parameterSchema {
            if let meters = shape.parameterValue(for: descriptor.id) {
                draft[descriptor.id] = unit.formatForInput(meters: meters, locale: locale)
                draft.canonicalMeters[descriptor.id] = meters
            }
        }
        return draft
    }

    /// Shows `shape`'s real size, keeping its exact metres. Parameters that already match keep their text.
    mutating func adopt(_ shape: DesignShape, locale: Locale = .current) {
        guard shape.kind == shapeKind else { return }
        for descriptor in parameterSchema {
            guard let meters = shape.parameterValue(for: descriptor.id)
            else { continue }
            show(meters: meters, for: descriptor.id, locale: locale)
        }
    }

    /// Shows a real size, keeping its exact metres. Text that already means that size is left alone.
    mutating func show(meters: Double, for parameterID: DesignShapeParameterID, locale: Locale = .current) {
        guard state(for: parameterID, locale: locale).meters != meters else { return }
        self[parameterID] = unit.formatForInput(
            meters: meters,
            locale: locale,
            maxFractionDigits: unit.inputFractionDigits
        )
        canonicalMeters[parameterID] = meters
    }

    /// Creates a box draft populated from validated `DesignDimensions` in `unit`.
    static func populated(
        from dimensions: DesignDimensions,
        unit: DesignInputUnit,
        locale: Locale = .current
    ) -> DesignDimensionDraft {
        populated(from: .box(dimensions), unit: unit, locale: locale)
    }
}
