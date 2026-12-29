//
//  DesignCompactFieldControls.swift
//  Meigan
//
//  The iPhone field picker (Width / Depth / Height ...) and unit menu, shared by the
//  landscape card and the portrait merged container.
//

import SwiftUI

extension DesignModeState {
    /// The parameter the compact controls are editing (falls back to the first).
    var activeParameterDescriptor: DesignShapeParameterDescriptor {
        let schema = activeParameterSchema
        return schema.first { $0.id == selectedAxis } ?? schema[0]
    }
}

/// Field picker: the active parameter is a solid accent chip with full-strength text;
/// inactive ones sit on a darker track with dimmed text. A dimension the selected assembly can't
/// change can still be picked, to see why.
struct DesignCompactFieldSelector: View {
    @Binding var state: DesignModeState

    var body: some View {
        let selectedID = state.activeParameterDescriptor.id
        return HStack(spacing: 2) {
            ForEach(state.activeParameterSchema) { parameter in
                let isSelected = parameter.id == selectedID
                let text = state.activeDraft[parameter.id]
                Button {
                    state.selectedAxis = parameter.id
                    if state.activeAxis != nil { state.beginEditing(parameter.id) }
                } label: {
                    VStack(spacing: 1) {
                        Text(parameter.label.uppercased())
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(
                                isSelected ? DesignInspectorStyle.activeLabelOpacity : DesignInspectorStyle.inactiveLabelOpacity
                            ))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(text.isEmpty ? "–" : text)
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
                .accessibilityLabel(state.selectedAssembly == nil ? parameter.label : "Overall \(parameter.label.lowercased())")
                .accessibilityValue(text.isEmpty ? "empty" : "\(text) \(state.draft.unit.symbol)")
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

/// Compact unit menu (cm / in ...).
struct DesignCompactUnitMenu: View {
    @Binding var state: DesignModeState

    var body: some View {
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
            .padding(.horizontal, 8)
            .frame(minWidth: 48, minHeight: 44)
            .background(Capsule().fill(Color.white.opacity(0.14)))
            .contentShape(Capsule())
        }
        .accessibilityLabel("Unit, \(state.draft.unit.symbol)")
    }
}
