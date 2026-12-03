//
//  DesignCompactDimensionsCard.swift
//  Meigan
//
//  iPhone Design card: shape-parameter selector (with values), compact shape menu,
//  unit menu, collapse, and steppers (+ slider in portrait) for one parameter at a time,
//  sized to stay below the reticle. While editing a placed item, a Size / Rotate toggle
//  swaps in the Pitch / Yaw / Roll controls.
//

import SwiftUI

struct DesignCompactDimensionsCard: View {
    @Binding var state: DesignModeState
    let showsSlider: Bool
    let hapticsEnabled: Bool
    let onCollapse: () -> Void

    private var activeParameter: DesignShapeParameterDescriptor {
        let schema = state.activeParameterSchema
        return schema.first { $0.id == state.selectedAxis } ?? schema[0]
    }

    var body: some View {
        let parameter = activeParameter

        VStack(spacing: 10) {
            if state.isEditingSelectedItem {
                HStack(spacing: 6) {
                    Text("Editing item")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer(minLength: 0)
                    if state.isEditDimensionsBlocked {
                        Text("Doesn't fit here")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.55))
                    }
                    editModeToggle
                }
                .padding(.horizontal, 4)
            }

            if state.isEditingSelectedItem && state.isShowingRotation {
                DesignCompactRotationControls(state: $state, hapticsEnabled: hapticsEnabled) {
                    collapseButton
                }
            } else {
                HStack(spacing: 6) {
                    if !state.isEditingSelectedItem {
                        DesignCompactShapeMenu(
                            selectedKind: state.selectedShapeKind,
                            onSelect: { state.selectShapeKind($0) }
                        )
                    }
                    parameterSelector
                    unitMenu
                    collapseButton
                }

                DesignAxisStepperControl(
                    draft: $state.draft,
                    parameter: parameter,
                    isEditing: state.activeAxis == parameter.id,
                    showsSlider: showsSlider,
                    valueFontSize: 32,
                    hapticsEnabled: hapticsEnabled,
                    onEditValue: { state.beginEditing(parameter.id) }
                )
            }

            if !state.isShowingRotation, case .invalid(let error) = state.draft.state(for: parameter.id) {
                Text(error.message(unit: state.draft.unit))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.55))
            }
        }
        .padding(12)
        .designGlassSurface(cornerRadius: 26)
        .foregroundStyle(.white)
    }

    private var parameterSelector: some View {
        let selectedID = activeParameter.id
        return HStack(spacing: 2) {
            ForEach(state.activeParameterSchema) { parameter in
                let isSelected = parameter.id == selectedID
                let text = state.draft[parameter.id]
                Button {
                    state.selectedAxis = parameter.id
                    if state.activeAxis != nil { state.beginEditing(parameter.id) }
                } label: {
                    VStack(spacing: 1) {
                        Text(parameter.label.uppercased())
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(isSelected ? 0.85 : 0.6))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(text.isEmpty ? "–" : text)
                            .font(.callout.weight(.semibold).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(Color.accentColor)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(parameter.label)
                .accessibilityValue(text.isEmpty ? "empty" : "\(text) \(state.draft.unit.symbol)")
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.1))
        )
    }

    /// Size / Rotate switch for a selected item.
    private var editModeToggle: some View {
        HStack(spacing: 2) {
            modeButton(systemImage: "ruler", label: "Size", isRotation: false)
            modeButton(systemImage: "rotate.3d", label: "Rotate", isRotation: true)
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.1)))
    }

    private func modeButton(systemImage: String, label: String, isRotation: Bool) -> some View {
        let isSelected = state.isShowingRotation == isRotation
        return Button {
            state.endEditing()
            state.isShowingRotation = isRotation
        } label: {
            Image(systemName: systemImage)
                .font(.footnote.weight(.semibold))
                .frame(width: 40, height: 32)
                .background {
                    if isSelected { Capsule().fill(Color.accentColor) }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var unitMenu: some View {
        Menu {
            ForEach(DesignInputUnit.allCases) { unit in
                Button {
                    state.draft.switchUnit(to: unit)
                } label: {
                    if unit == state.draft.unit {
                        Label(unit.symbol, systemImage: "checkmark")
                    } else {
                        Text(unit.symbol)
                    }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text(state.draft.unit.symbol)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(minWidth: 52, minHeight: 44)
            .background(Capsule().fill(Color.white.opacity(0.14)))
            .contentShape(Capsule())
        }
        .accessibilityLabel("Unit, \(state.draft.unit.symbol)")
    }

    private var collapseButton: some View {
        Button(action: onCollapse) {
            Image(systemName: "chevron.down")
                .font(.footnote.weight(.bold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.white.opacity(0.12)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Collapse dimensions panel")
    }
}
