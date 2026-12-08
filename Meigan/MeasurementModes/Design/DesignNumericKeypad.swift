//
//  DesignNumericKeypad.swift
//  Meigan
//
//  Large numeric key grid for the docked Design Mode keypad. Replaces the system
//  keyboard (on iPad `.decimalPad` still shows the full keyboard).
//

import SwiftUI

struct DesignNumericKeypad: View {
    enum Arrangement {
        /// Phone-style 3 × 4 grid: `. 0 ⌫` on the last row.
        case threeColumns
        /// Short 4 × 3 grid for tight heights: `⌫`, `.`, `0` in the fourth column.
        case fourColumns
        /// Two wide rows (`1…6`, `7 8 9 0 . ⌫`) for landscape phones, where height is scarce.
        case sixColumns
    }

    private enum Cell: Hashable {
        case digit(Character)
        case decimal
        case delete
    }

    let arrangement: Arrangement
    let decimalSeparator: String
    let isDecimalEnabled: Bool
    let keyHeight: CGFloat
    let onKey: (DesignKeypadInput.Key) -> Void

    private var rows: [[Cell]] {
        switch arrangement {
        case .threeColumns:
            return [
                [.digit("1"), .digit("2"), .digit("3")],
                [.digit("4"), .digit("5"), .digit("6")],
                [.digit("7"), .digit("8"), .digit("9")],
                [.decimal, .digit("0"), .delete]
            ]
        case .fourColumns:
            return [
                [.digit("1"), .digit("2"), .digit("3"), .delete],
                [.digit("4"), .digit("5"), .digit("6"), .decimal],
                [.digit("7"), .digit("8"), .digit("9"), .digit("0")]
            ]
        case .sixColumns:
            return [
                [.digit("1"), .digit("2"), .digit("3"), .digit("4"), .digit("5"), .digit("6")],
                [.digit("7"), .digit("8"), .digit("9"), .digit("0"), .decimal, .delete]
            ]
        }
    }

    private var spacing: CGFloat { keyHeight >= 52 ? 10 : 6 }

    var body: some View {
        VStack(spacing: spacing) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: spacing) {
                    ForEach(row, id: \.self) { cell in
                        key(for: cell)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func key(for cell: Cell) -> some View {
        switch cell {
        case .digit(let digit):
            keyButton(accessibilityLabel: String(digit), action: { onKey(.digit(digit)) }) {
                Text(String(digit))
            }
        case .decimal:
            keyButton(
                accessibilityLabel: "Decimal point",
                isEnabled: isDecimalEnabled,
                isFunctionKey: true,
                action: { onKey(.decimal) }
            ) {
                Text(decimalSeparator)
            }
        case .delete:
            keyButton(accessibilityLabel: "Delete", isFunctionKey: true, action: { onKey(.delete) }) {
                Image(systemName: "delete.left")
            }
        }
    }

    private func keyButton<Label: View>(
        accessibilityLabel: String,
        isEnabled: Bool = true,
        isFunctionKey: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: keyHeight * 0.26, style: .continuous)
        let fill: Double = isEnabled ? (isFunctionKey ? 0.09 : 0.17) : 0.05
        return Button(action: action) {
            label()
                .font(.system(size: keyHeight * 0.45, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(Color.white.opacity(isEnabled ? 1 : 0.25))
                .frame(maxWidth: .infinity)
                .frame(height: keyHeight)
                .background(shape.fill(Color.white.opacity(fill)))
                .contentShape(shape)
        }
        .buttonStyle(DesignKeyPressStyle())
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct DesignKeyPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? 0.18 : 0)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}
