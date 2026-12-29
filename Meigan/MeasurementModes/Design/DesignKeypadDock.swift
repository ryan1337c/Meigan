//
//  DesignKeypadDock.swift
//  Meigan
//
//  Docked glass keypad for Design Mode: toolbar, large readout of the active parameter,
//  and the key grid. Shown while `DesignModeState.activeAxis` is non-nil.
//

import SwiftUI
import UIKit

struct DesignKeypadDock: View {
    @Binding var state: DesignModeState
    let layout: DesignPanelLayout
    let hapticsEnabled: Bool

    @ScaledMetric(relativeTo: .title2) private var regularKeyHeight: CGFloat = 60
    @ScaledMetric(relativeTo: .title2) private var landscapeKeyHeight: CGFloat = 44

    private var decimalSeparator: String {
        Locale.current.decimalSeparator ?? "."
    }

    private var keyHeight: CGFloat {
        switch layout {
        case .regular:          return regularKeyHeight
        case .compactPortrait:  return min(landscapeKeyHeight, 52)
        case .compactLandscape: return min(landscapeKeyHeight, 52)
        }
    }

    private static func arrangement(for layout: DesignPanelLayout) -> DesignNumericKeypad.Arrangement {
        switch layout {
        case .regular: return .threeColumns
        case .compactPortrait: return .sixColumns
        case .compactLandscape: return .sixColumns
        }
    }

    var body: some View {
        if let parameterID = state.activeAxis {
            let schema = state.editableParameterSchema
            let activeDescriptor = schema.first { $0.id == parameterID }

            VStack(spacing: layout == .regular ? 12 : 4) {
                DesignKeypadToolbar(
                    fields: schema.map(\.id),
                    activeField: parameterID,
                    label: { id in schema.first { $0.id == id }?.label ?? id.label },
                    showsFieldArrows: layout == .regular,
                    onSelect: { state.beginEditing($0) },
                    onDone: { state.endEditing() }
                ) {
                    if layout == .compactPortrait {
                        DesignKeypadInlineReadout(
                            text: state.activeDraft[parameterID],
                            unitSymbol: state.activeDraft.unit.symbol,
                            accessibilityLabel: "\(activeDescriptor?.label ?? parameterID.label) in \(state.activeDraft.unit.symbol)"
                        )
                    }
                }

                if layout != .compactPortrait {
                    readout(for: parameterID, label: activeDescriptor?.label ?? parameterID.label)
                }


                DesignNumericKeypad(
                    arrangement: Self.arrangement(for: layout),
                    decimalSeparator: decimalSeparator,
                    isDecimalEnabled: DesignKeypadInput.canInsertDecimal(
                        in: state.activeDraft[parameterID],
                        decimalSeparator: decimalSeparator
                    ),
                    keyHeight: keyHeight,
                    onKey: { apply($0, to: parameterID) }
                )
            }
            .designDockSurface(layout: layout)
        }
    }

    private func readout(for parameterID: DesignShapeParameterID, label: String) -> some View {
        let text = state.activeDraft[parameterID]
        let unit = state.activeDraft.unit
        let axisState = state.activeDraft.state(for: parameterID)

        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(label.uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(.white.opacity(0.65))

                Spacer(minLength: 8)

                Text(text.isEmpty ? "0" : text)
                    .font(.system(size: layout == .regular ? 34 : 26, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(text.isEmpty ? .white.opacity(0.4) : .white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)

                Text(unit.symbol)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(label) in \(unit.symbol)")
            .accessibilityValue(text.isEmpty ? "empty" : text)

            if case .invalid(let error) = axisState {
                Text(error.message(unit: unit))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.55))
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 8)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
        }
    }

    private func apply(_ key: DesignKeypadInput.Key, to parameterID: DesignShapeParameterID) {
        let current = state.activeDraft[parameterID]
        let updated = DesignKeypadInput.apply(
            key,
            to: current,
            decimalSeparator: decimalSeparator,
            maxFractionDigits: state.activeDraft.unit.inputFractionDigits
        )
        guard updated != current else { return }
        state.activeDraft[parameterID] = updated
        if hapticsEnabled {
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }
}
