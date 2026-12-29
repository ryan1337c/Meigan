//
//  DesignAssemblyHeightPanelTests.swift
//  MeiganTests
//
//  Editing a selected Design Assembly's height from the panel, through the real coordinator and
//  back (no AR frame, so placed items only).
//

import Foundation
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignAssemblyHeightPanelTests {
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

        @MainActor func legHeight() throws -> Double {
            try #require(try item(leg).shape.parameterValue(for: .height))
        }
    }

    /// A 70 cm leg under a 4 cm top, held, with a shelf whose underside is at `ceiling`.
    private func heldTable(unit: DesignInputUnit = .centimeters, ceiling: Float? = nil) async throws -> Room {
        let harness = DesignPanelHarness(unit: unit, locale: posix)
        let leg = try harness.place(try box(0.05, 0.05, 0.7), at: [0, 0, -1])
        let top = try harness.place(try box(1.2, 0.6, 0.04), at: [0, 0.7, -1])
        if let ceiling { try harness.place(try box(0.3, 0.3, 0.02), at: [0.5, ceiling, -1]) }
        harness.coordinator.handleDesignSceneHold(hitItemID: top.id)
        await harness.settle()
        return Room(harness: harness, leg: leg, top: top)
    }

    private func type(_ text: String, into harness: DesignPanelHarness) async {
        harness.state.beginEditing(.height)
        for end in text.indices {
            harness.state.activeDraft[.height] = String(text[...end])
            await harness.settle()
        }
    }

    // MARK: - Controls

    @Test(arguments: DesignInputUnit.allCases)
    func everyControlStopsAtContactInEveryUnit(unit: DesignInputUnit) async throws {
        let stepper = try await heldTable(unit: unit, ceiling: 0.743)
        for _ in 0..<3 {
            stepper.harness.state.activeDraft.step(.height, by: 1, locale: posix)
            await stepper.harness.settle()
        }
        #expect(abs(try stepper.legHeight() - 0.703) <= 0.0005)

        let slider = try await heldTable(unit: unit, ceiling: 0.743)
        slider.harness.state.activeDraft.setValue(unit.value(fromMeters: 1.2), for: .height, locale: posix)
        await slider.harness.settle()
        #expect(abs(try slider.legHeight() - 0.703) <= 0.0005)

        let keypad = try await heldTable(unit: unit, ceiling: 0.743)
        await type(unit.formatForInput(meters: 1.2, locale: posix, maxFractionDigits: unit.inputFractionDigits), into: keypad.harness)
        #expect(abs(try keypad.legHeight() - 0.703) <= 0.0005)
    }

    @Test func aStepMakesTheLegTallerAndLiftsTheTop() async throws {
        let room = try await heldTable()
        #expect(room.harness.state.activeDraft[.height] == "74")
        for _ in 0..<2 {
            room.harness.state.activeDraft.step(.height, by: 1, locale: posix)
            await room.harness.settle()
        }
        #expect(room.harness.state.activeDraft[.height] == "75")
        #expect(abs(try room.legHeight() - 0.71) < 1e-9)
        #expect(try room.item(room.leg).shape.parameterValue(for: .width) == 0.05)
        #expect(try room.item(room.top).shape == room.top.shape)
        #expect(abs(try room.item(room.top).basePosition.y - 0.71) < 1e-6)
        #expect(room.harness.state.sceneStatus.selectedAssembly?.heightMeters == 0.75)
    }

    // MARK: - Taller than any one item can be

    /// Two 6 m columns, one on the other.
    private func heldColumns(unit: DesignInputUnit) async throws -> Room {
        let harness = DesignPanelHarness(unit: unit, locale: posix)
        let lower = try harness.place(try box(0.2, 0.2, 6), at: [0, 0, -1])
        let upper = try harness.place(try box(0.2, 0.2, 6), at: [0, 6, -1])
        harness.coordinator.handleDesignSceneHold(hitItemID: lower.id)
        await harness.settle()
        return Room(harness: harness, leg: lower, top: upper)
    }

    @Test(arguments: DesignInputUnit.allCases)
    func steppingMovesOneNotchBeyondTheItemMaximum(unit: DesignInputUnit) async throws {
        let room = try await heldColumns(unit: unit)
        let notch = unit.meters(from: unit.stepSize)

        room.harness.state.activeDraft.step(.height, by: 1, locale: posix)
        await room.harness.settle()
        let grown = try room.legHeight()
        #expect(grown > 6 && grown < 6.001 + notch)

        room.harness.state.activeDraft.step(.height, by: -1, locale: posix)
        await room.harness.settle()
        let shrunk = try room.legHeight()
        #expect(shrunk < grown && shrunk > grown - notch - 0.001)
    }

    @Test func aHeightBeyondTheItemMaximumCanBeTyped() async throws {
        let room = try await heldColumns(unit: .meters)
        await type("12.5", into: room.harness)
        #expect(abs(try room.legHeight() - 6.5) < 0.001)
    }

    // MARK: - What the panel shows

    @Test func aBlockedStepShowsTheRealHeightEachTimeAndNeverStoresTheRoundedText() async throws {
        let room = try await heldTable(ceiling: 0.7432)
        for _ in 0..<2 {
            room.harness.state.activeDraft.setValue(120, for: .height, locale: posix)
            await room.harness.settle()
            #expect(room.harness.state.activeDraft[.height] == "74.4")
            #expect(!room.harness.state.isEditDimensionsBlocked)
        }
        let exact = try room.legHeight()
        #expect(abs(exact - 0.7032) <= 0.0005 && exact != 0.704)

        // Units, closing the panel and reselecting only show the height; they don't set it.
        room.harness.state.draft.switchUnit(to: .meters, locale: posix)
        await room.harness.settle()
        room.harness.state.setPanelExpanded(false)
        await room.harness.settle()
        room.harness.coordinator.handleDesignSceneHold(hitItemID: room.leg.id)
        await room.harness.settle()
        #expect(try room.legHeight() == exact)
    }

    @Test func typedTextIsLeftAloneUntilTheKeypadCloses() async throws {
        let room = try await heldTable(ceiling: 0.743)
        await type("120", into: room.harness)
        #expect(room.harness.state.isKeypadOpen)
        #expect(room.harness.state.activeDraft[.height] == "120")
        #expect(room.harness.state.isEditDimensionsBlocked)

        room.harness.state.endEditing(locale: posix)
        #expect(room.harness.state.activeDraft[.height] == "74.3")
        #expect(!room.harness.state.isEditDimensionsBlocked)
        await room.harness.settle()
        #expect(abs(try room.legHeight() - 0.703) <= 0.0005)
    }

    @Test func closingTheKeypadOnAnEmptyFieldShowsTheRealHeight() async throws {
        let room = try await heldTable()
        room.harness.state.beginEditing(.height)
        room.harness.state.activeDraft[.height] = ""
        await room.harness.settle()
        room.harness.state.endEditing(locale: posix)
        #expect(room.harness.state.activeDraft[.height] == "74")
        #expect(try room.legHeight() == 0.7)
    }

    /// A height set in the scene, as a pinch will, must not be undone by the panel's old text.
    @Test func aHeightSetInTheSceneReplacesThePanelsText() async throws {
        let room = try await heldTable()
        room.harness.state.activeDraft.step(.height, by: 1, locale: posix)
        await room.harness.settle()

        let design = room.harness.coordinator.designCoordinatorState
        let leg = try room.item(room.leg).with(shape: try box(0.05, 0.05, 0.9))
        let top = try room.item(room.top).with(basePosition: [0, 0.9, -1])
        #expect(design.applyChanges(to: [leg, top]))
        room.harness.coordinator.publishDesignSceneStatus(hasValidSurface: true, isValidPlacement: true)
        await room.harness.settle()
        await room.harness.settle()
        #expect(room.harness.state.activeDraft[.height] == "94")
        #expect(try room.legHeight() == 0.9)

        // The next step starts from there.
        room.harness.state.activeDraft.step(.height, by: -1, locale: posix)
        await room.harness.settle()
        #expect(abs(try room.legHeight() - 0.895) < 1e-6)
    }

    /// As for a single item, a pinch wins over what was being typed.
    @Test func aPinchReplacesTheHeightBeingTyped() async throws {
        let room = try await heldTable()
        await type("80", into: room.harness)

        let design = room.harness.coordinator.designCoordinatorState
        let leg = try room.item(room.leg).with(shape: try box(0.05, 0.05, 0.9))
        let top = try room.item(room.top).with(basePosition: [0, 0.9, -1])
        #expect(design.applyChanges(to: [leg, top]))
        design.sceneResizeSerial += 1
        room.harness.coordinator.publishDesignSceneStatus(hasValidSurface: true, isValidPlacement: true)
        await room.harness.settle()
        #expect(room.harness.state.activeDraft[.height] == "94")
        #expect(!room.harness.state.isEditDimensionsBlocked)
        #expect(try room.legHeight() == 0.9)
    }

    @Test func editingAnAssemblyLeavesTheNextItemsSizeAlone() async throws {
        let room = try await heldTable()
        let newItemDraft = room.harness.state.draft
        await type("90", into: room.harness)
        room.harness.coordinator.handleDesignSceneTap(hitItemID: nil) // closes the keypad
        await room.harness.settle()
        #expect(!room.harness.state.isKeypadOpen)
        room.harness.coordinator.handleDesignSceneTap(hitItemID: nil)
        await room.harness.settle()
        #expect(!room.harness.state.hasSelection)
        #expect(room.harness.state.draft == newItemDraft)
        #expect(room.harness.state.activeDraft == newItemDraft)
    }

    @Test func losingTheAssemblyWhileTypingClosesTheKeypad() async throws {
        let room = try await heldTable()
        room.harness.state.beginEditing(.height)
        room.harness.coordinator.handleDesignSceneTap(hitItemID: room.leg.id)
        await room.harness.settle()
        #expect(!room.harness.state.isKeypadOpen)
        #expect(room.harness.state.isEditingSelectedItem)
        #expect(room.harness.state.activeDraft[.height] == "70")
    }

    // MARK: - Unavailable

    @Test func heightIsUnavailableWithAReasonWhenABallIsOnTheFloor() async throws {
        let harness = DesignPanelHarness(unit: .centimeters, locale: posix)
        let ball = try harness.place(.sphere(try #require(DesignSphereDimensions(diameterMeters: 0.2))), at: [0, 0, -1])
        let top = try harness.place(try box(0.4, 0.4, 0.02), at: [0, 0.2, -1])
        harness.coordinator.handleDesignSceneHold(hitItemID: top.id)
        await harness.settle()
        #expect(harness.state.assemblyResizeBlock(for: .height) == .cannotStretch(.sphere, .height))

        harness.state.activeDraft.step(.height, by: 1, locale: posix)
        await harness.settle()
        #expect(harness.coordinator.designCoordinatorState.session.items == [ball, top])
        #expect(harness.state.activeDraft[.height] == "22")
        harness.state.beginEditing(.height)
        #expect(!harness.state.isKeypadOpen)
    }

    @Test func aTableCanHaveItsHeightChanged() async throws {
        let room = try await heldTable()
        #expect(room.harness.state.assemblyResizeBlock(for: .height) == nil)
    }

    /// While a copy is previewed there is nothing selected to resize.
    @Test func aCopiedAssemblysSizeIsReadOnly() async throws {
        let room = try await heldTable()
        await type("80", into: room.harness)
        room.harness.state.copySelection()
        await room.harness.settle()
        #expect(room.harness.state.shownAssembly?.heightMeters == 0.8)
        for parameter in [DesignShapeParameterID.width, .depth, .height] {
            #expect(!room.harness.state.canEdit(parameter))
            room.harness.state.beginEditing(parameter)
            #expect(!room.harness.state.isKeypadOpen)
        }
    }

    @Test func aTableStillResizesAfterBeingMoved() async throws {
        let room = try await heldTable()
        let design = room.harness.coordinator.designCoordinatorState
        let body = try #require(design.selectedDragBody())
        #expect(design.applyChanges(to: body.moved(to: body.basePosition + [0.37, 0.21, 0.4], planeNormal: [0, 1, 0]).parts))
        room.harness.coordinator.publishDesignSceneStatus(hasValidSurface: true, isValidPlacement: true)
        await room.harness.settle()
        room.harness.state.activeDraft.step(.height, by: 1, locale: posix)
        await room.harness.settle()
        #expect(abs(try room.legHeight() - 0.705) < 1e-6)
        #expect(abs(try room.item(room.leg).basePosition.y - 0.21) < 1e-6)
        #expect(abs(try room.item(room.top).basePosition.y - 0.915) < 1e-6)
    }

    // MARK: - All or nothing

    @Test func aRequestForAnEarlierSelectionChangesNothing() async throws {
        let room = try await heldTable()
        room.harness.state.activeDraft.step(.height, by: 1, locale: posix)
        // The scene selects one part before the panel's request arrives.
        room.harness.coordinator.handleDesignSceneTap(hitItemID: room.leg.id)
        await room.harness.settle()
        #expect(try room.item(room.leg) == room.leg)
        #expect(try room.item(room.top) == room.top)
    }

    @Test func aChangeIsStoredForEveryPartOrNone() async throws {
        let room = try await heldTable()
        let design = room.harness.coordinator.designCoordinatorState
        design.session.remove(id: room.top.id)
        #expect(!design.applyChanges(to: [room.leg.with(basePosition: [0, 1, 0]), room.top]))
        #expect(design.session.items == [room.leg])
    }
}
