//
//  ARModeActionBarStateTests.swift
//  MeiganTests
//
//  Checks which shared action-bar buttons each mode shows and enables. Safe to delete.
//

import Foundation
import Testing
@testable import Meigan

struct ARModeActionBarStateTests {
    private func inputs(
        _ feature: ARFooterFeature,
        validTarget: Bool = true,
        trackingGuide: Bool = false,
        scanActive: Bool = false,
        canPlaceDesign: Bool = true,
        designBlocked: Bool = false,
        designSelected: Bool = false,
        segments: Int = 0,
        relocating: Bool = false,
        cornersReady: Bool = false
    ) -> ARModeActionBarInputs {
        ARModeActionBarInputs(
            feature: feature,
            hasValidTarget: validTarget,
            trackingGuideActive: trackingGuide,
            isFlattenScanActive: scanActive,
            canPlaceDesignItem: canPlaceDesign,
            isDesignPlacementBlocked: designBlocked,
            isDesignItemSelected: designSelected,
            flattenSegmentCount: segments,
            flattenRelocationActive: relocating,
            flattenScanCornersReady: cornersReady
        )
    }

    @Test func identifyHidesPlaceButOthersShowIt() {
        #expect(!ARModeActionBarState(inputs(.identify)).showsPlace)
        for feature in [ARFooterFeature.ruler, .flatten, .design] {
            #expect(ARModeActionBarState(inputs(feature)).showsPlace)
        }
    }

    @Test func plusIconIsSharedAcrossModes() {
        for feature in [ARFooterFeature.ruler, .flatten, .design, .identify] {
            #expect(ARModeActionBarState(inputs(feature)).placeIcon == "plus.circle.fill")
        }
        #expect(ARModeActionBarState(inputs(.design)).placeAccessibilityLabel == "Place")
    }

    @Test func designPlaceFollowsDesignValidityNotTarget() {
        #expect(ARModeActionBarState(inputs(.design, validTarget: false, canPlaceDesign: true)).placeEnabled)
        #expect(!ARModeActionBarState(inputs(.design, validTarget: true, canPlaceDesign: false)).placeEnabled)
    }

    @Test func rulerPlaceNeedsTargetAndNoGuideOrScan() {
        #expect(ARModeActionBarState(inputs(.ruler)).placeEnabled)
        #expect(!ARModeActionBarState(inputs(.ruler, validTarget: false)).placeEnabled)
        #expect(!ARModeActionBarState(inputs(.ruler, trackingGuide: true)).placeEnabled)
        #expect(!ARModeActionBarState(inputs(.flatten, scanActive: true)).placeEnabled)
    }

    @Test func blockedHintOnlyInDesign() {
        #expect(ARModeActionBarState(inputs(.design, designBlocked: true)).placementHint == "Doesn't fit here")
        #expect(ARModeActionBarState(inputs(.ruler, designBlocked: true)).placementHint == nil)
    }

    @Test func screenshotDisablesForGuideOrScan() {
        #expect(ARModeActionBarState(inputs(.identify)).screenshotEnabled)
        #expect(!ARModeActionBarState(inputs(.identify, trackingGuide: true)).screenshotEnabled)
        #expect(!ARModeActionBarState(inputs(.flatten, scanActive: true)).screenshotEnabled)
    }

    @Test func deleteAndStartScanAppearOnlyWhereTheyApply() {
        #expect(ARModeActionBarState(inputs(.design, designSelected: true)).showsDelete)
        #expect(!ARModeActionBarState(inputs(.ruler, designSelected: true)).showsDelete)
        #expect(ARModeActionBarState(inputs(.flatten, segments: 3)).showsStartScan)
        #expect(!ARModeActionBarState(inputs(.flatten, segments: 3, relocating: true)).showsStartScan)
        #expect(!ARModeActionBarState(inputs(.ruler, segments: 4)).showsStartScan)
    }

    @Test func rulerFlattenAndDesignCentreThePlusIdentifyDoesNot() {
        for feature in [ARFooterFeature.ruler, .flatten, .design] {
            #expect(ARModeActionBarState(inputs(feature)).centersPlace)
            #expect(ARModeActionBarState(inputs(feature)).showsPlace)
        }
        #expect(!ARModeActionBarState(inputs(.identify)).centersPlace)
        #expect(!ARModeActionBarState(inputs(.identify)).showsPlace)
    }

    @Test func sharedActionBarMetricsCoverTheLargerPlusAndSecondaryHitTarget() {
        #expect(ARModeActionBarMetrics.placeFrame == 104)
        #expect(ARModeActionBarMetrics.placeSymbolSize == 92)
        #expect(ARModeActionBarMetrics.secondaryControlSize >= ARModeActionBarMetrics.minTarget)
        #expect(ARModeActionBarMetrics.minTarget >= 44)
    }
}
