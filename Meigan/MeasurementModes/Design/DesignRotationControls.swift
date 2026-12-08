//
//  DesignRotationControls.swift
//  Meigan
//
//  Pitch / Yaw / Roll controls for the selected Design Item: a tappable degree value
//  (opens the docked keypad) with a slider per axis, and a Reset upright button.
//  `DesignRotationSection` lists all three axes (iPad Rotation tab); `DesignCompactRotationControls`
//  shows one axis at a time (iPhone card).
//

import SwiftUI
import UIKit

/// One axis: degree value (tap to type) above a slider.
struct DesignRotationAxisControl: View {
    @Binding var editor: DesignRotationEditorState
    let axis: DesignRotationAxis
    let valueFontSize: CGFloat
    let onEditValue: () -> Void
    var isCompact = false

    private var isTyping: Bool { editor.activeAxis == axis }
    private var valueText: String {
        isTyping ? (editor.text.isEmpty ? "0" : editor.text) : DesignRotationDegrees.format(editor.degrees[axis])
    }

    var body: some View {
        VStack(spacing: 4) {
            Button(action: onEditValue) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(valueText)
                        .font(.system(size: valueFontSize, weight: .semibold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if isTyping {
                        DesignEditingCaret(height: valueFontSize * 0.8)
                    }
                    Text("°")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(axis.label) in degrees")
            .accessibilityValue(valueText)
            .accessibilityHint("Opens the number pad")
            .accessibilityAddTraits(isTyping ? [.isSelected] : [])

            Slider(
                value: Binding(
                    get: { editor.degrees[axis] },
                    set: { editor.setSliderValue($0, for: axis) }
                ),
                in: axis.degreeRange,
                step: 1,
                onEditingChanged: { editor.setSliderActive($0) }
            )
            .tint(Color(red: 0.35, green: 0.78, blue: 0.98))
            .controlSize(isCompact ? .mini : .regular)
            .accessibilityLabel("\(axis.label) slider")
            .accessibilityValue("\(valueText) degrees")
        }
    }
}

struct DesignResetUprightButton: View {
    @Binding var editor: DesignRotationEditorState
    let hapticsEnabled: Bool
    var isIconOnly = false

    var body: some View {
        Button {
            editor.resetUpright()
            if hapticsEnabled {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        } label: {
            if isIconOnly {
                Image(systemName: "arrow.uturn.backward")
                    .font(.footnote.weight(.bold))
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.white.opacity(0.12)))
                    .contentShape(Circle())
            } else {
                Label("Reset upright", systemImage: "arrow.uturn.backward")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 32)
                    .background(Capsule().fill(Color.white.opacity(0.14)))
                    .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
        .disabled(editor.degrees.isUpright)
        .opacity(editor.degrees.isUpright ? 0.45 : 1)
        .frame(minHeight: 44)
        .accessibilityLabel("Reset upright")
        .accessibilityHint("Clears pitch and roll")
    }
}

/// iPad Rotation tab: all three axes with Reset upright (the tab bar already names the section).
struct DesignRotationSection: View {
    @Binding var state: DesignModeState
    let hapticsEnabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Spacer(minLength: 4)
                DesignResetUprightButton(editor: $state.rotation, hapticsEnabled: hapticsEnabled)
            }

            ForEach(DesignRotationAxis.allCases) { axis in
                VStack(alignment: .leading, spacing: 0) {
                    Text(axis.label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    DesignRotationAxisControl(
                        editor: $state.rotation,
                        axis: axis,
                        valueFontSize: 22,
                        onEditValue: { state.beginEditing(axis) }
                    )
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.black.opacity(0.22))
                )
            }
        }
    }
}

/// iPhone card: Pitch / Yaw / Roll selector, Reset upright, and one axis control.
struct DesignCompactRotationControls<Leading: View>: View {
    @Binding var state: DesignModeState
    let hapticsEnabled: Bool
    /// Placed before the axis selector (the portrait container puts its Size / Rotate toggle here).
    @ViewBuilder var leading: Leading
    /// Portrait merged container: tighter gap and a thinner slider.
    var isCompact = false

    var body: some View {
        let axis = state.rotation.selectedAxis

        VStack(spacing: isCompact ? 2 : 8) {
            HStack(spacing: 6) {
                leading
                axisSelector
                DesignResetUprightButton(editor: $state.rotation, hapticsEnabled: hapticsEnabled, isIconOnly: true)
            }
            DesignRotationAxisControl(
                editor: $state.rotation,
                axis: axis,
                valueFontSize: isCompact ? 30 : 32,
                onEditValue: { state.beginEditing(axis) },
                isCompact: isCompact
            )
        }
    }

    private var axisSelector: some View {
        HStack(spacing: 2) {
            ForEach(DesignRotationAxis.allCases) { axis in
                let isSelected = axis == state.rotation.selectedAxis
                Button {
                    state.rotation.selectedAxis = axis
                    if state.rotation.activeAxis != nil { state.beginEditing(axis) }
                } label: {
                    VStack(spacing: 1) {
                        Text(axis.label.uppercased())
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(
                                isSelected ? DesignInspectorStyle.activeLabelOpacity : DesignInspectorStyle.inactiveLabelOpacity
                            ))
                        Text(DesignRotationDegrees.format(state.rotation.degrees[axis]) + "°")
                            .font(.callout.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(
                                isSelected ? DesignInspectorStyle.activeValueOpacity : DesignInspectorStyle.inactiveValueOpacity
                            ))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity, minHeight: DesignInspectorStyle.minTarget)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: DesignInspectorStyle.controlCorner, style: .continuous)
                                .fill(DesignInspectorStyle.activeFill)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(axis.label)
                .accessibilityValue("\(DesignRotationDegrees.format(state.rotation.degrees[axis])) degrees")
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: DesignInspectorStyle.trackCorner, style: .continuous)
                .fill(DesignInspectorStyle.trackFill)
        )
    }
}

extension DesignCompactRotationControls where Leading == EmptyView {
    init(state: Binding<DesignModeState>, hapticsEnabled: Bool) {
        self.init(state: state, hapticsEnabled: hapticsEnabled) { EmptyView() }
    }
}
