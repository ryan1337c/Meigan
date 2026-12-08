//
//  DesignInspectorRefreshTests.swift
//  MeiganTests
//
//  Design inspector UI refresh: Dimensions / Rotation tab rule shared by the iPhone header
//  toggle and the iPad tab bar, and the action bar's design-only centred plus.
//  Deletable if the inspector is redesigned again.
//

import Foundation
import Testing
@testable import Meigan

@MainActor
struct DesignInspectorRefreshTests {
    private let posix = Locale(identifier: "en_US_POSIX")

    private func selectedState() throws -> DesignModeState {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        let dims = try #require(DesignDimensions(widthMeters: 0.3, depthMeters: 0.2, heightMeters: 0.1))
        let status = DesignSceneStatus(
            placedItemCount: 1,
            hasValidSurface: true,
            isValidPlacement: true,
            selectedItemID: UUID(),
            selectedItemDimensions: dims
        )
        state.sceneStatus = status
        state.syncFromSceneStatus(status, locale: posix)
        return state
    }

    @Test func rotationTabNeedsASelectedItem() {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        #expect(state.inspectorTab == .dimensions)
        state.selectInspectorTab(.rotation)
        #expect(state.inspectorTab == .dimensions)
        #expect(!state.isShowingRotation)
    }

    @Test func tabsSwitchForASelectedItemAndCloseTheKeypad() throws {
        var state = try selectedState()
        state.beginEditing(.width)
        #expect(state.activeAxis == .width)

        state.selectInspectorTab(.rotation)
        #expect(state.inspectorTab == .rotation)
        #expect(state.activeAxis == nil)

        state.selectInspectorTab(.dimensions)
        #expect(state.inspectorTab == .dimensions)
    }

    @Test func deselectingReturnsToTheDimensionsTab() throws {
        var state = try selectedState()
        state.selectInspectorTab(.rotation)
        let cleared = DesignSceneStatus()
        state.sceneStatus = cleared
        state.syncFromSceneStatus(cleared, locale: posix)
        #expect(state.inspectorTab == .dimensions)
    }

    @Test func placeModesCentreThePlusAndIdentifyDoesNot() {
        func inputs(_ feature: ARFooterFeature) -> ARModeActionBarInputs {
            ARModeActionBarInputs(
                feature: feature, hasValidTarget: true, trackingGuideActive: false,
                isFlattenScanActive: false, canPlaceDesignItem: true, isDesignPlacementBlocked: false,
                isDesignItemSelected: false, flattenSegmentCount: 0, flattenRelocationActive: false,
                flattenScanCornersReady: false
            )
        }
        for feature in [ARFooterFeature.ruler, .flatten, .design] {
            #expect(ARModeActionBarState(inputs(feature)).centersPlace)
        }
        #expect(!ARModeActionBarState(inputs(.identify)).centersPlace)
        #expect(!ARModeActionBarState(inputs(.identify)).showsPlace)
    }
}
