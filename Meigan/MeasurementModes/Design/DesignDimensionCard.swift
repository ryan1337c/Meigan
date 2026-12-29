//
//  DesignDimensionCard.swift
//  Meigan
//
//  One shape-parameter card in the iPad Design side panel: label, big tappable value,
//  -/+ steppers and a slider. Driven by `DesignShapeParameterDescriptor`.
//

import SwiftUI

struct DesignDimensionCard: View {
    @Binding var draft: DesignDimensionDraft
    let parameter: DesignShapeParameterDescriptor
    let isEditing: Bool
    let hapticsEnabled: Bool
    let onEditValue: () -> Void
    /// Dims the controls and is shown under them; `nil` while the parameter can be edited.
    var unavailableReason: String?

    var body: some View {
        let axisState = draft.state(for: parameter.id)
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(parameter.label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.75))

                Spacer(minLength: 0)

                Image(systemName: "keyboard")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .accessibilityHidden(true)
            }

            DesignAxisStepperControl(
                draft: $draft,
                parameter: parameter,
                isEditing: isEditing,
                showsSlider: unavailableReason == nil,
                valueFontSize: 30,
                hapticsEnabled: hapticsEnabled,
                onEditValue: onEditValue
            )
            .designUnavailable(unavailableReason != nil)

            if let unavailableReason { DesignUnavailableReason(controlName: parameter.label, text: unavailableReason) }

            if case .invalid(let error) = axisState {
                Text(error.message(unit: draft.unit))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(shape.fill(isEditing ? Color.accentColor.opacity(0.22) : Color.white.opacity(0.10)))
        .overlay(
            shape.strokeBorder(
                axisState.isInvalid
                    ? Color.red.opacity(0.9)
                    : (isEditing ? Color.accentColor : Color.clear),
                lineWidth: 1.5
            )
        )
    }
}
