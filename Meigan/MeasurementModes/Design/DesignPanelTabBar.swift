//
//  DesignPanelTabBar.swift
//  Meigan
//
//  iPad inspector tabs: Dimensions | Rotation. Only one stack renders at a time.
//

import SwiftUI

struct DesignPanelTabBar: View {
    @Binding var state: DesignModeState

    var body: some View {
        HStack(spacing: 2) {
            ForEach(DesignInspectorTab.allCases) { tab in
                let isSelected = state.inspectorTab == tab
                Button {
                    state.selectInspectorTab(tab)
                } label: {
                    Text(tab.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.62))
                        .frame(maxWidth: .infinity, minHeight: DesignInspectorStyle.minTarget)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(DesignInspectorStyle.activeFill)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(DesignInspectorStyle.trackFill)
        )
    }
}
