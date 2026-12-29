//
//  DesignModeOverlay.swift
//  Meigan
//
//  Positions the Design dimensions panel and the docked keypad for the current size
//  class (portrait phones: one merged container; landscape and iPad: leading panel), keeping
//  both clear of the footer, the action buttons, the top bar (Back, guides,
//  Clear All) and the reticle. Guides live in OverlaysView's top bar in every layout, and
//  the panel starts below it. The rotation joystick is above the portrait container, or
//  beside the action buttons elsewhere. The eye stays fixed under Clear All, or beside it
//  in landscape.
//

import SwiftUI

/// Which Design panel arrangement to use for the current size classes.
nonisolated enum DesignPanelLayout: Equatable, Sendable {
    /// iPad (and other regular-width, regular-height) — leading side panel, bottom-centred keypad.
    case regular
    /// iPhone portrait — bottom single-axis card, full-width keypad above the footer.
    case compactPortrait
    /// iPhone landscape — the iPad model, condensed: leading compact card, leading keypad,
    /// trailing button rail.
    case compactLandscape

    static func resolve(
        horizontal: UserInterfaceSizeClass?,
        vertical: UserInterfaceSizeClass?
    ) -> DesignPanelLayout {
        ARLayoutMode.resolve(horizontal: horizontal, vertical: vertical).panelLayout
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

    /// One guide line at the current text size; keeps `panelTopInset` clear of a two-line guide.
    @ScaledMetric(relativeTo: .callout) private var guideLineHeight: CGFloat = 21
    private static let edgePadding: CGFloat = 12

    /// Space below the top bar (Back, guides, Clear All) used by the leading side panel and keypad.
    private var panelTopInset: CGFloat {
        DesignTopChromeLayout.panelTopInset(guideLineHeight: guideLineHeight)
    }

    private var layout: DesignPanelLayout {
        .resolve(horizontal: horizontalSizeClass, vertical: verticalSizeClass)
    }

    private var isEditing: Bool { state.isKeypadOpen }

    private var dockTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let edge: Edge = layout == .compactLandscape ? .leading : .bottom
        return .move(edge: edge).combined(with: .opacity)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                panelLayer(in: proxy.size, safeArea: proxy.safeAreaInsets)
                dockLayer(in: proxy.size)
                joystickLayer
                topChromeLayer
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.88), value: state.activeAxis)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.88), value: state.rotation.activeAxis)
        .animation(reduceMotion ? nil : DesignDimensionsPanel.panelAnimation, value: state.isPanelExpanded)
        .onAppear {
            state.syncFromSceneStatus(state.sceneStatus)
        }
        .onChange(of: state.sceneStatus) { newStatus in
            state.syncFromSceneStatus(newStatus)
        }
        .onDisappear {
            // Only runs when leaving Design mode (the overlay stays mounted during coaching).
            state.endEditing()
            state.endCopying()
            state.joystickDeflection = nil
            state.isPreviewHidden = false
        }
    }

    // MARK: - Top chrome (fixed eye by Clear All)

    /// The eye is pinned and does not move with banners, panel, or selection. Portrait and
    /// iPad put it under Clear All; landscape phones put it beside Clear All in the top bar
    /// (OverlaysView holds the matching gap), which leaves the trailing rail the full height.
    @ViewBuilder
    private var topChromeLayer: some View {
        let eye = DesignPreviewToggleButton(isPreviewHidden: $state.isPreviewHidden)
        Group {
            if layout == .compactLandscape {
                HStack(alignment: .top, spacing: DesignTopChromeLayout.columnSpacing) {
                    Spacer(minLength: 0)
                    eye
                    DesignTopChromeLayout.clearRowSpacer
                }
            } else {
                HStack {
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: DesignTopChromeLayout.spacingBelowClear) {
                        DesignTopChromeLayout.clearRowSpacer
                        eye
                    }
                }
            }
        }
        .padding(.horizontal, DesignTopChromeLayout.rowHorizontalPadding)
        .padding(.top, DesignTopChromeLayout.rowTopPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: - Panel

    @ViewBuilder
    private func panelLayer(in size: CGSize, safeArea: EdgeInsets) -> some View {
        let panel = DesignDimensionsPanel(
            state: $state,
            layout: layout,
            hapticsEnabled: settings.hapticFeedbackEnabled
        )

        switch layout {
        case .regular:
            panel
                .padding(.leading, 16)
                .padding(.top, panelTopInset)
                .padding(.bottom, footerHeight + 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

        case .compactPortrait:
            // Inspector, keypad and the action row's backing in one glass container (see its docs).
            DesignMergedContainer(
                state: $state,
                hapticsEnabled: settings.hapticFeedbackEnabled,
                screenHeight: DesignMergedLayout.screenHeight(
                    geometryHeight: size.height,
                    safeAreaTop: safeArea.top,
                    safeAreaBottom: safeArea.bottom
                )
            )
            .padding(.bottom, footerHeight)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)

        case .compactLandscape:
            // Leading, below the top bar and above the footer; the trailing rail is never reached.
            // Hidden while the keypad is open, which takes the same spot.
            if !isEditing {
                panel
                    .frame(maxWidth: state.isPanelExpanded ? DesignTopChromeLayout.landscapePanelWidth : nil)
                    .padding(.leading, DesignTopChromeLayout.landscapeEdgePadding)
                    .padding(.top, panelTopInset)
                    .padding(.bottom, footerHeight + DesignTopChromeLayout.landscapeBottomGap)
                    .frame(
                        maxWidth: .infinity,
                        maxHeight: .infinity,
                        alignment: DesignTopChromeLayout.compactPanelAlignment(
                            isExpanded: state.isPanelExpanded,
                            layout: layout
                        )
                    )
                    .transition(.opacity)
            }
        }
    }

    // MARK: - Joystick

    /// Landscape phones and iPad: just inside the trailing buttons. Portrait phones place it in
    /// `DesignMergedContainer`, which knows where the panel's top edge is.
    @ViewBuilder
    private var joystickLayer: some View {
        if state.showsJoystick, layout != .compactPortrait {
            let joystick = DesignJoystickView(deflection: $state.joystickDeflection)
            Group {
                if layout == .compactLandscape {
                    joystick
                        .padding(.trailing, ARLandscapeActionRail.reservedWidth)
                        .padding(.bottom, footerHeight + DesignTopChromeLayout.landscapeBottomGap)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                } else {
                    // Same centre and height as the button column, so the bottoms line up.
                    joystick
                        .frame(
                            height: ARModeActionBarScale.standard.columnHeight(showsDelete: true),
                            alignment: .bottom
                        )
                        .padding(.trailing, DesignJoystickLayout.regularTrailingPadding)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                }
            }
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
                EmptyView() // the keypad lives inside `DesignMergedContainer`

            case .compactLandscape:
                landscapeDock(dock, in: size)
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

    /// Landscape phone: leading, below the top bar, above the footer and clear of the rail.
    /// Falls back to scrolling if a very large text size outgrows the space.
    private func landscapeDock<Dock: View>(_ dock: Dock, in size: CGSize) -> some View {
        let leading = DesignTopChromeLayout.landscapeEdgePadding
        let width = min(340, max(0, size.width - leading - ARLandscapeActionRail.reservedWidth))
        return ViewThatFits(in: .vertical) {
            dock
            ScrollView(showsIndicators: false) { dock }
        }
        .frame(width: width)
        .padding(.leading, leading)
        .padding(.top, panelTopInset)
        .padding(.bottom, footerHeight + DesignTopChromeLayout.landscapeBottomGap)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .transition(dockTransition)
    }
}
