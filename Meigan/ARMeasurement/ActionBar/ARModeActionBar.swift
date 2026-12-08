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
    /// `.standard` everywhere except short landscape windows, which pass `.condensed`.
    var scale: ARModeActionBarScale = .standard

    var body: some View {
        switch placement {
        case .bottomRow:
            ARModeActionBarLayout(axis: .row, rowHeight: scale.placeFrame, columnSpacing: scale.spacing) {
                resetButton
                deleteButton
                undoButton
                placeButton
                startScanSlot
                screenshotButton
            }
            .padding(.horizontal, 16)
            .animation(.easeInOut(duration: 0.22), value: state.slotSignature)
        case .sideColumn:
            ARModeActionBarLayout(axis: .column, rowHeight: scale.placeFrame, columnSpacing: scale.spacing) {
                screenshotButton
                placeButton
                deleteButton
                undoButton
                resetButton
            }
            .animation(.easeInOut(duration: 0.22), value: state.slotSignature)
        }
    }

    // MARK: - Buttons

    private var placeButton: some View {
        Button(action: actions.place) {
            Image(systemName: state.placeIcon)
                .font(.system(size: scale.placeSymbol, weight: .regular))
                .foregroundStyle(.white)
                .frame(
                    width: scale.placeFrame,
                    height: scale.placeFrame
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!state.placeEnabled)
        .modifier(DimWhenDisabled(isEnabled: state.placeEnabled))
        .accessibilityLabel(state.placeAccessibilityLabel)
        .overlay(alignment: placement == .sideColumn ? .bottom : .top) { placementHint }
        .animation(.easeInOut(duration: 0.16), value: state.placementHint)
        .modifier(SlotVisibility(isVisible: state.showsPlace, isCentered: state.centersPlace))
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
                .font(.system(size: scale.glyph, weight: .semibold))
                .foregroundStyle(.white)
                .frame(
                    width: scale.glyphFrame,
                    height: scale.glyphFrame
                )
                .contentShape(RoundedRectangle(cornerRadius: scale.cameraCorner, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!state.screenshotEnabled)
        .modifier(DimWhenDisabled(isEnabled: state.screenshotEnabled))
        .accessibilityLabel("Camera")
        .accessibilityHint("Takes a screenshot of the scene")
        .padding(scale.padding)
        .background(.thinMaterial)
        .cornerRadius(scale.cameraCorner)
        .contentShape(RoundedRectangle(cornerRadius: scale.cameraCorner, style: .continuous))
        .layoutValue(key: ARModeActionSlotVisibleKey.self, value: true)
    }

    /// Icon-only glass buttons. Delete, Undo and Reset share one footprint (the bottom row uses
    /// the slimmer `rowSide…` metrics so two fit beside the plus).
    private func sideButton(
        icon: String,
        label: String,
        hint: String,
        isVisible: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let inRow = placement == .bottomRow
        let frame = inRow ? ARModeActionBarMetrics.rowSideGlyphFrame : scale.glyphFrame
        let padding = inRow ? ARModeActionBarMetrics.rowSidePadding : scale.padding
        return Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: scale.glyph, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: frame, height: frame)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .padding(padding)
        .designGlassSurface(cornerRadius: (frame + padding * 2) / 2)
        .contentShape(Circle())
        .accessibilityLabel(label)
        .accessibilityHint(hint)
        .modifier(SlotVisibility(isVisible: isVisible))
    }

    private var deleteButton: some View {
        sideButton(
            icon: "trash", label: "Delete", hint: "Deletes the selected design item",
            isVisible: state.showsDelete, action: actions.delete
        )
    }

    private var undoButton: some View {
        sideButton(
            icon: "arrow.uturn.backward", label: "Undo", hint: "Not available yet",
            isVisible: state.showsUndo, action: actions.undo
        )
    }

    private var resetButton: some View {
        sideButton(
            icon: "arrow.counterclockwise", label: "Reset", hint: "Not available yet",
            isVisible: state.showsReset, action: actions.reset
        )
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
    var isCentered = false

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .allowsHitTesting(isVisible)
            .accessibilityHidden(!isVisible)
            .layoutValue(key: ARModeActionSlotVisibleKey.self, value: isVisible)
            .layoutValue(key: ARModeActionSlotFlexibleKey.self, value: isFlexible)
            .layoutValue(key: ARModeActionSlotCenteredKey.self, value: isCentered)
    }
}
