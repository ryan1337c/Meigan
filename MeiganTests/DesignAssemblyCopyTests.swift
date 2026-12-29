//
//  DesignAssemblyCopyTests.swift
//  MeiganTests
//
//  Copying a Design Assembly: hold a table, tap Copy, aim and tap +, with the panel and the
//  coordinator exchanging state as they do in the app (no AR frame, so no scene checks).
//

import Foundation
import RealityKit
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignAssemblyCopyTests {
    private let posix = Locale(identifier: "en_US_POSIX")

    /// Panel and coordinator with a placed table, held so that all five parts are selected.
    private func harnessHoldingTable() async throws -> (DesignPanelHarness, [DesignItem]) {
        let harness = DesignPanelHarness(unit: .centimeters, locale: posix)
        let table = try DesignAssemblySamples.table(at: [0, 0, -1])
        try #require(session(harness).place(table))
        harness.coordinator.handleDesignSceneHold(hitItemID: table[0].id)
        await harness.settle()
        return (harness, table)
    }

    private func harnessCopyingTable() async throws -> (DesignPanelHarness, [DesignItem]) {
        let (harness, table) = try await harnessHoldingTable()
        await copySelection(harness)
        return (harness, table)
    }

    private func copySelection(_ harness: DesignPanelHarness) async {
        harness.state.copySelection()
        await harness.settle()
    }

    private func session(_ harness: DesignPanelHarness) -> DesignSession {
        harness.coordinator.designCoordinatorState.session
    }

    /// Fills the session with loose items, far from everything else, until `left` slots remain.
    private func fillSession(_ harness: DesignPanelHarness, leaving left: Int) async throws {
        while session(harness).count < session(harness).maxCount - left {
            let x = Float(50 + session(harness).count)
            try harness.place(DesignShapeCatalog.entry(for: .box).defaultShape, at: [x, 0, 0])
        }
        harness.coordinator.publishDesignSceneStatus(hasValidSurface: true, isValidPlacement: true)
        await harness.settle()
    }

    private func shownPreviewParts(_ harness: DesignPanelHarness) throws -> [DesignPreviewPart] {
        try #require(harness.coordinator.designCoordinatorState.renderer).previewParts.filter(\.visual.root.isEnabled)
    }

    // MARK: - Clear All

    @Test func clearAllEndsCopying() async throws {
        let (harness, _) = try await harnessCopyingTable()
        #expect(harness.state.isCopying)

        harness.coordinator.clearDesignSessionAndVisuals()
        await harness.settle()
        #expect(!harness.state.isCopying)
        #expect(harness.state.shownAssembly == nil)
        #expect(harness.coordinator.designCoordinatorState.placementTemplate?.parts.count == 1)
    }

    @Test func clearAllGivesBackTheSizeForNewItems() async throws {
        let harness = DesignPanelHarness(unit: .centimeters, locale: posix)
        harness.state.draft.setValue(33, for: .width, locale: posix)
        try harness.placeAndSelect(DesignShapeCatalog.entry(for: .sphere).defaultShape, at: [0, 0, -1])
        await harness.settle()
        await copySelection(harness)
        #expect(harness.state.draft.shapeKind == .sphere)

        harness.coordinator.clearDesignSessionAndVisuals()
        await harness.settle()
        #expect(harness.state.draft.shapeKind == .box)
        #expect(harness.state.draft.widthText == "33")
    }

    // MARK: - Starting a copy

    @Test func copyDeselectsTheAssemblyAndShowsItsSizeReadOnly() async throws {
        let (harness, table) = try await harnessHoldingTable()
        #expect(harness.state.canCopySelection)
        #expect(!harness.state.isCopying)

        await copySelection(harness)
        #expect(harness.state.isCopying)
        #expect(!harness.state.hasSelection)
        #expect(!harness.state.canCopySelection)
        #expect(session(harness).items == table)
        #expect(harness.state.shownAssembly?.partCount == 5)
        #expect(harness.state.panelTitle == "Copying assembly")
        #expect(harness.state.summaryReadouts(locale: posix).map(\.text) == ["120", "60", "74"])
        #expect(harness.state.previewedShapeKind == nil)
    }

    @Test func changingTheUnitWhileCopyingConvertsTheReadoutAndIsKept() async throws {
        let (harness, _) = try await harnessCopyingTable()
        harness.state.draft.switchUnit(to: .meters, locale: posix)
        #expect(harness.state.summaryReadouts(locale: posix).map(\.text) == ["1.2", "0.6", "0.74"])
        harness.state.endCopying(locale: posix)
        #expect(harness.state.draft.unit == .meters)
    }

    @Test func anUnfinishedNewItemSizeDoesNotStopTheCopy() async throws {
        let (harness, _) = try await harnessHoldingTable()
        harness.state.draft.widthText = ""
        await copySelection(harness)
        #expect(harness.state.canPlace(locale: posix))
        #expect(harness.tapPlus(at: [5, 0, 0]) != nil)
        harness.state.endCopying(locale: posix)
        #expect(harness.state.draft.widthText == "")
    }

    // MARK: - Aiming and placing

    @Test func previewShowsEveryPartWherePlusPlacesIt() async throws {
        let (harness, table) = try await harnessCopyingTable()

        // The camera is on the target's +X side, which is a heading of 90 degrees.
        let target = SIMD3<Float>(5, 0.4, -3)
        harness.aim(at: target, from: target + [1.5, 1, 0])
        let preview = try shownPreviewParts(harness).map(\.visual.root)
        #expect(preview.count == 5)

        #expect(harness.tapPlus(at: target) != nil)
        let copies = Array(session(harness).items.suffix(5))
        #expect(session(harness).count == 10)
        #expect(copies.map(\.shape) == table.map(\.shape))
        #expect(copies.allSatisfy { abs($0.yaw - .pi / 2) < 1e-3 })
        for (entity, copy) in zip(preview, copies) {
            #expect(simd_distance(entity.position, copy.renderOrigin) < 1e-4)
        }
        // The first leg was at (-0.55, -0.25) from the middle; a quarter turn puts it at (-0.25, 0.55).
        #expect(simd_distance(copies[0].basePosition, target + [-0.25, 0, 0.55]) < 1e-3)
        #expect(Array(session(harness).items.prefix(5)) == table)
    }

    @Test func holdingAPlacedCopySelectsOnlyThatCopy() async throws {
        let (harness, _) = try await harnessCopyingTable()
        let target = SIMD3<Float>(5, 0.4, -3)
        harness.aim(at: target, from: target + [1.3, 1, 0.4])
        harness.tapPlus(at: target)
        let copies = session(harness).items.suffix(5)

        harness.coordinator.handleDesignSceneHold(hitItemID: try #require(copies.first).id)
        #expect(harness.coordinator.designCoordinatorState.selectionController.selectedItemIDs == Set(copies.map(\.id)))
    }

    @Test func aBlockedCopyIsShownWholeInRedAndNotPlaced() async throws {
        let (harness, _) = try await harnessCopyingTable()
        let design = harness.coordinator.designCoordinatorState
        design.fitHysteresis.record(.blockedWhole, at: 0)
        harness.aim(at: [5, 0, 0], from: [5, 1, 2])
        await harness.settle()

        let parts = try shownPreviewParts(harness)
        #expect(parts.count == 5)
        #expect(parts.filter(\.usesCoralFill).count == 5)
        #expect(parts.filter(\.visual.prohibitionIcon.isEnabled).count == 1)
        #expect(harness.state.showsPlacementFitWarning)
        #expect(harness.tapPlus(at: [5, 0, 0]) == nil)
        #expect(session(harness).count == 5)
    }

    @Test func previewStaysHiddenUntilTheReticleLeavesTheWholeCopy() async throws {
        let (harness, _) = try await harnessCopyingTable()
        let design = harness.coordinator.designCoordinatorState
        // Leave room for another copy, so only the suppression can hide the preview.
        design.session.clear()
        let target = SIMD3<Float>(5, 0, 0), camera = SIMD3<Float>(5, 1, 2)
        harness.aim(at: target, from: camera)
        harness.tapPlus(at: target)

        harness.aim(at: target + [0.4, 0, 0], from: camera) // under the top, between the legs
        #expect(design.previewSuppression != nil)
        #expect(try shownPreviewParts(harness).isEmpty)
        harness.aim(at: target + [0.7, 0, 0], from: camera)
        #expect(design.previewSuppression == nil)
        #expect(try shownPreviewParts(harness).count == 5)
    }

    @Test func movingThePreviewReusesItsEntitiesAndMeshes() async throws {
        let (harness, _) = try await harnessCopyingTable()
        func identities() throws -> [ObjectIdentifier] {
            try shownPreviewParts(harness).flatMap { part in
                [ObjectIdentifier(part.visual.root)] + [part.visual.fill.model?.mesh].compactMap { $0.map(ObjectIdentifier.init) }
            }
        }
        harness.aim(at: [5, 0, 0], from: [5, 1, 2])
        let first = try identities()
        harness.aim(at: [6, 0, 0], from: [7, 1, 2])
        #expect(try identities() == first)
        #expect(first.count == 10)
    }

    // MARK: - Slots

    @Test func tooFewSlotsIsSaidBeforePlacingAndPlacesNothing() async throws {
        let (harness, _) = try await harnessHoldingTable()
        try await fillSession(harness, leaving: 3)
        #expect(harness.state.placementLimitMessage == nil) // nothing is being placed yet
        await copySelection(harness)

        #expect(harness.state.placementLimitMessage == "Needs 5 slots, 3 left")
        #expect(!harness.state.hasRoomToPlace)
        #expect(!harness.state.showsPlacementFitWarning)
        let count = session(harness).count
        #expect(harness.tapPlus(at: [5, 0, 0]) == nil)
        #expect(session(harness).count == count)

        for item in session(harness).items.suffix(2) { session(harness).remove(id: item.id) }
        harness.coordinator.publishDesignSceneStatus(hasValidSurface: true, isValidPlacement: true)
        await harness.settle()
        #expect(harness.state.placementLimitMessage == nil)
        #expect(harness.state.hasRoomToPlace)
        #expect(harness.tapPlus(at: [5, 0, 0]) != nil)
    }

    @Test func aFullSessionStillExplainsItselfForSingleItems() async throws {
        let harness = DesignPanelHarness(unit: .centimeters, locale: posix)
        try await fillSession(harness, leaving: 1)
        #expect(harness.state.hasRoomToPlace)
        #expect(harness.state.placementLimitMessage == nil)
        try await fillSession(harness, leaving: 0)
        #expect(!harness.state.hasRoomToPlace)
        #expect(harness.state.placementLimitMessage?.hasPrefix("Maximum of \(DesignSession.defaultMaxCount) items") == true)
    }

    // MARK: - Interrupting and ending a copy

    @Test func copyingResumesAfterAnItemWasSelected() async throws {
        let (harness, table) = try await harnessCopyingTable()
        harness.coordinator.handleDesignSceneTap(hitItemID: table[4].id)
        await harness.settle()
        #expect(harness.state.shownAssembly == nil)
        #expect(harness.state.validatedShape(locale: posix) == table[4].shape)

        harness.coordinator.handleDesignSceneTap(hitItemID: nil)
        await harness.settle()
        #expect(harness.state.shownAssembly?.partCount == 5)
        harness.tapPlus(at: [5, 0, 0])
        #expect(session(harness).count == 10)
    }

    @Test func choosingAShapeEndsCopyingAndKeepsTheNewItemSize() async throws {
        let (harness, _) = try await harnessHoldingTable()
        harness.state.draft.widthText = "33"
        await copySelection(harness)

        harness.state.selectShapeKind(.box, locale: posix)
        await harness.settle()
        #expect(!harness.state.isCopying)
        #expect(harness.state.shownAssembly == nil)
        #expect(harness.state.previewedShapeKind == .box)
        #expect(harness.state.draft.widthText == "33")
        harness.aim(at: [5, 0, 0], from: [5, 1, 2])
        #expect(try shownPreviewParts(harness).count == 1)
        harness.tapPlus(at: [5, 0, 0])
        #expect(session(harness).count == 6)
    }

    @Test func leavingDesignModeEndsCopying() async throws {
        let (harness, _) = try await harnessCopyingTable()
        harness.state.endCopying(locale: posix)
        harness.state.syncFromSceneStatus(harness.state.sceneStatus, locale: posix) // as on return
        #expect(!harness.state.isCopying)
        #expect(harness.state.placementTemplate(locale: posix)?.parts.count == 1)
    }

    @Test func copyingASingleItemAfterAnAssemblyGivesBackTheSameNewItemSize() async throws {
        let (harness, table) = try await harnessHoldingTable()
        harness.state.draft.widthText = "33"
        await copySelection(harness)
        harness.coordinator.handleDesignSceneTap(hitItemID: table[4].id)
        await harness.settle()
        await copySelection(harness)
        #expect(harness.state.placementTemplate(locale: posix) == DesignPlacementTemplate(copying: table[4]))

        // And back to the assembly, which must not inherit the tabletop's size.
        harness.coordinator.handleDesignSceneHold(hitItemID: table[0].id)
        await harness.settle()
        await copySelection(harness)
        #expect(harness.state.placementTemplate(locale: posix)?.parts.count == 5)
        harness.state.endCopying(locale: posix)
        #expect(harness.state.draft.widthText == "33")
    }
}
