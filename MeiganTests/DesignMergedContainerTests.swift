//
//  DesignMergedContainerTests.swift
//  MeiganTests
//
//  The portrait Design container's action row (Reset / Delete / Undo), where the plus sits,
//  and the geometry that keeps the row's buttons and the container's height inside the screen.
//

import Foundation
import SwiftUI
import Testing
@testable import Meigan

struct DesignMergedContainerTests {
    private func state(
        _ feature: ARFooterFeature,
        selected: Bool = false,
        rowActions: Bool = true
    ) -> ARModeActionBarState {
        ARModeActionBarState(
            ARModeActionBarInputs(
                feature: feature,
                hasValidTarget: true,
                trackingGuideActive: false,
                isFlattenScanActive: false,
                canPlaceDesignItem: true,
                isDesignPlacementBlocked: false,
                isDesignItemSelected: selected,
                flattenSegmentCount: 0,
                flattenRelocationActive: false,
                flattenScanCornersReady: false,
                showsDesignRowActions: rowActions
            )
        )
    }

    @Test func previewRowIsResetPlusCamera() {
        let row = state(.design)
        #expect(row.showsReset && !row.showsDelete && !row.showsUndo)
        #expect(row.showsPlace && row.centersPlace)
        #expect(row.placeIcon == "plus.circle.fill")
    }

    @Test func editRowIsDeleteUndoPlusCamera() {
        let row = state(.design, selected: true)
        #expect(row.showsDelete && row.showsUndo && !row.showsReset)
        #expect(row.showsPlace && row.centersPlace)
    }

    @Test func resetAndUndoStayOutOfOtherModesAndLayouts() {
        for feature in [ARFooterFeature.ruler, .flatten, .identify] {
            let row = state(feature, selected: true)
            #expect(!row.showsReset && !row.showsUndo && !row.showsDelete)
            #expect(!state(feature).showsReset)
        }
        // Landscape and iPad do not fold Reset / Undo into the rail.
        let rail = state(.design, selected: true, rowActions: false)
        #expect(rail.showsDelete && !rail.showsUndo && !rail.showsReset)
        #expect(!state(.design, rowActions: false).showsReset)
    }

    @Test func rowChangesAnimateTheSlots() {
        #expect(state(.design).slotSignature != state(.design, selected: true).slotSignature)
    }

    @Test func plusKeepsItsFrameAndRowBottomInEveryMode() {
        // The bar is one view for all modes, so the plus is the same size in the same slot.
        #expect(ARModeActionBarScale.standard.placeFrame == 104)
        #expect(DesignTopChromeLayout.actionRowReserve == 112)
    }

    @Test func twoSideButtonsFitLeftOfThePlusOnTheNarrowestPhone() {
        let width: CGFloat = 375          // iPhone SE
        let rowPadding: CGFloat = 16 * 2  // OverlaysView / ARModeActionBar horizontal padding
        let left = (width - rowPadding - ARModeActionBarMetrics.placeFrame) / 2
        let size = ARModeActionBarMetrics.rowSideControlSize
        #expect(size >= ARModeActionBarMetrics.minTarget)
        #expect(size * 2 <= left)
        #expect(ARModeActionBarMetrics.secondaryControlSize >= ARModeActionBarMetrics.minTarget)
    }

    @Test func heightCapIsOneThirdOfTheScreenOnEveryPhone() {
        // Full screen heights: SE (2nd/3rd gen), 6.1" (iPhone 15), 6.7" (iPhone 15 Pro Max).
        #expect(abs(DesignMergedLayout.heightCap(screenHeight: 667) - CGFloat(667) / 3) < 0.01)
        #expect(abs(DesignMergedLayout.heightCap(screenHeight: 852) - 284) < 0.01)
        #expect(abs(DesignMergedLayout.heightCap(screenHeight: 932) - 932.0 / 3) < 0.01)
        // A safe-area-respecting geometry gets the insets back.
        #expect(DesignMergedLayout.screenHeight(geometryHeight: 759, safeAreaTop: 59, safeAreaBottom: 34) == 852)
    }

    @Test func contentCapLeavesRoomForTheSharedActionRow() {
        let reserve = DesignTopChromeLayout.actionRowReserve
        #expect(reserve == 112)
        #expect(abs(DesignMergedLayout.contentCap(screenHeight: 667, actionRowReserve: reserve) - (667.0 / 3 - 112)) < 0.01)
        #expect(DesignMergedLayout.contentCap(screenHeight: 100, actionRowReserve: reserve) == 0)
    }

    @Test func collapsedContainerIsWellUnderTheCap() {
        let reserve = DesignTopChromeLayout.actionRowReserve
        let collapsed = 6 + DesignMergedLayout.summaryHeight + reserve
        #expect(collapsed <= DesignMergedLayout.heightCap(screenHeight: 667))
        #expect(collapsed / 667 < 0.25)
    }

    /// What the container draws: content at its natural height, never more than the cap.
    private func containerHeight(content: CGFloat, screenHeight: CGFloat) -> CGFloat {
        let reserve = DesignTopChromeLayout.actionRowReserve
        return min(content, DesignMergedLayout.contentCap(screenHeight: screenHeight, actionRowReserve: reserve)) + reserve
    }

    @Test func expandedAndKeypadNeverExceedTheCapAndScrollOnlyWhenTaller() {
        // Estimates from the condensed layout (grabber band, rows of 44 pt controls, thin slider).
        let inspector: CGFloat = DesignMergedLayout.grabberHeight + 50 + 4
            + DesignMergedLayout.stepperSize + 2 + DesignMergedLayout.sliderHeight + 2
        let keypad: CGFloat = DesignMergedLayout.grabberHeight + 44 + 4 + 44 + 6 + 44 + 2
        for screen: CGFloat in [667, 852, 932] {
            let cap = DesignMergedLayout.heightCap(screenHeight: screen)
            #expect(containerHeight(content: inspector, screenHeight: screen) <= cap + 0.01)
            #expect(containerHeight(content: keypad, screenHeight: screen) <= cap + 0.01)
        }
        // Taller phones show everything; the shortest one scrolls the inspector / keypad inside the cap.
        #expect(containerHeight(content: inspector, screenHeight: 852) == inspector + DesignTopChromeLayout.actionRowReserve)
        #expect(containerHeight(content: keypad, screenHeight: 932) == keypad + DesignTopChromeLayout.actionRowReserve)
        #expect(containerHeight(content: keypad, screenHeight: 667) < keypad + DesignTopChromeLayout.actionRowReserve)
    }

    @Test func summaryLabelsAreTheFirstLetterOfEachParameter() {
        let state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        let letters = state.activeParameterSchema.map { String($0.label.prefix(1)) }
        #expect(letters == ["W", "D", "H"])
    }
}
