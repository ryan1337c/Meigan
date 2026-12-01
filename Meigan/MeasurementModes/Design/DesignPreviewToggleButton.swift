//
//  DesignPreviewToggleButton.swift
//  Meigan
//
//  Hide / Show preview capsule for Design Mode. Sits directly below the HUD's Clear button,
//  right-aligned with it, by stacking under an invisible copy of Clear's layout.
//

import SwiftUI
import UIKit

struct DesignPreviewToggleButton: View {
    @Binding var isPreviewHidden: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Must match the top-controls row padding in `OverlaysView`.
    private static let rowHorizontalPadding: CGFloat = 16
    private static let rowTopPadding: CGFloat = 12
    private static let spacingBelowClear: CGFloat = 10

    private var isIconOnly: Bool { dynamicTypeSize.isAccessibilitySize }
    private var title: String { isPreviewHidden ? "Show preview" : "Hide preview" }
    private var symbol: String { isPreviewHidden ? "eye.slash" : "eye" }

    var body: some View {
        VStack(alignment: .trailing, spacing: Self.spacingBelowClear) {
            clearLayoutSpacer
            toggleButton
        }
        .padding(.horizontal, Self.rowHorizontalPadding)
        .padding(.top, Self.rowTopPadding)
    }

    /// Invisible stand-in with Clear's exact label and button style, so the toggle lines up at any text size.
    private var clearLayoutSpacer: some View {
        Button(action: {}) {
            Text("Clear All")
                .font(.callout.weight(.semibold))
                .frame(minWidth: 56, minHeight: 46)
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .hidden()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var toggleButton: some View {
        if isPreviewHidden {
            Button(action: toggle) { label }
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .controlSize(.regular)
                .modifier(PreviewToggleAccessibility(title: title, isPreviewHidden: isPreviewHidden))
        } else {
            Button(action: toggle) { label }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .modifier(PreviewToggleAccessibility(title: title, isPreviewHidden: isPreviewHidden))
        }
    }

    private var label: some View {
        Group {
            if isIconOnly {
                Image(systemName: symbol)
            } else {
                Label(title, systemImage: symbol)
                    .labelStyle(.titleAndIcon)
            }
        }
        .font(.callout.weight(.semibold))
        .foregroundStyle(isPreviewHidden ? Color.black : Color.white)
        .lineLimit(1)
        .frame(minWidth: isIconOnly ? 46 : 56, minHeight: 46)
        .contentShape(Rectangle())
    }

    private func toggle() {
        isPreviewHidden.toggle()
        let announcement = isPreviewHidden ? "Preview hidden" : "Preview shown"
        UIAccessibility.post(notification: .announcement, argument: announcement)
    }
}

/// VoiceOver label names the action; the value reports the current state.
private struct PreviewToggleAccessibility: ViewModifier {
    let title: String
    let isPreviewHidden: Bool

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(title)
            .accessibilityValue(isPreviewHidden ? "Preview hidden" : "Preview visible")
            .accessibilityHint("Toggles the ghost preview box. Placement still works.")
    }
}

#Preview {
    ZStack(alignment: .topTrailing) {
        Color.gray
        DesignPreviewToggleButton(isPreviewHidden: .constant(false))
    }
}
