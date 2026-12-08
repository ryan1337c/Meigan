//
//  DesignOverlayClearanceTests.swift
//  MeiganTests
//
//  Compact action-row clearance, collapsed-handle alignment, and icon-only
//  preview toggle chrome for the Design UI overlap fixes.
//

import Foundation
import SwiftUI
import Testing
@testable import Meigan

struct DesignOverlayClearanceTests {
    @Test func mergedContainerReservesTheSharedActionRow() {
        #expect(DesignTopChromeLayout.actionRowReserve
            == ARModeActionBarMetrics.placeFrame + ARModeActionBarMetrics.compactRowBottomPadding)
        #expect(DesignTopChromeLayout.actionRowReserve == 112)
        #expect(ARModeActionBarMetrics.placeFrame == 104)
        #expect(ARModeActionBarMetrics.compactRowBottomPadding == 8)
    }

    @Test func collapsedCompactHandleIsCenteredAboveThePlus() {
        #expect(
            DesignTopChromeLayout.compactPanelAlignment(isExpanded: true, layout: .compactPortrait)
                == .bottom
        )
        #expect(
            DesignTopChromeLayout.compactPanelAlignment(isExpanded: false, layout: .compactPortrait)
                == .bottom
        )
        #expect(
            DesignTopChromeLayout.compactPanelAlignment(isExpanded: false, layout: .compactLandscape)
                == .bottomLeading
        )
        #expect(
            DesignTopChromeLayout.compactPanelAlignment(isExpanded: true, layout: .compactLandscape)
                == .bottomLeading
        )
        #expect(
            DesignTopChromeLayout.compactPanelAlignment(isExpanded: true, layout: .regular)
                == .topLeading
        )
    }

    @Test func previewToggleIsIconOnlyWithVoiceOverTitleAndMinimumTarget() {
        #expect(DesignPreviewToggleButton.minTarget >= 44)
        #expect(DesignPreviewToggleButton.symbolName(isPreviewHidden: false) == "eye")
        #expect(DesignPreviewToggleButton.symbolName(isPreviewHidden: true) == "eye.slash")
        #expect(DesignPreviewToggleButton.accessibilityTitle(isPreviewHidden: false) == "Hide preview")
        #expect(DesignPreviewToggleButton.accessibilityTitle(isPreviewHidden: true) == "Show preview")
    }

    @Test func compactFitWarningShowsForBlockedPlacementAndBlockedEdit() throws {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        #expect(!state.showsCompactFitWarning)

        state.sceneStatus = DesignSceneStatus(hasValidSurface: true, isValidPlacement: false)
        #expect(state.showsPlacementFitWarning)
        #expect(state.showsCompactFitWarning)

        state.isPreviewHidden = true
        #expect(!state.showsPlacementFitWarning)

        state.isPreviewHidden = false
        let dims = try #require(DesignDimensions(widthMeters: 0.3, depthMeters: 0.2, heightMeters: 0.1))
        let selected = DesignSceneStatus(
            placedItemCount: 1,
            hasValidSurface: true,
            isValidPlacement: true,
            selectedItemID: UUID(),
            selectedItemDimensions: dims,
            editDimensionsBlocked: true
        )
        state.syncFromSceneStatus(selected, locale: Locale(identifier: "en_US_POSIX"))
        state.sceneStatus = selected
        #expect(!state.showsPlacementFitWarning)
        #expect(state.isEditDimensionsBlocked)
        #expect(state.showsCompactFitWarning)
    }
}
