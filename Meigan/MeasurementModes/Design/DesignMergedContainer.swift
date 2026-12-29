//
//  DesignMergedContainer.swift
//  Meigan
//
//  Portrait phones: one glass container docked on the mode tab bar that holds the Design
//  inspector and, at its bottom, the shared action row.
//
//  The action row is NOT drawn here. `ARModeActionBar` stays mounted in `OverlaysView` (so
//  Ruler, Flatten and Identify keep the same plus and camera in the same spot, and switching
//  modes never remounts them). This view reserves that row's footprint at the bottom of its
//  glass and sits underneath `OverlaysView` in the z-order, so the buttons render on the glass.
//
//  Height: the container is exactly as tall as its content plus that reserved row, and never
//  more than one third of the screen (`DesignMergedLayout`). Expanded, it grows upward from the
//  fixed action row; collapsed, the whole glass shrinks downward to the summary plus the row.
//  Content that does not fit under the cap scrolls inside it.
//

import SwiftUI

struct DesignMergedContainer: View {
    @Binding var state: DesignModeState
    let hapticsEnabled: Bool
    /// Full screen height (safe-area insets added back), for the one-third cap.
    let screenHeight: CGFloat

    static let cornerRadius: CGFloat = 26
    private static let swipeThreshold: CGFloat = 12

    private var isExpanded: Bool { state.isPanelExpanded }
    @State private var contentHeight: CGFloat = 0

    /// Height available above the shared action row.
    private var contentCap: CGFloat {
        DesignMergedLayout.contentCap(
            screenHeight: screenHeight,
            actionRowReserve: DesignTopChromeLayout.actionRowReserve
        )
    }

    var body: some View {
        // The warning rides just above the container's actual top edge in both states.
        VStack(spacing: DesignFitWarningBanner.spacing) {
            if state.showsJoystick {
                joystickRow
                    .transition(.opacity)
            } else {
                fitWarning
            }
            container
        }
        .animation(DesignDimensionsPanel.panelAnimation, value: state.showsCompactFitWarning)
    }

    @ViewBuilder
    private var fitWarning: some View {
        if state.showsCompactFitWarning {
            DesignFitWarningBanner()
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
        }
    }

    /// The warning shares the joystick's row, so it can appear mid-push without moving the joystick.
    private var joystickRow: some View {
        HStack(alignment: .bottom, spacing: DesignFitWarningBanner.spacing) {
            Spacer(minLength: 0)
            fitWarning
                .dynamicTypeSize(...DesignJoystickLayout.largestWarningTextSize)
            Spacer(minLength: 0)
            DesignJoystickView(deflection: $state.joystickDeflection)
        }
        .padding(.horizontal, DesignJoystickLayout.portraitEdgePadding)
    }

    private var container: some View {
        VStack(spacing: 0) {
            cappedContent

            // Where the shared action row sits (drawn by OverlaysView, above this glass).
            Color.clear
                .frame(height: DesignTopChromeLayout.actionRowReserve)
                .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) { grabber }
        .designGlassSurface(in: DesignTopRoundedShape(radius: Self.cornerRadius))
        .foregroundStyle(.white)
        .animation(DesignDimensionsPanel.panelAnimation, value: contentHeight)
    }

    /// The content at its natural height, capped at `contentCap`; taller content scrolls.
    ///
    /// A flexible child (ScrollView, or a `maxHeight` frame around one) would take all the
    /// height it is offered, which is what kept the glass tall when collapsed. So the content
    /// is measured at its ideal height, and the slot around it is given an explicit height:
    /// the ideal height, or the cap when the content is taller.
    private var cappedContent: some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: DesignMergedContentHeightKey.self, value: proxy.size.height)
                }
            )
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .overlay(alignment: .bottom) {
                if contentHeight > contentCap {
                    ScrollView(showsIndicators: false) { content }
                } else {
                    content
                }
            }
            .frame(height: contentHeight > 0 ? min(contentHeight, contentCap) : nil, alignment: .bottom)
            .clipped()
            .onPreferenceChange(DesignMergedContentHeightKey.self) { contentHeight = $0 }
    }

    @ViewBuilder
    private var content: some View {
        if state.isKeypadOpen {
            keypad
                .padding(.top, DesignMergedLayout.grabberHeight)
                .transition(.opacity)
        } else if isExpanded {
            DesignMergedInspector(state: $state, hapticsEnabled: hapticsEnabled)
                .padding(.top, DesignMergedLayout.grabberHeight)
                .transition(.opacity)
        } else {
            summaryRow
                .padding(.top, 6)
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private var keypad: some View {
        if state.rotation.activeAxis != nil {
            DesignRotationKeypadDock(state: $state, layout: .compactPortrait, hapticsEnabled: hapticsEnabled)
        } else {
            DesignKeypadDock(state: $state, layout: .compactPortrait, hapticsEnabled: hapticsEnabled)
        }
    }

    // MARK: - Grabber

    /// Drawn over the top of the glass, so it costs no height of its own.
    private var grabber: some View {
        Button(action: toggle) {
            Capsule()
                .fill(Color.white.opacity(0.35))
                .frame(width: 36, height: 5)
                .padding(.top, 6)
                .frame(maxWidth: .infinity, minHeight: DesignMergedLayout.grabberHeight, alignment: .top)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isExpanded ? "Collapse dimensions panel" : "Expand dimensions panel")
        .simultaneousGesture(
            DragGesture(minimumDistance: Self.swipeThreshold).onEnded { drag in
                let down = drag.translation.height > Self.swipeThreshold
                let up = drag.translation.height < -Self.swipeThreshold
                if down, isExpanded { toggle() }
                if up, !isExpanded { toggle() }
            }
        )
    }

    private func toggle() {
        withAnimation(DesignDimensionsPanel.panelAnimation) {
            state.setPanelExpanded(!isExpanded)
        }
    }

    // MARK: - Collapsed summary

    private var summaryRow: some View {
        let schema = state.activeParameterSchema
        let spoken = schema
            .map { "\($0.label) \(state.draft[$0.id].isEmpty ? "empty" : state.draft[$0.id])" }
            .joined(separator: ", ") + " \(state.draft.unit.symbol)"

        return Button(action: toggle) {
            ZStack {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    ForEach(Array(schema.enumerated()), id: \.element.id) { index, parameter in
                        if index > 0 {
                            Text("·").foregroundStyle(.white.opacity(0.4))
                        }
                        Text(String(parameter.label.prefix(1)))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.6))
                        Text(state.draft[parameter.id].isEmpty ? "–" : state.draft[parameter.id])
                            .font(.title3.weight(.semibold).monospacedDigit())
                    }
                    Text(state.draft.unit.symbol)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 56)

                HStack {
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up")
                        .font(.body.weight(.semibold))
                        .frame(width: DesignMergedLayout.summaryHeight, height: DesignMergedLayout.summaryHeight)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
            }
            .frame(maxWidth: .infinity, minHeight: DesignMergedLayout.summaryHeight)
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Expand dimensions panel")
        .accessibilityValue(spoken)
    }
}

private struct DesignMergedContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
