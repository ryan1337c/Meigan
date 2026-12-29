//
//  DesignAssemblyHeightControl.swift
//  Meigan
//
//  iPhone stepper, value and slider for the selected Design Assembly's overall height. When the
//  parts don't allow a change, it is dimmed and says why.
//

import SwiftUI

struct DesignAssemblyHeightControl: View {
    @Binding var state: DesignModeState
    let showsSlider: Bool
    let valueFontSize: CGFloat
    let hapticsEnabled: Bool
    var isCompact = false

    var body: some View {
        let parameter = state.activeParameterDescriptor
        let block = state.assemblyHeightBlock

        VStack(spacing: 4) {
            DesignAxisStepperControl(
                draft: $state.activeDraft,
                parameter: parameter,
                isEditing: state.activeAxis == parameter.id,
                showsSlider: showsSlider && block == nil,
                valueFontSize: valueFontSize,
                hapticsEnabled: hapticsEnabled,
                onEditValue: { state.beginEditing(parameter.id) },
                isCompact: isCompact
            )
            .designUnavailable(block != nil)

            if let block {
                DesignUnavailableReason(text: block.message)
            } else if case .invalid(let error) = state.activeDraft.state(for: parameter.id) {
                Text(error.message(unit: state.draft.unit))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.55))
            }
        }
    }
}

/// Why a control is unavailable, shown under it.
struct DesignUnavailableReason: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(.white.opacity(0.85))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Height unavailable. \(text)")
    }
}

extension View {
    /// Dims a control and stops it responding.
    func designUnavailable(_ isUnavailable: Bool) -> some View {
        disabled(isUnavailable)
            .opacity(isUnavailable ? DesignInspectorStyle.unavailableOpacity : 1)
    }
}
