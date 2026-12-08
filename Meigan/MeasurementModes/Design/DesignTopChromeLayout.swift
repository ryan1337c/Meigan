//
//  DesignTopChromeLayout.swift
//  Meigan
//
//  Shared top-chrome metrics for Design Mode. Guides always sit in the top bar between
//  Back and Clear All, and the Design panel starts below that bar, so the two can never
//  overlap. The eye sits under Clear All, except in landscape phones where it moves into
//  the bar beside Clear All to give the trailing button rail the height.
//

import SwiftUI

enum DesignTopChromeLayout {
    static let rowHorizontalPadding: CGFloat = 16
    static let rowTopPadding: CGFloat = 12
    static let columnSpacing: CGFloat = 12
    static let spacingBelowClear: CGFloat = 10
    static let controlMinHeight: CGFloat = 46
    static let leadingControlMinWidth: CGFloat = 46
    static let clearMinWidth: CGFloat = 56
    static let bannerMaxWidth: CGFloat = 420
    /// Height the merged portrait container leaves at its bottom for the shared action row:
    /// the plus's frame plus the row's 8 pt bottom padding in `OverlaysView`.
    static var actionRowReserve: CGFloat {
        ARModeActionBarMetrics.placeFrame + ARModeActionBarMetrics.compactRowBottomPadding
    }

    /// Guides may wrap to two lines in the bar at most on rail layouts; the panel starts below that.
    static let panelGuideLines = 2
    static let guideVerticalPadding: CGFloat = 7
    static let panelGapBelowGuide: CGFloat = 8
    static let railBottomGap: CGFloat = 8
    static let landscapePanelWidth: CGFloat = 290
    static let landscapeEdgePadding: CGFloat = 12
    /// Gap above the footer for the landscape panel, keypad and handle.
    static let landscapeBottomGap: CGFloat = 8

    /// Distance from the top of the screen to the first row the side panel may use: the
    /// top bar's top padding plus a full `panelGuideLines` guide (at the current text size).
    static func panelTopInset(guideLineHeight: CGFloat, guideLines: Int = panelGuideLines) -> CGFloat {
        rowTopPadding
            + guideLineHeight * CGFloat(guideLines)
            + guideVerticalPadding * 2
            + panelGapBelowGuide
    }

    /// Landscape and iPad keep the panel (or its handle) on the leading side; portrait phones
    /// use the merged container instead and only keep `.bottom` for the legacy mapping.
    static func compactPanelAlignment(isExpanded: Bool, layout: DesignPanelLayout) -> Alignment {
        switch layout {
        case .regular:
            return .topLeading
        case .compactLandscape:
            return .bottomLeading
        case .compactPortrait:
            return .bottom
        }
    }

    /// Hidden stand-in for the Clear All row so the landscape rail starts below it.
    static var railTopReserve: some View {
        clearRowSpacer
            .fixedSize()
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.top, rowTopPadding)
            .padding(.bottom, railBottomGap)
    }

    /// Invisible Back control so a centre banner stays clear of the real Back button.
    static var leadingControlSpacer: some View {
        Button(action: {}) {
            Image(systemName: "arrow.backward")
                .font(.body.weight(.semibold))
                .frame(minWidth: leadingControlMinWidth, minHeight: controlMinHeight)
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .hidden()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Invisible Clear All control so the preview toggle lines up under Clear at any text size.
    static var clearRowSpacer: some View {
        Button(action: {}) {
            Text("Clear All")
                .font(.callout.weight(.semibold))
                .frame(minWidth: clearMinWidth, minHeight: controlMinHeight)
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .hidden()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
