//
//  DesignModeOverlay.swift
//  Meigan
//
//  Positions the Design dimensions panel and the docked keypad for the current size
//  class, keeping both clear of the footer, the bottom action row, and the reticle.
//

import SwiftUI

/// Which Design panel arrangement to use for the current size classes.
nonisolated enum DesignPanelLayout: Equatable, Sendable {
    /// iPad (and other regular-width, regular-height) — leading side panel, bottom-centred keypad.
    case regular
    /// iPhone portrait — bottom single-axis card, full-width keypad above the footer.
    case compactPortrait
    /// iPhone landscape — leading compact card, trailing side keypad.
    case compactLandscape

    static func resolve(
        horizontal: UserInterfaceSizeClass?,
        vertical: UserInterfaceSizeClass?
    ) -> DesignPanelLayout {
        if vertical == .compact { return .compactLandscape }
        if horizontal == .compact { return .compactPortrait }
        return .regular
    }
}

struct DesignModeOverlay: View {
    @Binding var state: DesignModeState
    /// Measured height of the mode footer (excluding the home-indicator inset).
    let footerHeight: CGFloat

    @EnvironmentObject private var settings: SettingsManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Space below the top Back / Clear controls.
    private static let topControlsInset: CGFloat = 76
    /// Height of the iPhone Place / Photo row that sits directly above the footer.
    private static let compactActionRowHeight: CGFloat = 92
    private static let edgePadding: CGFloat = 12

    private var layout: DesignPanelLayout {
        .resolve(horizontal: horizontalSizeClass, vertical: verticalSizeClass)
    }

    private var isEditing: Bool { state.isKeypadOpen }

    private var dockTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let edge: Edge = layout == .compactLandscape ? .trailing : .bottom
        return .move(edge: edge).combined(with: .opacity)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                panelLayer
                dockLayer(in: proxy.size)
                previewToggleLayer
                sweepBannerLayer
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.88), value: state.activeAxis)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.88), value: state.rotation.activeAxis)
        .animation(reduceMotion ? nil : DesignDimensionsPanel.panelAnimation, value: state.isPanelExpanded)
        .animation(reduceMotion ? nil : .easeIn(duration: 0.14), value: state.sceneStatus.showsLidarSweepBanner)
        .onAppear {
            state.syncFromSceneStatus(state.sceneStatus)
        }
        .onChange(of: state.sceneStatus) { newStatus in
            state.syncFromSceneStatus(newStatus)
        }
        .onDisappear {
            // Only runs when leaving Design mode (the overlay stays mounted during coaching).
            state.endEditing()
            state.isPreviewHidden = false
        }
    }

    // MARK: - LiDAR sweep banner

    @ViewBuilder
    private var sweepBannerLayer: some View {
        if state.sceneStatus.showsLidarSweepBanner {
            LidarSweepBanner {
                state.dismissLidarSweepToken += 1
            }
            .padding(.top, Self.topControlsInset)
            .padding(.horizontal, 24)
            .frame(maxWidth: 420)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(.opacity.combined(with: .scale(scale: 0.98)))
        }
    }

    // MARK: - Panel

    @ViewBuilder
    private var panelLayer: some View {
        let panel = DesignDimensionsPanel(
            state: $state,
            layout: layout,
            hapticsEnabled: settings.hapticFeedbackEnabled
        )

        switch layout {
        case .regular:
            panel
                .padding(.leading, 16)
                .padding(.top, Self.topControlsInset)
                .padding(.bottom, footerHeight + 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

        case .compactPortrait:
            if !isEditing {
                panel
                    .padding(.horizontal, Self.edgePadding)
                    .padding(.bottom, footerHeight + Self.compactActionRowHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(.opacity)
            }

        case .compactLandscape:
            panel
                .frame(maxWidth: 340)
                .padding(.leading, Self.edgePadding)
                .padding(.bottom, footerHeight + Self.compactActionRowHeight)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
    }

    // MARK: - Preview toggle

    /// iPhone landscape: the side keypad covers the top-trailing corner, so hide the toggle while typing.
    /// Also hidden while a placed Design Item is selected (its prior value restores on deselect).
    @ViewBuilder
    private var previewToggleLayer: some View {
        if !state.isEditingSelectedItem && !(layout == .compactLandscape && isEditing) {
            DesignPreviewToggleButton(isPreviewHidden: $state.isPreviewHidden)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .transition(.opacity)
        }
    }

    // MARK: - Dock

    @ViewBuilder
    private func dockLayer(in size: CGSize) -> some View {
        if isEditing {
            let dock = Group {
                if state.rotation.activeAxis != nil {
                    DesignRotationKeypadDock(state: $state, layout: layout, hapticsEnabled: settings.hapticFeedbackEnabled)
                } else {
                    DesignKeypadDock(state: $state, layout: layout, hapticsEnabled: settings.hapticFeedbackEnabled)
                }
            }

            switch layout {
            case .regular:
                regularDock(dock, in: size)

            case .compactPortrait:
                dock
                    .padding(.horizontal, 8)
                    .padding(.bottom, footerHeight + 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(dockTransition)

            case .compactLandscape:
                dock
                    .frame(width: 300)
                    .padding(.trailing, Self.edgePadding)
                    .padding(.top, 8)
                    .padding(.bottom, footerHeight + 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .transition(dockTransition)
            }
        }
    }

    /// iPad: ~60% wide and centred in portrait; in landscape it shifts right of the side panel
    /// (and left of the trailing Photo / Place buttons) so the two never overlap.
    private func regularDock<Dock: View>(_ dock: Dock, in size: CGSize) -> some View {
        let isWide = size.width > size.height
        let panelEdge = DesignDimensionsPanel.sidebarWidth + 32
        let trailingRail: CGFloat = 140
        let width: CGFloat
        let leading: CGFloat
        if isWide {
            let available = max(0, size.width - panelEdge - trailingRail)
            width = min(520, available)
            leading = panelEdge + (available - width) / 2
        } else {
            width = min(520, size.width * 0.6)
            leading = (size.width - width) / 2
        }

        return dock
            .frame(width: width)
            .padding(.leading, leading)
            .padding(.bottom, footerHeight + 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .transition(dockTransition)
    }
}
