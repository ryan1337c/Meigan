//
//  DesignRotationEditorState.swift
//  Meigan
//
//  SwiftUI-side state for the edit panel's Pitch / Yaw / Roll controls: displayed
//  degrees, keypad text, slider interaction, and the edits sent to the coordinator.
//  The coordinator's item orientation stays the source of truth.
//

import Foundation

/// Pitch / yaw / roll in degrees, rounded to 0.1° for display and status publishing.
nonisolated struct DesignRotationDegrees: Equatable, Sendable {
    var pitch: Double
    var yaw: Double
    var roll: Double

    static let upright = DesignRotationDegrees(pitch: 0, yaw: 0, roll: 0)

    init(pitch: Double, yaw: Double, roll: Double) {
        self.pitch = pitch
        self.yaw = yaw
        self.roll = roll
    }

    init(_ euler: DesignEulerAngles) {
        func rounded(_ axis: DesignRotationAxis) -> Double {
            let value = (Double(euler.degrees(axis)) * 10).rounded() / 10
            return value == 0 ? 0 : value // no "-0"
        }
        self.init(pitch: rounded(.pitch), yaw: rounded(.yaw), roll: rounded(.roll))
    }

    subscript(axis: DesignRotationAxis) -> Double {
        get {
            switch axis {
            case .pitch: return pitch
            case .yaw: return yaw
            case .roll: return roll
            }
        }
        set {
            let range = axis.degreeRange
            let clamped = min(range.upperBound, max(range.lowerBound, newValue))
            switch axis {
            case .pitch: pitch = clamped
            case .yaw: yaw = clamped
            case .roll: roll = clamped
            }
        }
    }

    var euler: DesignEulerAngles {
        DesignEulerAngles(degrees: Float(pitch), Float(yaw), Float(roll))
    }

    var isUpright: Bool { pitch == 0 && roll == 0 }

    static func format(_ degrees: Double) -> String {
        degrees.rounded() == degrees ? String(Int(degrees)) : String(format: "%.1f", degrees)
    }
}

/// One rotation change from the panel. `isFinal` releases it (a colliding pose then reverts).
nonisolated struct DesignRotationEdit: Equatable, Sendable {
    let itemID: UUID
    let degrees: DesignRotationDegrees
    let isFinal: Bool
    let token: Int
}

nonisolated struct DesignRotationEditorState: Equatable, Sendable {
    private(set) var degrees = DesignRotationDegrees.upright
    /// Axis being typed with the docked keypad (`nil` hides the rotation keypad).
    private(set) var activeAxis: DesignRotationAxis?
    /// Axis shown by the compact (iPhone) card.
    var selectedAxis: DesignRotationAxis = .pitch
    private(set) var text = ""
    private(set) var isSliderActive = false
    private(set) var lastEdit: DesignRotationEdit?
    private var itemID: UUID?
    private var editToken = 0

    /// While true, published status does not overwrite the values the user is changing.
    var isInteracting: Bool { activeAxis != nil || isSliderActive }

    /// Mirrors the selected item's orientation from the coordinator.
    mutating func sync(itemID newItemID: UUID?, degrees published: DesignRotationDegrees?) {
        if newItemID != itemID {
            itemID = newItemID
            activeAxis = nil
            isSliderActive = false
            text = ""
            degrees = published ?? .upright
            return
        }
        guard !isInteracting, let published else { return }
        degrees = published
    }

    // MARK: - Sliders and reset

    mutating func setSliderValue(_ value: Double, for axis: DesignRotationAxis) {
        degrees[axis] = value.rounded()
        send(isFinal: false)
    }

    mutating func setSliderActive(_ active: Bool) {
        isSliderActive = active
        if !active { send(isFinal: true) }
    }

    /// Clears pitch and roll, keeping the heading.
    mutating func resetUpright() {
        endTyping()
        degrees.pitch = 0
        degrees.roll = 0
        send(isFinal: true)
    }

    // MARK: - Keypad

    mutating func beginTyping(_ axis: DesignRotationAxis) {
        if activeAxis != nil { send(isFinal: true) }
        activeAxis = axis
        selectedAxis = axis
        text = DesignRotationDegrees.format(degrees[axis])
    }

    mutating func apply(_ key: DesignKeypadInput.Key, decimalSeparator: String) {
        text = DesignKeypadInput.apply(key, to: text, decimalSeparator: decimalSeparator, maxFractionDigits: 1)
        applyTypedText(decimalSeparator: decimalSeparator)
    }

    mutating func toggleSign(decimalSeparator: String) {
        text = text.hasPrefix("-") ? String(text.dropFirst()) : "-" + text
        applyTypedText(decimalSeparator: decimalSeparator)
    }

    /// Releases the typed value (Done, keypad dismissal, or switching to a dimension field).
    mutating func endTyping() {
        guard activeAxis != nil else { return }
        activeAxis = nil
        text = ""
        send(isFinal: true)
    }

    static func parse(_ text: String, decimalSeparator: String) -> Double? {
        var normalized = decimalSeparator.isEmpty ? text : text.replacingOccurrences(of: decimalSeparator, with: ".")
        if normalized.hasPrefix("-.") { normalized = "-0" + normalized.dropFirst() }
        return Double(normalized)
    }

    // MARK: - Private

    private mutating func applyTypedText(decimalSeparator: String) {
        guard let axis = activeAxis,
              let value = Self.parse(text, decimalSeparator: decimalSeparator)
        else { return }
        degrees[axis] = value
        send(isFinal: false)
    }

    private mutating func send(isFinal: Bool) {
        guard let itemID else { return }
        editToken += 1
        lastEdit = DesignRotationEdit(itemID: itemID, degrees: degrees, isFinal: isFinal, token: editToken)
    }
}
