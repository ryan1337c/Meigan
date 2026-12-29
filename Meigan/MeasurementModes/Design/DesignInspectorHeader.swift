//
//  DesignInspectorHeader.swift
//  Meigan
//
//  iPhone inspector header: mode toggles (or the shape menu) on the left, a centred title,
//  then Copy (while something is selected) and the single minimize chevron on the right, with no ring or highlight behind it.
//

import SwiftUI

struct DesignCompactInspectorHeader: View {
    @Binding var state: DesignModeState
    let hapticsEnabled: Bool
    let onCollapse: () -> Void

    /// Keeps the centred title clear of Copy and the chevron (and the toggles opposite them).
    private static let titleClearance = DesignInspectorStyle.minTarget * 2 + 4

    /// A selected assembly has none, so its longer title starts at the leading edge.
    private var hasLeadingControl: Bool { state.selectedAssembly == nil }

    var body: some View {
        ZStack {
            Text(state.panelTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.leading, hasLeadingControl && state.hasSelection ? Self.titleClearance : 0)
                .padding(.trailing, state.hasSelection ? Self.titleClearance : 0)
                .frame(maxWidth: .infinity, alignment: hasLeadingControl ? .center : .leading)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 0) {
                leading
                Spacer(minLength: 0)
                DesignCopyButton(state: $state, hapticsEnabled: hapticsEnabled)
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
        if !hasLeadingControl {
            EmptyView()
        } else if state.isEditingSelectedItem {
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
