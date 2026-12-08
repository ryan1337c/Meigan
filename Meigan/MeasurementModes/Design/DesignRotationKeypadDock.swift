//
//  DesignRotationKeypadDock.swift
//  Meigan
//
//  Docked keypad for typing Pitch / Yaw / Roll in degrees: the same toolbar and key grid
//  as the dimension keypad, plus a ± key for negative angles.
//

import SwiftUI
import UIKit

struct DesignRotationKeypadDock: View {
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
        if let axis = state.rotation.activeAxis {
            VStack(spacing: layout == .regular ? 12 : 4) {
                DesignKeypadToolbar(
                    fields: DesignRotationAxis.allCases,
                    activeField: axis,
                    label: { $0.label },
                    showsFieldArrows: layout == .regular,
                    onSelect: { state.beginEditing($0) },
                    onDone: { state.endEditing() }
                ) {
                    if layout == .compactPortrait {
                        HStack(spacing: 6) {
                            signButton
                            DesignKeypadInlineReadout(
                                text: state.rotation.text,
                                unitSymbol: "°",
                                accessibilityLabel: "\(axis.label) in degrees"
                            )
                        }
                    }
                }

                if layout != .compactPortrait {
                    readout(for: axis)
                }


                DesignNumericKeypad(
                    arrangement: Self.arrangement(for: layout),
                    decimalSeparator: decimalSeparator,
                    isDecimalEnabled: DesignKeypadInput.canInsertDecimal(
                        in: state.rotation.text,
                        decimalSeparator: decimalSeparator
                    ),
                    keyHeight: keyHeight,
                    onKey: { key in
                        state.rotation.apply(key, decimalSeparator: decimalSeparator)
                        selectionHaptic()
                    }
                )
            }
            .designDockSurface(layout: layout)
        }
    }

    private func readout(for axis: DesignRotationAxis) -> some View {
        let text = state.rotation.text
        let range = axis.degreeRange

        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(axis.label.uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(.white.opacity(0.65))
                Text("\(Int(range.lowerBound))° to \(Int(range.upperBound))°")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.5))
            }

            Spacer(minLength: 8)

            Button {
                state.rotation.toggleSign(decimalSeparator: decimalSeparator)
                selectionHaptic()
            } label: {
                Text("±")
                    .font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.white.opacity(0.14)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Toggle negative")

            Text(text.isEmpty ? "0" : text)
                .font(.system(size: layout == .regular ? 34 : 26, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(text.isEmpty ? .white.opacity(0.4) : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityLabel("\(axis.label) in degrees")
                .accessibilityValue(text.isEmpty ? "empty" : text)

            Text("°")
                .font(.body.weight(.medium))
                .foregroundStyle(.white.opacity(0.6))
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 8)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
        }
    }

    private func selectionHaptic() {
        if hapticsEnabled {
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    private var signButton: some View {
        Button {
            state.rotation.toggleSign(decimalSeparator: decimalSeparator)
            selectionHaptic()
        } label: {
            Text("±")
                .font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.white.opacity(0.14)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Toggle negative")
    }
}
