//
//  DesignMergedInspector.swift
//  Meigan
//
//  Expanded body of the portrait merged container: one row (Size / Rotate toggle while an
//  item is selected, otherwise the shape menu; then the Width / Depth / Height picker and the
//  unit menu), the - value + stepper, and the slider. The action row below it belongs to the
//  shared action bar, not to this view.
//

import SwiftUI

struct DesignMergedInspector: View {
    @Binding var state: DesignModeState
    let hapticsEnabled: Bool

    var body: some View {
        let parameter = state.activeParameterDescriptor

        VStack(spacing: 4) {
            if state.shownAssembly != nil {
                Text(state.panelTitle)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 8) {
                    if state.previewedAssembly != nil {
                        leading
                    }
                    if state.selectedAssembly != nil {
                        DesignCompactFieldSelector(state: $state)
                    } else {
                        DesignAssemblyReadout(state: state)
                    }
                    DesignCompactUnitMenu(state: $state)
                    copyButton
                }
                if state.selectedAssembly != nil {
                    DesignAssemblySizeControl(
                        state: $state,
                        showsSlider: true,
                        valueFontSize: 30,
                        hapticsEnabled: hapticsEnabled,
                        isCompact: true
                    )
                }
            } else if state.inspectorTab == .rotation {
                DesignCompactRotationControls(state: $state, hapticsEnabled: hapticsEnabled, isCompact: true) {
                    leading
                    copyButton
                }
            } else {
                HStack(spacing: 8) {
                    leading
                    DesignCompactFieldSelector(state: $state)
                    DesignCompactUnitMenu(state: $state)
                    copyButton
                }

                DesignAxisStepperControl(
                    draft: $state.draft,
                    parameter: parameter,
                    isEditing: state.activeAxis == parameter.id,
                    showsSlider: true,
                    valueFontSize: 30,
                    hapticsEnabled: hapticsEnabled,
                    onEditValue: { state.beginEditing(parameter.id) },
                    isCompact: true
                )

                if case .invalid(let error) = state.draft.state(for: parameter.id) {
                    Text(error.message(unit: state.draft.unit))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.55))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 2)
    }

    private var copyButton: some View {
        DesignCopyButton(state: $state, hapticsEnabled: hapticsEnabled)
    }

    @ViewBuilder
    private var leading: some View {
        if state.isEditingSelectedItem {
            DesignInspectorModeToggle(state: $state)
        } else {
            DesignCompactShapeMenu(
                selectedKind: state.previewedShapeKind,
                isCopying: state.isCopying,
                onSelect: { state.selectShapeKind($0) }
            )
        }
    }
}
