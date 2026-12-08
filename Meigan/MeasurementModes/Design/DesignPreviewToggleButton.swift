//
//  DesignPreviewToggleButton.swift
//  Meigan
//
//  Icon-only Hide / Show preview control for Design Mode. VoiceOver still speaks
//  "Show preview" / "Hide preview". The live button and `slotReserve` share one
//  footprint so OverlaysView can hold space for it in the top chrome stack.
//

import SwiftUI
import UIKit

struct DesignPreviewToggleButton: View {
    @Binding var isPreviewHidden: Bool

    static let minTarget: CGFloat = 44

    static func symbolName(isPreviewHidden: Bool) -> String {
        isPreviewHidden ? "eye.slash" : "eye"
    }

    static func accessibilityTitle(isPreviewHidden: Bool) -> String {
        isPreviewHidden ? "Show preview" : "Hide preview"
    }

    private var title: String { Self.accessibilityTitle(isPreviewHidden: isPreviewHidden) }
    private var symbol: String { Self.symbolName(isPreviewHidden: isPreviewHidden) }

    var body: some View {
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

    /// Hidden stand-in with the same bordered control chrome as the live toggle.
    static var slotReserve: some View {
        Button(action: {}) {
            Image(systemName: "eye")
                .font(.callout.weight(.semibold))
                .frame(minWidth: minTarget, minHeight: minTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .hidden()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var label: some View {
        Image(systemName: symbol)
            .font(.callout.weight(.semibold))
            .foregroundStyle(isPreviewHidden ? Color.black : Color.white)
            .frame(minWidth: Self.minTarget, minHeight: Self.minTarget)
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
