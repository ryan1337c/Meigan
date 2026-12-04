//
//  DesignBoxDefaultDimensionTests.swift
//  MeiganTests
//
//  Box (and catalog) starting dimensions. Safe to delete.
//

import Foundation
import Testing
import simd
@testable import Meigan

struct DesignBoxDefaultDimensionTests {
    private let us = Locale(identifier: "en_US_POSIX")
    private let halfMeter = DesignDimensions.defaultDimensions

    @Test func catalogAndBoxDefaultsAreHalfMeterCube() {
        #expect(DesignDimensions.defaultWidthMeters == 0.25)
        #expect(DesignDimensions.defaultDepthMeters == 0.25)
        #expect(DesignDimensions.defaultHeightMeters == 0.25)
        #expect(DesignShapeCatalog.defaultBoxDimensions == halfMeter)
        #expect(DesignShapeCatalog.entry(for: .box).defaultShape == .box(halfMeter))
    }

    @Test func newSessionStartsWithBoxDefaultsInTheActiveUnit() {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        #expect(state.draft.widthText == "25")
        #expect(state.draft.depthText == "25")
        #expect(state.draft.heightText == "25")
        #expect(state.draft.validatedDimensions(locale: us) == halfMeter)
        #expect(state.canPlace(locale: us))
    }

    @Test func seedingTheUnitConvertsDefaultsWithoutDrift() {
        var state = DesignModeState()
        state.seedInitialUnitIfNeeded(from: .imperial, locale: us)
        #expect(state.draft.unit == .inches)
        #expect(state.draft.validatedDimensions(locale: us) == halfMeter)

        state.draft.switchUnit(to: .meters, locale: us)
        #expect(state.draft.validatedDimensions(locale: us) == halfMeter)
        #expect(state.draft.widthText == "0.25")
    }

    @Test func switchingShapesLoadsThatShapesCatalogDefaults() throws {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        state.selectShapeKind(.cylinder, locale: us)
        let cylinder = try #require(state.draft.validatedShape(locale: us))
        #expect(cylinder == DesignShapeCatalog.entry(for: .cylinder).defaultShape)
        #expect(state.canPlace(locale: us))

        state.selectShapeKind(.box, locale: us)
        #expect(state.draft.validatedDimensions(locale: us) == halfMeter)
    }

    @Test func selectingAPlacedItemShowsItsDimensionsNotDefaults() throws {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        let placed = try #require(DesignDimensions(widthMeters: 1.2, depthMeters: 0.8, heightMeters: 0.3))
        state.syncFromSceneStatus(
            DesignSceneStatus(
                selectedItemID: UUID(),
                selectedItemShape: .box(placed)
            ),
            locale: us
        )
        #expect(state.draft.validatedDimensions(locale: us) == placed)
        #expect(state.draft.widthText == "120")
        #expect(state.draft.depthText == "80")
        #expect(state.draft.heightText == "30")
    }

    @Test func clearingADefaultFieldDisablesPlace() {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        state.draft.heightText = ""
        #expect(!state.canPlace(locale: us))
    }
}
