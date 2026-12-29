//
//  DesignDimensionsPanel.swift
//  Meigan
//
//  Collapsible glass panel for entering shape parameters in Design Mode (plus Pitch / Yaw /
//  Roll while a placed item is selected).
//  iPad: leading side panel with Dimensions / Rotation tabs, one stack rendered at a time.
//  iPhone: single-axis compact card.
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
            if layout == .regular {
                regularOrCollapsed
            } else {
                compactStack
            }
        }
        .foregroundStyle(.white)
    }

    // MARK: - Views

    @ViewBuilder
    private var regularOrCollapsed: some View {
        if state.isPanelExpanded {
            expandedPanel
                .transition(Self.panelTransition)
        } else {
            collapsedPill
                .transition(Self.panelTransition)
        }
    }

    /// Warning sits just above the card or handle and travels with it. In landscape the stack
    /// is height-limited, so it scrolls instead of growing into the top bar.
    @ViewBuilder
    private var compactStack: some View {
        if layout == .compactLandscape {
            ViewThatFits(in: .vertical) {
                compactStackContent
                ScrollView(showsIndicators: false) { compactStackContent }
            }
        } else {
            compactStackContent
        }
    }

    private var compactStackContent: some View {
        VStack(spacing: DesignFitWarningBanner.spacing) {
            if state.showsCompactFitWarning {
                DesignFitWarningBanner()
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
            regularOrCollapsed
        }
        .animation(Self.panelAnimation, value: state.showsCompactFitWarning)
    }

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
            if state.shownAssembly != nil {
                if state.previewedAssembly != nil {
                    shapePicker
                }
                unitPicker
                DesignAssemblyReadout(state: state, showsHeight: state.selectedAssembly == nil)
                if state.selectedAssembly != nil {
                    if state.isEditDimensionsBlocked { blockedLabel }
                    DesignDimensionCard(
                        draft: $state.activeDraft,
                        parameter: state.activeParameterDescriptor,
                        isEditing: state.activeAxis == .height,
                        hapticsEnabled: hapticsEnabled,
                        onEditValue: { state.beginEditing(.height) },
                        unavailableReason: state.assemblyHeightBlock?.message
                    )
                }
            } else {
                itemControls
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 14)
    }

    /// Controls for the next new item or the one selected item.
    @ViewBuilder
    private var itemControls: some View {
        if state.isEditingSelectedItem {
            DesignPanelTabBar(state: $state)
        } else {
            shapePicker
        }

        if state.isEditDimensionsBlocked { blockedLabel }

        if state.inspectorTab == .rotation {
            DesignRotationSection(state: $state, hapticsEnabled: hapticsEnabled)
        } else {
            unitPicker
            ForEach(state.activeParameterSchema) { parameter in
                DesignDimensionCard(
                    draft: $state.draft,
                    parameter: parameter,
                    isEditing: state.activeAxis == parameter.id,
                    hapticsEnabled: hapticsEnabled,
                    onEditValue: { state.beginEditing(parameter.id) }
                )
            }
        }
    }

    private var blockedLabel: some View {
        Text("Doesn't fit here")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.55))
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("Doesn't fit here")
    }

    private var shapePicker: some View {
        DesignShapePickerSection(
            selectedKind: state.previewedShapeKind,
            isCopying: state.isCopying,
            onSelect: { state.selectShapeKind($0) }
        )
    }

    /// Title and minimize chevron live inside the glass container; the chevron hugs the
    /// trailing edge with no ring behind it.
    private var panelHeader: some View {
        HStack(spacing: 4) {
            Text(state.panelTitle)
                .font(.headline)
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 0)

            DesignCopyButton(state: $state, hapticsEnabled: hapticsEnabled)
            DesignMinimizeChevron(
                systemImage: "chevron.left",
                accessibilityLabel: "Collapse dimensions panel",
                action: collapse
            )
            .padding(.trailing, -10)
        }
        .frame(minHeight: DesignInspectorStyle.minTarget)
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
                .fill(DesignInspectorStyle.trackFill)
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

                Text(state.collapsedSummary)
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
