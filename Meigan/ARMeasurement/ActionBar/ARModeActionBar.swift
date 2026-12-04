//
//  ARModeActionBar.swift
//  Meigan
//
//  The single bottom action bar shared by every measurement mode. It is created once and stays
//  mounted: modes only change `ARModeActionBarState`, so the plus, screenshot, delete and
//  Start Scan buttons never remount (no blink) and slide smoothly when one appears or hides.
//

import SwiftUI

struct ARModeActionBar: View {
    enum Placement {
        /// Phones: one centered row above the footer.
        case bottomRow
        /// Large screens: a column on the trailing edge.
        case sideColumn
    }

    let placement: Placement
    let state: ARModeActionBarState
    let actions: ARModeActionBarActions

    var body: some View {
        switch placement {
        case .bottomRow:
            ARModeActionBarLayout(axis: .row) {
                deleteButton
                placeButton
                startScanSlot
                screenshotButton
            }
            .padding(.horizontal, 16)
            .animation(.easeInOut(duration: 0.22), value: state.slotSignature)
        case .sideColumn:
            ARModeActionBarLayout(axis: .column) {
                screenshotButton
                placeButton
                deleteButton
            }
            .animation(.easeInOut(duration: 0.22), value: state.slotSignature)
        }
    }

    // MARK: - Buttons

    private var placeButton: some View {
        Button(action: actions.place) {
            Image(systemName: state.placeIcon)
                .font(.system(size: 80, weight: .regular))
                .foregroundStyle(.white)
                .frame(width: 100, height: 100)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!state.placeEnabled)
        .modifier(DimWhenDisabled(isEnabled: state.placeEnabled))
        .accessibilityLabel(state.placeAccessibilityLabel)
        .overlay(alignment: placement == .sideColumn ? .bottom : .top) { placementHint }
        .animation(.easeInOut(duration: 0.16), value: state.placementHint)
        .modifier(SlotVisibility(isVisible: state.showsPlace))
    }

    @ViewBuilder
    private var placementHint: some View {
        if let hint = state.placementHint {
            let sideOffset: CGFloat = placement == .sideColumn ? 36 : -36
            Text(hint)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color(red: 0.92, green: 0.28, blue: 0.25).opacity(0.9)))
                .fixedSize()
                .offset(y: sideOffset)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    private var screenshotButton: some View {
        Button(action: actions.screenshot) {
            Image(systemName: state.screenshotIcon)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!state.screenshotEnabled)
        .modifier(DimWhenDisabled(isEnabled: state.screenshotEnabled))
        .accessibilityLabel("Screenshot")
        .padding(10)
        .background(.thinMaterial)
        .cornerRadius(20)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .layoutValue(key: ARModeActionSlotVisibleKey.self, value: true)
    }

    private var deleteButton: some View {
        Button(action: actions.delete) {
            Label("Delete", systemImage: "trash")
                .labelStyle(.titleAndIcon)
                .font(.headline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
                .designGlassSurface(cornerRadius: 28)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Delete selected design item")
        .modifier(SlotVisibility(isVisible: state.showsDelete))
    }

    private var startScanSlot: some View {
        ARModeStartScanButton(
            isReady: state.startScanReady,
            isBusy: state.startScanBusy,
            action: actions.startScan
        )
        .modifier(SlotVisibility(isVisible: state.showsStartScan, isFlexible: true))
    }
}

// MARK: - Modifiers

/// Fades a button to its disabled look. Dimming waits a moment so the brief "no target" gap that
/// follows a mode switch doesn't flash the button; re-enabling is immediate.
private struct DimWhenDisabled: ViewModifier {
    let isEnabled: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isEnabled ? 1 : 0.45)
            .animation(
                isEnabled ? .easeOut(duration: 0.15) : .easeIn(duration: 0.2).delay(0.25),
                value: isEnabled
            )
    }
}

/// Keeps a hidden slot mounted: invisible, non-interactive, hidden from VoiceOver, and ignored by the layout.
private struct SlotVisibility: ViewModifier {
    let isVisible: Bool
    var isFlexible = false

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .allowsHitTesting(isVisible)
            .accessibilityHidden(!isVisible)
            .layoutValue(key: ARModeActionSlotVisibleKey.self, value: isVisible)
            .layoutValue(key: ARModeActionSlotFlexibleKey.self, value: isFlexible)
    }
}
