//
//  DesignInspectorHeader.swift
//  Meigan
//
//  iPhone inspector header: mode toggles (or the shape menu) on the left, a centred title,
//  and the single minimize chevron on the right, with no ring or highlight behind it.
//

import SwiftUI

struct DesignCompactInspectorHeader: View {
    @Binding var state: DesignModeState
    let onCollapse: () -> Void

    private var title: String {
        state.isEditingSelectedItem ? "Editing item" : "Dimensions"
    }

    var body: some View {
        ZStack {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 0) {
                leading
                Spacer(minLength: 0)
                DesignMinimizeChevron(
                    systemImage: "chevron.down",
                    accessibilityLabel: "Collapse dimensions panel",
                    action: onCollapse
                )
            }
        }
        .frame(minHeight: DesignInspectorStyle.minTarget)
    }

    @ViewBuilder
    private var leading: some View {
        if state.isEditingSelectedItem {
            DesignInspectorModeToggle(state: $state)
        } else {
            DesignCompactShapeMenu(
                selectedKind: state.selectedShapeKind,
                onSelect: { state.selectShapeKind($0) }
            )
        }
    }
}

/// Size / Rotate icon toggles for a selected item (iPhone).
struct DesignInspectorModeToggle: View {
    @Binding var state: DesignModeState

    var body: some View {
        HStack(spacing: 2) {
            ForEach(DesignInspectorTab.allCases) { tab in
                modeButton(tab)
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.1)))
    }

    private func modeButton(_ tab: DesignInspectorTab) -> some View {
        let isSelected = state.inspectorTab == tab
        return Button {
            state.selectInspectorTab(tab)
        } label: {
            Image(systemName: tab.symbolName)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.7))
                .frame(width: 40, height: 32)
                .background {
                    if isSelected { Capsule().fill(DesignInspectorStyle.activeFill) }
                }
                .frame(minHeight: DesignInspectorStyle.minTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab == .dimensions ? "Size" : "Rotate")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

/// Plain minimize chevron: a 44 pt hit target with no background ring.
struct DesignMinimizeChevron: View {
    let systemImage: String
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}
