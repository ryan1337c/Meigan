//
//  DesignDimensionsPanel.swift
//  Meigan
//
//  Collapsible glass panel for entering Width, Depth, and Height in Design Mode
//  (plus Pitch / Yaw / Roll while a placed item is selected).
//  iPad: leading side panel of stepper/slider cards. iPhone: single-axis compact card.
//  Typing happens in the separate docked `DesignKeypadDock`, never inside the panel.
//

import SwiftUI

struct DesignDimensionsPanel: View {
    // MARK: - Properties

    @Binding var state: DesignModeState
    let layout: DesignPanelLayout
    let hapticsEnabled: Bool

    static let sidebarWidth: CGFloat = 260
    static let panelAnimation: Animation = .spring(response: 0.28, dampingFraction: 0.85)
    private static let panelTransition: AnyTransition = .opacity.combined(
        with: .scale(scale: 0.94, anchor: .leading)
    )

    // MARK: - Body

    var body: some View {
        Group {
            if state.isPanelExpanded {
                expandedPanel
                    .transition(Self.panelTransition)
            } else {
                collapsedPill
                    .transition(Self.panelTransition)
            }
        }
        .foregroundStyle(.white)
    }

    // MARK: - Views

    @ViewBuilder
    private var expandedPanel: some View {
        switch layout {
        case .regular:
            sidebar
        case .compactPortrait, .compactLandscape:
            DesignCompactDimensionsCard(
                state: $state,
                showsSlider: layout == .compactPortrait,
                hapticsEnabled: hapticsEnabled,
                onCollapse: collapse
            )
        }
    }

    private var sidebar: some View {
        ViewThatFits(in: .vertical) {
            sidebarContent
            ScrollView(showsIndicators: false) { sidebarContent }
        }
        .frame(width: Self.sidebarWidth)
        .designGlassSurface(cornerRadius: 24)
    }

    private var sidebarContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            panelHeader
            if !state.isEditingSelectedItem {
                DesignShapePickerSection(
                    selectedKind: state.selectedShapeKind,
                    onSelect: { state.selectShapeKind($0) }
                )
            }
            unitPicker

            if state.isEditDimensionsBlocked {
                Text("Doesn't fit here")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.55))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("Doesn't fit here")
            }

            ForEach(state.activeParameterSchema) { parameter in
                DesignDimensionCard(
                    draft: $state.draft,
                    parameter: parameter,
                    isEditing: state.activeAxis == parameter.id,
                    hapticsEnabled: hapticsEnabled,
                    onEditValue: { state.beginEditing(parameter.id) }
                )
            }

            if state.isEditingSelectedItem {
                DesignRotationSection(state: $state, hapticsEnabled: hapticsEnabled)
            }
        }
        .padding(14)
    }

    private var panelHeader: some View {
        HStack(spacing: 6) {
            Text(state.isEditingSelectedItem ? "Editing item" : "Dimensions")
                .font(.headline)
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)

            Spacer(minLength: 0)

            Button(action: collapse) {
                Image(systemName: "chevron.left")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color.white.opacity(0.12)))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Collapse dimensions panel")
        }
    }

    private var unitPicker: some View {
        HStack(spacing: 2) {
            ForEach(DesignInputUnit.allCases) { unit in
                let isSelected = state.draft.unit == unit
                Button {
                    state.draft.switchUnit(to: unit)
                } label: {
                    Text(unit.symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.85))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.white)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Unit \(unit.symbol)")
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.black.opacity(0.28))
        )
    }

    private var collapsedPill: some View {
        Button {
            withAnimation(Self.panelAnimation) {
                state.setPanelExpanded(true)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "slider.horizontal.3")
                    .font(.caption.weight(.semibold))

                Text(state.draft.compactSummary() ?? (state.isEditingSelectedItem ? "Editing item" : "Dimensions"))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .designGlassSurface(cornerRadius: 22)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Expand dimensions panel")
    }

    // MARK: - Helpers

    private func collapse() {
        withAnimation(Self.panelAnimation) {
            state.setPanelExpanded(false)
        }
    }
}

#Preview {
    ZStack {
        Color.gray.ignoresSafeArea()
        DesignDimensionsPanel(
            state: .constant(DesignModeState(initialUnit: .centimeters, isSeeded: true)),
            layout: .regular,
            hapticsEnabled: false
        )
    }
}
