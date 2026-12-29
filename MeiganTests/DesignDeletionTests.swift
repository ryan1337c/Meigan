//
//  DesignDeletionTests.swift
//  MeiganTests
//
//  Deleting the selection through the real coordinator and panel state: one item goes at once,
//  a Design Assembly only after the user confirms.
//

import CoreGraphics
import Foundation
import RealityKit
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignDeletionTests {
    private let posix = Locale(identifier: "en_US_POSIX")

    private func box(_ w: Double, _ d: Double, _ h: Double) throws -> DesignShape {
        .box(try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h)))
    }

    /// A leg, a tabletop and a lamp stacked in contact, plus a chair standing apart.
    private struct Room {
        let harness: DesignPanelHarness
        let leg: DesignItem
        let top: DesignItem
        let lamp: DesignItem
        let chair: DesignItem

        @MainActor var placedIDs: Set<UUID> {
            Set(harness.coordinator.designCoordinatorState.session.items.map(\.id))
        }

        @MainActor var selectedIDs: Set<UUID> {
            harness.coordinator.designCoordinatorState.selectionController.selectedItemIDs
        }

        var tableIDs: Set<UUID> { [leg.id, top.id, lamp.id] }
    }

    private func room() throws -> Room {
        let harness = DesignPanelHarness(unit: .centimeters, locale: posix)
        return Room(
            harness: harness,
            leg: try harness.place(try box(0.05, 0.05, 0.7), at: [0, 0, -1]),
            top: try harness.place(try box(1.2, 0.6, 0.04), at: [0, 0.7, -1]),
            lamp: try harness.place(try box(0.1, 0.1, 0.3), at: [0, 0.74, -1]),
            chair: try harness.place(try box(0.4, 0.4, 0.5), at: [3, 0, -1])
        )
    }

    private func roomWithTableSelected() async throws -> Room {
        let room = try room()
        room.harness.coordinator.handleDesignSceneHold(hitItemID: room.top.id)
        await room.harness.settle()
        return room
    }

    private func actionBar(_ state: DesignModeState, rowActions: Bool) -> ARModeActionBarState {
        ARModeActionBarState(
            ARModeActionBarInputs(
                feature: .design, hasValidTarget: true, trackingGuideActive: false,
                isFlattenScanActive: false, canPlaceDesignItem: false, isDesignPlacementBlocked: false,
                hasDesignSelection: state.hasSelection, flattenSegmentCount: 0,
                flattenRelocationActive: false, flattenScanCornersReady: false,
                showsDesignRowActions: rowActions
            )
        )
    }

    // MARK: - Delete button

    /// Row actions are on for portrait phones, off for landscape and iPad.
    @Test(arguments: [true, false])
    func deleteReplacesResetForAnAssemblyInEveryLayout(rowActions: Bool) async throws {
        let room = try await roomWithTableSelected()
        let bar = actionBar(room.harness.state, rowActions: rowActions)
        #expect(bar.showsDelete)
        #expect(!bar.showsReset)
    }

    // MARK: - Confirming

    @Test func anAssemblyAsksFirstAndCancellingChangesNothing() async throws {
        let room = try await roomWithTableSelected()

        let didDelete = room.harness.state.requestDeletion()
        #expect(!didDelete)
        #expect(room.harness.state.deletionPrompt == "Delete 3 items?")
        await room.harness.settle()
        #expect(room.placedIDs.count == 4)

        room.harness.state.cancelAssemblyDeletion()
        await room.harness.settle()
        #expect(room.harness.state.deletionPrompt == nil)
        #expect(room.placedIDs.count == 4)
        #expect(room.selectedIDs == room.tableIDs)
        #expect(room.harness.state.hasSelection)
    }

    @Test func confirmingRemovesEveryPartAndClearsTheSelection() async throws {
        let room = try await roomWithTableSelected()
        room.harness.state.requestDeletion()
        let didDelete = room.harness.state.confirmAssemblyDeletion()
        #expect(didDelete)
        #expect(room.harness.state.deletionPrompt == nil)
        await room.harness.settle()

        #expect(room.placedIDs == [room.chair.id])
        #expect(room.selectedIDs.isEmpty)
        #expect(!room.harness.state.hasSelection)
    }

    @Test func aSingleItemIsDeletedWithoutAsking() async throws {
        let room = try room()
        room.harness.coordinator.handleDesignSceneTap(hitItemID: room.lamp.id)
        await room.harness.settle()

        let didDelete = room.harness.state.requestDeletion()
        #expect(didDelete)
        #expect(room.harness.state.deletionPrompt == nil)
        await room.harness.settle()
        #expect(room.placedIDs == [room.leg.id, room.top.id, room.chair.id])
        #expect(!room.harness.state.hasSelection)
    }

    @Test func freedSlotsAreAvailableStraightAway() async throws {
        let room = try room()
        let pebble = try box(0.1, 0.1, 0.1)
        for index in room.placedIDs.count..<DesignSession.defaultMaxCount {
            try room.harness.place(pebble, at: [Float(index) + 5, 0, -1])
        }
        room.harness.coordinator.handleDesignSceneHold(hitItemID: room.top.id)
        await room.harness.settle()
        #expect(room.harness.state.sceneStatus.slotsLeft == 0)

        room.harness.state.requestDeletion()
        room.harness.state.confirmAssemblyDeletion()
        await room.harness.settle()
        #expect(room.harness.state.sceneStatus.slotsLeft > 0)
        for index in 0..<3 {
            try room.harness.place(pebble, at: [Float(index) - 9, 0, -1])
        }
        #expect(room.harness.coordinator.designCoordinatorState.session.slotsLeft == 0)
    }

    // MARK: - Selection changes while the prompt is open

    @Test func thePromptClosesWhenTheSelectionChanges() async throws {
        let room = try await roomWithTableSelected()
        room.harness.state.requestDeletion()
        room.harness.coordinator.handleDesignSceneTap(hitItemID: room.chair.id)
        await room.harness.settle()

        #expect(room.harness.state.deletionPrompt == nil)
        let didDelete = room.harness.state.confirmAssemblyDeletion()
        #expect(!didDelete)
        await room.harness.settle()
        #expect(room.placedIDs.count == 4)
        #expect(room.selectedIDs == [room.chair.id])
    }

    /// The scene can change before the panel hears about it, so the scene checks again.
    @Test(arguments: [true, false])
    func aConfirmationNeverDeletesANewerSelection(isNewSelectionAnAssembly: Bool) async throws {
        let room = try await roomWithTableSelected()
        room.harness.state.requestDeletion()
        if isNewSelectionAnAssembly {
            try room.harness.place(try box(0.1, 0.1, 0.1), at: [3, 0.5, -1])
            room.harness.coordinator.handleDesignSceneHold(hitItemID: room.chair.id)
        } else {
            room.harness.coordinator.handleDesignSceneTap(hitItemID: room.top.id)
        }
        let placed = room.placedIDs
        let selected = room.selectedIDs

        let didDelete = room.harness.state.confirmAssemblyDeletion()
        #expect(didDelete)
        await room.harness.settle()
        #expect(room.placedIDs == placed)
        #expect(room.selectedIDs == selected)
    }

    // MARK: - Scene and VoiceOver

    @Test func theSceneKeepsNoHighlightOrLabelsOfTheDeletedAssembly() async throws {
        let room = try room()
        let arView = ARView(frame: .zero)
        let renderer = DesignItemRenderer(in: arView)
        let design = room.harness.coordinator.designCoordinatorState
        design.renderer = renderer
        for item in design.session.items {
            renderer.addPlacedItem(item)
        }
        room.harness.coordinator.handleDesignSceneHold(hitItemID: room.top.id)
        room.harness.coordinator.updateDesignPlacedBillboards(camWorld: [0, 1.5, 1], camUp: [0, 1, 0])
        await room.harness.settle()
        #expect(renderer.assemblyOverlay != nil)

        room.harness.state.requestDeletion()
        room.harness.state.confirmAssemblyDeletion()
        await room.harness.settle()
        #expect(renderer.placedEntries.map(\.item.id) == [room.chair.id])
        #expect(renderer.selectedItemIDs.isEmpty)
        #expect(renderer.assemblyOverlay == nil)
        #expect(renderer.labelsContainer.children.isEmpty)
    }

    @Test func voiceOverHearsHowManyItemsWereDeleted() {
        #expect(DesignDeleteRequest(itemIDs: [UUID()], token: 1).announcement == "Design item deleted")
        #expect(DesignDeleteRequest(itemIDs: [UUID(), UUID(), UUID()], token: 1).announcement == "3 items deleted")
    }
}
