//
//  ARLayoutModeTests.swift
//  MeiganTests
//
//  Layout decisions for portrait phones, landscape phones, iPad and Split View, plus the
//  geometry that keeps the Design panel clear of guides and the landscape rail clear of
//  the top bar and footer.
//

import Foundation
import SwiftUI
import Testing
@testable import Meigan

struct ARLayoutModeTests {
    @Test func sizeClassesPickTheLayout() {
        // iPhone portrait
        #expect(ARLayoutMode.resolve(horizontal: .compact, vertical: .regular) == .compactPortrait)
        // iPhone landscape (small and Max / Plus, whose width class is regular)
        #expect(ARLayoutMode.resolve(horizontal: .compact, vertical: .compact) == .landscapeRail)
        #expect(ARLayoutMode.resolve(horizontal: .regular, vertical: .compact) == .landscapeRail)
        // iPad full window, either orientation
        #expect(ARLayoutMode.resolve(horizontal: .regular, vertical: .regular) == .regular)
        // iPad narrow Split View / Slide Over keeps the phone portrait arrangement
        #expect(ARLayoutMode.resolve(horizontal: .compact, vertical: .regular) == .compactPortrait)
        // Unknown classes fall back to the iPad arrangement
        #expect(ARLayoutMode.resolve(horizontal: nil, vertical: nil) == .regular)
    }

    @Test func sideRailIsUsedWheneverThePanelIsOnTheLeading() {
        #expect(!ARLayoutMode.compactPortrait.usesSideRail)
        #expect(ARLayoutMode.landscapeRail.usesSideRail)
        #expect(ARLayoutMode.regular.usesSideRail)
        for mode in [ARLayoutMode.compactPortrait, .landscapeRail, .regular] {
            let panel = mode.panelLayout
            #expect(mode.usesSideRail == (panel != .compactPortrait))
        }
    }

    @Test func panelLayoutAgreesWithTheResolver() {
        let classes: [UserInterfaceSizeClass?] = [nil, .compact, .regular]
        for horizontal in classes {
            for vertical in classes {
                #expect(
                    DesignPanelLayout.resolve(horizontal: horizontal, vertical: vertical)
                        == ARLayoutMode.resolve(horizontal: horizontal, vertical: vertical).panelLayout
                )
            }
        }
    }

    @Test func guidesWrapToTwoLinesWhereThePanelStartsBelowThem() {
        #expect(ARLayoutMode.compactPortrait.guideLineLimit == 3)
        #expect(ARLayoutMode.landscapeRail.guideLineLimit == DesignTopChromeLayout.panelGuideLines)
        #expect(ARLayoutMode.regular.guideLineLimit == DesignTopChromeLayout.panelGuideLines)
    }

    @Test func panelStartsBelowATwoLineGuideAtEveryTextSize() {
        #expect(DesignTopChromeLayout.panelTopInset(guideLineHeight: 21) == 76)
        for line in stride(from: CGFloat(18), through: 60, by: 6) {
            let guideBottom = DesignTopChromeLayout.rowTopPadding
                + line * CGFloat(ARLayoutMode.regular.guideLineLimit)
                + DesignTopChromeLayout.guideVerticalPadding * 2
            #expect(DesignTopChromeLayout.panelTopInset(guideLineHeight: line) >= guideBottom + 8)
        }
    }

    @Test func condensedActionBarKeepsMinimumTargetsAndFitsAShortWindow() {
        let scale = ARModeActionBarScale.condensed
        #expect(scale.controlSize >= ARModeActionBarMetrics.minTarget)
        #expect(scale.placeFrame >= ARModeActionBarMetrics.minTarget)
        #expect(scale.glyphFrame + scale.padding * 2 >= 44)
        #expect(scale.placeFrame < ARModeActionBarScale.standard.placeFrame)
        #expect(ARModeActionBarScale.standard.controlSize == 76)
        #expect(ARModeActionBarScale.standard.deleteCorner == 38)

        // iPhone SE landscape: 375 - 78 footer - (12 + ~60 Clear row + 8) - 8 rail gap
        let availableOnSE: CGFloat = 375 - 78 - 80 - 8
        #expect(scale.columnHeight(showsDelete: true) <= availableOnSE)
        #expect(scale.columnHeight(showsDelete: false) < scale.columnHeight(showsDelete: true))
    }

    @Test func railScaleOnlyShrinksWhenNeededAndNeverBelowTheFloor() {
        let needed = ARModeActionBarScale.condensed.columnHeight(showsDelete: true)
        #expect(ARLandscapeActionRail.fit(availableHeight: needed + 40) == 1)
        let tight = ARLandscapeActionRail.fit(availableHeight: needed * 0.9)
        #expect(tight < 1 && tight >= ARLandscapeActionRail.minimumFit)
        #expect(ARLandscapeActionRail.fit(availableHeight: 10) == ARLandscapeActionRail.minimumFit)
        #expect(ARLandscapeActionRail.fit(availableHeight: 0) == 1)
    }

    @Test func landscapeKeypadAndPanelClearTheRailOnTheShortestPhone() {
        // iPhone SE (2nd / 3rd gen) landscape width.
        let width: CGFloat = 667
        let panelRight = DesignTopChromeLayout.landscapeEdgePadding + DesignTopChromeLayout.landscapePanelWidth
        let railLeft = width - ARLandscapeActionRail.reservedWidth
        #expect(panelRight < railLeft)

        let dockWidth = min(340, width - DesignTopChromeLayout.landscapeEdgePadding - ARLandscapeActionRail.reservedWidth)
        #expect(DesignTopChromeLayout.landscapeEdgePadding + dockWidth <= railLeft)
        #expect(ARLandscapeActionRail.reservedWidth >= ARModeActionBarScale.condensed.placeFrame)
    }
}
