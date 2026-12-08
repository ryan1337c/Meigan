//
//  DesignKeypadInlineReadout.swift
//  Meigan
//
//  The typed value shown inside the keypad toolbar row of the portrait merged container, so
//  the keypad needs no separate readout row and fits the one-third height cap.
//

import SwiftUI

struct DesignKeypadInlineReadout: View {
    let text: String
    let unitSymbol: String
    let accessibilityLabel: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(text.isEmpty ? "0" : text)
                .font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(text.isEmpty ? .white.opacity(0.4) : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(unitSymbol)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white.opacity(0.6))
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(minWidth: 44)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(text.isEmpty ? "empty" : text)
    }
}
