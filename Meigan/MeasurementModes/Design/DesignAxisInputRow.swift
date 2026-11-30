//
//  DesignAxisInputRow.swift
//  Meigan
//
//  Tappable, keyboard-free dimension field for the Design Mode side panel.
//

import SwiftUI

struct DesignAxisInputRow: View {
    let axis: DesignAxis
    let text: String
    let unit: DesignInputUnit
    let axisState: DesignAxisState
    let isActive: Bool
    let onTap: () -> Void

    var body: some View {
        let isInvalid = axisState.isInvalid

        VStack(alignment: .leading, spacing: 3) {
            Text(axis.label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.75))

            HStack(spacing: 4) {
                Text(text.isEmpty ? "0" : text)
                    .font(.callout.monospacedDigit().weight(.medium))
                    .foregroundStyle(text.isEmpty ? .white.opacity(0.38) : .white)

                if isActive {
                    DesignFieldCaret()
                }

                Spacer(minLength: 0)

                Text(unit.symbol)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.black.opacity(0.28))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isInvalid
                            ? Color.red.opacity(0.9)
                            : (isActive ? Color.white.opacity(0.85) : Color.white.opacity(0.2)),
                        lineWidth: (isInvalid || isActive) ? 1.5 : 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onTapGesture(perform: onTap)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(axis.label) in \(unit.symbol)")
            .accessibilityValue(text.isEmpty ? "empty" : text)
            .accessibilityAddTraits(isActive ? [.isSelected] : [])
            .accessibilityHint("Shows the numeric keypad")

            if case .invalid(let error) = axisState {
                Text(error.message(unit: unit))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct DesignFieldCaret: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.53)) { context in
            let visible = Int(context.date.timeIntervalSinceReferenceDate / 0.53) % 2 == 0
            RoundedRectangle(cornerRadius: 0.5)
                .fill(Color.white)
                .frame(width: 1.5, height: 16)
                .opacity(visible ? 1 : 0)
        }
        .accessibilityHidden(true)
    }
}
