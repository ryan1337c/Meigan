//
//  DesignFitWarningBanner.swift
//  Meigan
//
//  Compact "Doesn't fit here" capsule. Sits just above the iPhone inspector card or
//  collapsed handle and moves with it. iPad keeps the in-panel label and the plus hint.
//

import SwiftUI

struct DesignFitWarningBanner: View {
    static let spacing: CGFloat = 8
    static let message = ARModeActionBarState.placementBlockedHint

    var body: some View {
        Text(Self.message)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color(red: 0.92, green: 0.28, blue: 0.25).opacity(0.9)))
            .fixedSize()
            .accessibilityLabel(Self.message)
    }
}
