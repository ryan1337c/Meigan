//
//  DesignAssemblyWidthDepthPanelTests.swift
//  MeiganTests
//
//  Editing a selected Design Assembly's width and depth from the panel, through the real
//  coordinator and back (no AR frame, so placed items only).
//

import Foundation
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignAssemblyWidthDepthPanelTests {
    private let posix = Locale(identifier: "en_US_POSIX")

    private func box(_ w: Double, _ d: Double, _ h: Double) throws -> DesignShape {
        .box(try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h)))
    }

    private struct Room {
        let harness: DesignPanelHarness
        let leg: DesignItem
        let top: DesignItem

        @MainActor func item(_ item: DesignItem) throws -> DesignItem {
            try #require(harness.coordinator.designCoordinatorState.session.item(withID: item.id))
        }

        @MainActor func top(_ parameter: DesignShapeParameterID) throws -> Double {
            try #require(try item(top).shape.parameterValue(for: parameter))
        }
    }

    /// A 120 × 60 cm top on one leg near its right edge, held, with a post whose near side is at `postX`.
    private func heldTable(
        unit: DesignInputUnit = .centimeters, postX: Float? = nil, roundTop: Bool = false
    ) async throws -> Room {
        let harness = DesignPanelHarness(unit: unit, locale: posix)
        let leg = try harness.place(try box(0.05, 0.05, 0.7), at: [0.4, 0, -1])
        let topShape = roundTop
            ? DesignShape.cylinder(try #require(DesignCylinderDimensions(diameterMeters: 1, heightMeters: 0.04)))
            : try box(1.2, 0.6, 0.04)
        let top = try harness.place(topShape, at: [0, 0.7, -1])
        if let postX { try harness.place(try box(0.02, 0.02, 2), at: [postX + 0.01, 0, -1]) }
        harness.coordinator.handleDesignSceneHold(hitItemID: top.id)
        await harness.settle()
        return Room(harness: harness, leg: leg, top: top)
    }

    private func type(_ text: String, for parameter: DesignShapeParameterID, into harness: DesignPanelHarness) async {
        harness.state.beginEditing(parameter)
        for end in text.indices {
            harness.state.activeDraft[parameter] = String(text[...end])
            await harness.settle()
        }
    }

    // MARK: - Controls

    @Test(arguments: DesignInputUnit.allCases)
    func everyControlStopsAtContactInEveryUnit(unit: DesignInputUnit) async throws {
        // Each edge moves by half, so the post is reached at 120.6 cm.
        let stepper = try await heldTable(unit: unit, postX: 0.603)
        for _ in 0..<3 {
            stepper.harness.state.activeDraft.step(.width, by: 1, locale: posix)
            await stepper.harness.settle()
        }
        #expect(abs(try stepper.top(.width) - 1.206) <= 0.001)

        let slider = try await heldTable(unit: unit, postX: 0.603)
        slider.harness.state.activeDraft.setValue(unit.value(fromMeters: 2), for: .width, locale: posix)
        await slider.harness.settle()
        #expect(abs(try slider.top(.width) - 1.206) <= 0.001)

        let keypad = try await heldTable(unit: unit, postX: 0.603)
        let text = unit.formatForInput(meters: 2, locale: posix, maxFractionDigits: unit.inputFractionDigits)
        await type(text, for: .width, into: keypad.harness)
        #expect(abs(try keypad.top(.width) - 1.206) <= 0.001)
    }

    @Test func stepsWidenTheTopAndMoveTheLegWithItsEdge() async throws {
        let room = try await heldTable()
        for _ in 0..<2 {
            room.harness.state.activeDraft.step(.width, by: 1, locale: posix)
            await room.harness.settle()
        }
        room.harness.state.activeDraft.step(.depth, by: -1, locale: posix)
        await room.harness.settle()
        #expect(room.harness.state.activeDraft[.width] == "121")
        #expect(room.harness.state.activeDraft[.depth] == "59.5")
        #expect(room.harness.state.activeDraft[.height] == "74")
        #expect(abs(try room.top(.width) - 1.21) < 1e-6)
        #expect(abs(try room.top(.depth) - 0.595) < 1e-6)
        #expect(try room.item(room.leg).shape == room.leg.shape)
        #expect(simd_distance(try room.item(room.leg).basePosition, [0.405, 0, -1]) < 1e-5)
    }

    // MARK: - What the panel shows

    @Test func aBlockedStepShowsTheRealWidthAndNeverStoresTheRoundedText() async throws {
        let room = try await heldTable(postX: 0.60321)
        for _ in 0..<2 {
            room.harness.state.activeDraft.setValue(200, for: .width, locale: posix)
            await room.harness.settle()
            #expect(!room.harness.state.isEditDimensionsBlocked)
        }
        let exact = try room.top(.width)
        let shown = try #require(Double(room.harness.state.activeDraft[.width]))
        #expect(abs(exact - 1.20642) <= 0.001 && exact != shown / 100)

        // Changing another dimension, the unit or the selection doesn't set the width.
        room.harness.state.activeDraft.step(.height, by: 1, locale: posix)
        await room.harness.settle()
        room.harness.state.activeDraft.step(.depth, by: 1, locale: posix)
        await room.harness.settle()
        room.harness.state.draft.switchUnit(to: .meters, locale: posix)
        await room.harness.settle()
        room.harness.coordinator.handleDesignSceneHold(hitItemID: room.leg.id)
        await room.harness.settle()
        #expect(try room.top(.width) == exact)
        #expect(abs(try room.top(.depth) - 0.605) < 1e-6)
    }

    @Test func typedTextIsLeftAloneUntilTheKeypadCloses() async throws {
        let room = try await heldTable(postX: 0.65)
        await type("200", for: .width, into: room.harness)
        #expect(room.harness.state.isKeypadOpen)
        #expect(room.harness.state.activeDraft[.width] == "200")
        #expect(room.harness.state.isEditDimensionsBlocked)

        room.harness.state.endEditing(locale: posix)
        #expect(!room.harness.state.isEditDimensionsBlocked)
        #expect(room.harness.state.activeDraft[.width].hasPrefix("130"))
    }

    @Test func movingToAnotherFieldShowsTheRealSizeOfTheOneLeft() async throws {
        let room = try await heldTable(postX: 0.65)
        await type("200", for: .width, into: room.harness)
        let width = try room.top(.width)
        room.harness.state.focusNext()
        #expect(room.harness.state.activeAxis == .depth)
        #expect(room.harness.state.activeDraft[.width].hasPrefix("130"))
        await type("80", for: .depth, into: room.harness)
        #expect(try room.top(.width) == width)
        #expect(try room.top(.depth) == 0.8)
    }

    // MARK: - Unavailable

    @Test func aRoundTopLeavesOnlyHeightEditable() async throws {
        let room = try await heldTable(roundTop: true)
        #expect(room.harness.state.assemblyResizeBlock(for: .width) == .cannotStretch(.cylinder, .width))
        #expect(room.harness.state.assemblyResizeBlock(for: .depth) == .cannotStretch(.cylinder, .depth))
        #expect(room.harness.state.assemblyResizeBlock(for: .height) == nil)

        for parameter in [DesignShapeParameterID.width, .depth] {
            room.harness.state.activeDraft.step(parameter, by: 1, locale: posix)
            await room.harness.settle()
            #expect(room.harness.state.activeDraft[parameter] == "100")
            room.harness.state.beginEditing(parameter)
            #expect(!room.harness.state.isKeypadOpen)
        }
        #expect(try room.item(room.top) == room.top)
        #expect(try room.item(room.leg) == room.leg)

        room.harness.state.activeDraft.step(.height, by: 1, locale: posix)
        await room.harness.settle()
        #expect(room.harness.state.activeDraft[.height] == "74.5")
    }

    @Test func everyDimensionIsShownButTheKeypadSkipsUnavailableOnes() async throws {
        let room = try await heldTable()
        #expect(room.harness.state.activeParameterSchema.map(\.id) == [.width, .depth, .height])
        #expect(room.harness.state.editableParameterSchema.map(\.id) == [.width, .depth, .height])

        let round = try await heldTable(roundTop: true)
        #expect(round.harness.state.activeParameterSchema.map(\.id) == [.width, .depth, .height])
        #expect(round.harness.state.editableParameterSchema.map(\.id) == [.height])
        round.harness.state.beginEditing(.height)
        round.harness.state.focusPrevious()
        #expect(round.harness.state.activeAxis == .height)
    }

    @Test func theSpokenReasonNamesTheDimension() {
        #expect(DesignUnavailableReason(controlName: "Width", text: "Because").spokenText == "Width unavailable. Because")
        #expect(DesignUnavailableReason(controlName: "Height", text: "Because").spokenText == "Height unavailable. Because")
    }

    // MARK: - During a pinch

    /// The next pinch step would overwrite it, and it must not be applied late either.
    @Test(arguments: [DesignShapeParameterID.width, .depth, .height])
    func aRequestDuringAPinchIsIgnored(parameter: DesignShapeParameterID) async throws {
        let room = try await heldTable()
        let design = room.harness.coordinator.designCoordinatorState
        let pinch = DesignPinchController(coordinator: room.harness.coordinator)
        design.pinchController = pinch
        #expect(pinch.begin())
        await room.harness.settle()

        let shown = room.harness.state.activeDraft[parameter]
        room.harness.state.activeDraft.step(parameter, by: 1, locale: posix)
        await room.harness.settle()
        #expect(design.session.items == [room.leg, room.top])
        #expect(room.harness.state.activeDraft[parameter] == shown)

        pinch.end()
        await room.harness.settle()
        #expect(design.session.items == [room.leg, room.top])
    }
}
