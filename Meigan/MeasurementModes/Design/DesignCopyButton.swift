//
//  DesignCopyButton.swift
//  Meigan
//
//  Copies the selected Design Item or Design Assembly so the preview becomes the copy. Takes no space unless
//  there is something to copy. Shared by every panel layout.
//

import SwiftUI
import UIKit

struct DesignCopyButton: View {
    @Binding var state: DesignModeState
    let hapticsEnabled: Bool

    static let symbolName = "doc.on.doc"

    var body: some View {
        if state.canCopySelection {
            Button {
                state.copySelection()
                if hapticsEnabled {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            } label: {
                Image(systemName: Self.symbolName)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: DesignInspectorStyle.minTarget, height: DesignInspectorStyle.minTarget)
                    .background(Circle().fill(Color.white.opacity(0.12)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(state.selectedAssembly == nil ? "Copy item" : "Copy assembly")
            .accessibilityHint("Previews a copy to place with the plus button")
        }
    }
}
