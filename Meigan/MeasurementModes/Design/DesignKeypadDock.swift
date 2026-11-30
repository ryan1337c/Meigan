//
//  DesignKeypadDock.swift
//  Meigan
//
//  Docked glass keypad for Design Mode: toolbar, large readout of the active axis,
//  and the key grid. Shown while `DesignModeState.activeAxis` is non-nil.
//

import SwiftUI
import UIKit

struct DesignKeypadDock: View {
    @Binding var state: DesignModeState
    let layout: DesignPanelLayout
    let hapticsEnabled: Bool

    @ScaledMetric(relativeTo: .title2) private var regularKeyHeight: CGFloat = 60
    @ScaledMetric(relativeTo: .title2) private var phoneKeyHeight: CGFloat = 52
    @ScaledMetric(relativeTo: .title2) private var landscapeKeyHeight: CGFloat = 44

    private var decimalSeparator: String {
        Locale.current.decimalSeparator ?? "."
    }

    private var keyHeight: CGFloat {
        switch layout {
        case .regular:          return regularKeyHeight
        case .compactPortrait:  return min(phoneKeyHeight, 60)
        case .compactLandscape: return min(landscapeKeyHeight, 52)
        }
    }

    var body: some View {
        if let axis = state.activeAxis {
            VStack(spacing: layout == .compactLandscape ? 8 : 12) {
                DesignKeypadToolbar(
                    activeAxis: axis,
                    showsFieldArrows: layout != .compactLandscape,
                    onSelect: { state.beginEditing($0) },
                    onPrevious: { state.focusPrevious() },
                    onNext: { state.focusNext() },
                    onDone: { state.endEditing() }
                )

                readout(for: axis)

                DesignNumericKeypad(
                    arrangement: layout == .regular ? .threeColumns : .fourColumns,
                    decimalSeparator: decimalSeparator,
                    isDecimalEnabled: DesignKeypadInput.canInsertDecimal(
                        in: state.draft[axis],
                        decimalSeparator: decimalSeparator
                    ),
                    keyHeight: keyHeight,
                    onKey: { apply($0, to: axis) }
                )
            }
            .padding(layout == .compactLandscape ? 10 : 14)
            .designGlassSurface(cornerRadius: layout == .compactLandscape ? 24 : 30)
            .foregroundStyle(.white)
        }
    }

    private func readout(for axis: DesignAxis) -> some View {
        let text = state.draft[axis]
        let unit = state.draft.unit
        let axisState = state.draft.state(for: axis)

        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(axis.label.uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(.white.opacity(0.65))

                Spacer(minLength: 8)

                Text(text.isEmpty ? "0" : text)
                    .font(.system(size: layout == .compactLandscape ? 26 : 34, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(text.isEmpty ? .white.opacity(0.4) : .white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)

                Text(unit.symbol)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(axis.label) in \(unit.symbol)")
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

    private func apply(_ key: DesignKeypadInput.Key, to axis: DesignAxis) {
        let current = state.draft[axis]
        let updated = DesignKeypadInput.apply(
            key,
            to: current,
            decimalSeparator: decimalSeparator,
            maxFractionDigits: state.draft.unit.inputFractionDigits
        )
        guard updated != current else { return }
        state.draft[axis] = updated
        if hapticsEnabled {
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }
}
