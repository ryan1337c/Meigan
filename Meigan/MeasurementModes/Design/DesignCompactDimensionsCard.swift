//
//  DesignCompactDimensionsCard.swift
//  Meigan
//
//  iPhone Design card: header (mode toggles, centred title, one minimize chevron), a field
//  picker with a compact unit menu, and -/value/+ steppers on the outer edges above a slider
//  for one parameter at a time (landscape phones, slider omitted). Sized to stay below the reticle. While editing a placed item,
//  the Size / Rotate toggle swaps in the Pitch / Yaw / Roll controls.
//

import SwiftUI

struct DesignCompactDimensionsCard: View {
    @Binding var state: DesignModeState
    let showsSlider: Bool
    let hapticsEnabled: Bool
    let onCollapse: () -> Void

    var body: some View {
        let parameter = state.activeParameterDescriptor

        VStack(spacing: 8) {
            DesignCompactInspectorHeader(state: $state, hapticsEnabled: hapticsEnabled, onCollapse: onCollapse)

            if state.shownAssembly != nil {
                HStack(spacing: 8) {
                    if state.selectedAssembly != nil {
                        DesignCompactFieldSelector(state: $state)
                    } else {
                        DesignAssemblyReadout(state: state)
                    }
                    DesignCompactUnitMenu(state: $state)
                }
                if state.selectedAssembly != nil {
                    DesignAssemblySizeControl(
                        state: $state,
                        showsSlider: showsSlider,
                        valueFontSize: 32,
                        hapticsEnabled: hapticsEnabled
                    )
                }
            } else if state.inspectorTab == .rotation {
                DesignCompactRotationControls(state: $state, hapticsEnabled: hapticsEnabled)
            } else {
                HStack(spacing: 8) {
                    DesignCompactFieldSelector(state: $state)
                    DesignCompactUnitMenu(state: $state)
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

            if state.shownAssembly == nil, state.inspectorTab == .dimensions, case .invalid(let error) = state.draft.state(for: parameter.id) {
                Text(error.message(unit: state.draft.unit))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.55))
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 12)
        .designGlassSurface(cornerRadius: 26)
        .foregroundStyle(.white)
    }
}
