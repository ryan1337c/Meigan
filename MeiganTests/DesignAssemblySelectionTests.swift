//
//  DesignAssemblySelectionTests.swift
//  MeiganTests
//
//  Holding an item to select its Design Assembly, the overall dimensions, and what the
//  panel offers while an assembly is selected.
//

import Foundation
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignAssemblySelectionTests {
    private let posix = Locale(identifier: "en_US_POSIX")

    private func box(
        _ w: Double, _ d: Double, _ h: Double,
        at base: SIMD3<Float>,
        yaw: Float = 0
    ) throws -> DesignItem {
        let dimensions = try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))
        return DesignItem(dimensions: dimensions, basePosition: base, yaw: yaw, planeNormal: [0, 1, 0])
    }

    private func isClose(_ a: Float, _ b: Float) -> Bool { abs(a - b) < 1e-4 }

    // MARK: - Hold and tap

    @Test func holdSelectsEverythingConnectedAndTapNarrowsToOnePart() throws {
        let leg = try box(0.05, 0.05, 0.7, at: [0, 0, 0])
        let top = try box(1.2, 0.6, 0.04, at: [0, 0.7, 0])
        let controller = DesignSelectionController()

        controller.selectAssembly(touching: leg.id, in: [leg, top])
        #expect(controller.selection == DesignSelection(touchedItemID: leg.id, itemIDs: [leg.id, top.id]))
        #expect(controller.isSelected)
        // Single-item actions read this, so none of them can reach just one part.
        #expect(controller.selectedItemID == nil)

        #expect(controller.resolveTap(hitItemID: leg.id, isKeypadOpen: false) == .select(leg.id))
        #expect(controller.selectedItemID == leg.id)
        #expect(controller.selectedItemIDs == [leg.id])
    }

    @Test func holdOnAnUnconnectedItemSelectsJustThatItem() throws {
        let chair = try box(0.4, 0.4, 0.5, at: [2, 0, 0])
        let table = try box(1, 1, 0.7, at: [0, 0, 0])
        let controller = DesignSelectionController()

        controller.selectAssembly(touching: chair.id, in: [table, chair])
        #expect(controller.selectedItemID == chair.id)
        #expect(controller.selectedItemIDs == [chair.id])
    }

    @Test func tappingEmptySpaceDeselectsTheAssembly() throws {
        let leg = try box(0.05, 0.05, 0.7, at: [0, 0, 0])
        let top = try box(1.2, 0.6, 0.04, at: [0, 0.7, 0])
        let controller = DesignSelectionController()
        controller.selectAssembly(touching: top.id, in: [leg, top])

        #expect(controller.resolveTap(hitItemID: nil, isKeypadOpen: false) == .deselect)
        #expect(!controller.isSelected)
        #expect(controller.selectedItemIDs.isEmpty)
    }

    @Test func membershipIsWorkedOutOnlyOnTheHold() throws {
        let leg = try box(0.05, 0.05, 0.7, at: [0, 0, 0])
        let top = try box(1.2, 0.6, 0.04, at: [0, 0.7, 0])
        let lamp = try box(0.1, 0.1, 0.3, at: [0, 0.74, 0])
        let controller = DesignSelectionController()

        controller.selectAssembly(touching: top.id, in: [leg, top])
        #expect(controller.selectedItemIDs == [leg.id, top.id])

        controller.selectAssembly(touching: top.id, in: [leg, top, lamp])
        #expect(controller.selectedItemIDs == [leg.id, top.id, lamp.id])
    }

    // MARK: - Overall dimensions

    @Test func overallDimensionsCoverEveryPart() throws {
        let leg = try box(0.05, 0.05, 0.7, at: [0.5, 0, 0])
        let top = try box(1.2, 0.6, 0.04, at: [0, 0.7, 0])
        let bounds = try #require(DesignAssemblyBounds(items: [leg, top], touchedItemID: leg.id))

        #expect(isClose(bounds.extents.x, 1.2))
        #expect(isClose(bounds.extents.y, 0.74))
        #expect(isClose(bounds.extents.z, 0.6))
        #expect(simd_distance(bounds.baseCenter, [0, 0, 0]) < 1e-4)
        #expect(bounds.labelSegments.count == 3)
    }

    @Test func overallDimensionsFollowTheTouchedItemsHeading() throws {
        let yaw: Float = 0.7
        let turned = try box(1.2, 0.6, 0.04, at: [3, 0.7, -2], yaw: yaw)
        let leg = try box(0.05, 0.05, 0.7, at: [3, 0, -2], yaw: yaw)
        let bounds = try #require(DesignAssemblyBounds(items: [turned, leg], touchedItemID: leg.id))
        #expect(isClose(bounds.extents.x, 1.2))
        #expect(isClose(bounds.extents.z, 0.6))
        #expect(isClose(bounds.extents.y, 0.74))
    }

    /// A round part measures its full diameter whichever way the touched item faces.
    @Test func roundPartsMeasureTheirFullDiameter() throws {
        let cylinder = try #require(DesignCylinderDimensions(diameterMeters: 1, heightMeters: 0.04))
        let top = DesignItem(
            shape: .cylinder(cylinder), basePosition: [0, 0.7, 0], yaw: 0, planeNormal: [0, 1, 0]
        )
        let leg = try box(0.05, 0.05, 0.7, at: [0, 0, 0], yaw: 0.33)
        let bounds = try #require(DesignAssemblyBounds(items: [top, leg], touchedItemID: leg.id))
        #expect(isClose(bounds.extents.x, 1))
        #expect(isClose(bounds.extents.z, 1))
    }

    @Test func announcementGivesPartCountAndDimensions() {
        let summary = DesignAssemblySummary(
            partCount: 3, widthMeters: 1.2, depthMeters: 0.6, heightMeters: 0.74
        )
        #expect(summary.announcement(unit: .centimeters)
            == "Selected assembly, 3 parts, 120.0 cm by 60.0 cm by 74.0 cm")
    }

    // MARK: - Panel state

    private let table = DesignAssemblySummary(
        partCount: 5, widthMeters: 1.2, depthMeters: 0.6, heightMeters: 0.74
    )

    private func publish(_ status: DesignSceneStatus, to state: inout DesignModeState) {
        state.sceneStatus = status
        state.syncFromSceneStatus(status, locale: posix)
    }

    @Test func panelShowsOverallDimensionsReadOnly() {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        let newItemDraft = state.draft
        publish(DesignSceneStatus(placedItemCount: 5, selectedAssembly: table), to: &state)

        #expect(state.hasSelection)
        #expect(!state.isEditingSelectedItem)
        #expect(state.panelTitle == "Assembly · 5 parts")
        #expect(state.summaryReadouts(locale: posix).map(\.text) == ["120", "60", "74"])
        #expect(state.draft == newItemDraft)

        state.draft.switchUnit(to: .meters, locale: posix)
        #expect(state.summaryReadouts(locale: posix).map(\.text) == ["1.2", "0.6", "0.74"])
    }

    @Test func selectingAnAssemblyClosesTheKeypadAndOffersNoSingleItemActions() {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        state.beginEditing(.width)
        publish(DesignSceneStatus(placedItemCount: 5, selectedAssembly: table), to: &state)

        #expect(!state.isKeypadOpen)
        state.selectInspectorTab(.rotation)
        #expect(state.inspectorTab == .dimensions)
        state.selectShapeKind(.sphere, locale: posix)
        #expect(state.selectedShapeKind == .box)
        #expect(state.sceneInput(locale: posix).editingItemID == nil)
        #expect(!state.showsPlacementFitWarning)
    }

    @Test func switchingBetweenAPartAndItsAssemblyKeepsTheNewItemDraft() throws {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        state.draft.widthText = "123"
        let part = try #require(DesignDimensions(widthMeters: 0.05, depthMeters: 0.05, heightMeters: 0.7))
        let partStatus = DesignSceneStatus(
            placedItemCount: 5, selectedItemID: UUID(), selectedItemDimensions: part
        )

        publish(partStatus, to: &state)
        #expect(state.isEditingSelectedItem)
        publish(DesignSceneStatus(placedItemCount: 5, selectedAssembly: table), to: &state)
        #expect(!state.isEditingSelectedItem)
        publish(partStatus, to: &state)
        #expect(state.draft.validatedDimensions(locale: posix) == part)
        publish(DesignSceneStatus(placedItemCount: 5), to: &state)
        #expect(!state.hasSelection)
        #expect(state.draft.widthText == "123")
    }
}
