//
//  DesignAssemblyPinchTests.swift
//  MeiganTests
//
//  Pinching a held Design Assembly through the real coordinator and panel state.
//

import Foundation
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignAssemblyPinchTests {
    private let posix = Locale(identifier: "en_US_POSIX")

    private struct Scene {
        let harness: DesignPanelHarness
        let pinch: DesignPinchController
        let leg: DesignItem
        let top: DesignItem
        /// Not part of the assembly; its underside is 90 cm up.
        let shelf: DesignItem

        @MainActor var items: [DesignItem] { harness.coordinator.designCoordinatorState.session.items }

        @MainActor func item(_ original: DesignItem) throws -> DesignItem {
            try #require(harness.coordinator.designCoordinatorState.session.item(withID: original.id))
        }
    }

    private func box(_ w: Double, _ d: Double, _ h: Double) throws -> DesignShape {
        .box(try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h)))
    }

    /// A held pedestal table, 60 × 40 × 45 cm overall, below a shelf that isn't part of it.
    private func heldTable(unit: DesignInputUnit = .centimeters) async throws -> Scene {
        let harness = DesignPanelHarness(unit: unit, locale: posix)
        harness.coordinator.setupDesignRotation()
        harness.coordinator.setupDesignPinch()
        let leg = try harness.place(try box(0.1, 0.1, 0.4), at: SIMD3(0, 0, -1))
        let top = try harness.place(try box(0.6, 0.4, 0.05), at: SIMD3(0, 0.4, -1))
        let shelf = try harness.place(try box(2, 2, 0.03), at: SIMD3(0, 0.9, -1))
        harness.coordinator.handleDesignSceneHold(hitItemID: top.id)
        await harness.settle()
        #expect(harness.coordinator.designCoordinatorState.selectionController.selectedItemIDs == [leg.id, top.id])
        let pinch = try #require(harness.coordinator.designCoordinatorState.pinchController)
        return Scene(harness: harness, pinch: pinch, leg: leg, top: top, shelf: shelf)
    }

    private func overallSize(_ scene: Scene) -> [String] {
        scene.harness.state.summaryReadouts(locale: posix).map(\.text)
    }

    @Test func everyPartFollowsThePinchAndStopsAtContact() async throws {
        let scene = try await heldTable()
        #expect(scene.pinch.begin())
        scene.pinch.update(scale: 1.5)
        #expect(try scene.item(scene.leg).shape == box(0.1 * 1.5, 0.1 * 1.5, 0.4 * 1.5))
        #expect(try scene.item(scene.top).shape == box(0.6 * 1.5, 0.4 * 1.5, 0.05 * 1.5))
        #expect(abs(try scene.item(scene.top).basePosition.y - 0.6) < 1e-5)

        // The 45 cm table reaches the shelf at 90 cm when it is twice its size.
        scene.pinch.update(scale: 5)
        let height = try #require(try scene.item(scene.leg).shape.parameterValue(for: .height))
        #expect(abs(height - 0.8) < 0.001)
        #expect(abs(try scene.item(scene.top).basePosition.y - Float(height)) < 1e-5)
        #expect(abs(try scene.item(scene.leg).lowestY) < 1e-5)
        #expect(try scene.item(scene.shelf) == scene.shelf)
    }

    @Test func theOverallDimensionsFollowThePinch() async throws {
        let scene = try await heldTable()
        #expect(overallSize(scene) == ["60", "40", "45"])
        scene.pinch.begin()
        scene.pinch.update(scale: 1.2)
        await scene.harness.settle()
        #expect(overallSize(scene) == ["72", "48", "54"])
        scene.pinch.update(scale: 0.5)
        await scene.harness.settle()
        #expect(overallSize(scene) == ["30", "20", "22.5"])
        scene.pinch.end()
        await scene.harness.settle()
        #expect(overallSize(scene) == ["30", "20", "22.5"])
    }

    @Test func returningTheFingersRestoresTheExactStartingParts() async throws {
        let scene = try await heldTable()
        let before = scene.items
        scene.pinch.begin()
        scene.pinch.update(scale: 1.3)
        #expect(scene.items != before)
        for scale in [5, 0.37, 0.0001, 1.7, 1] { scene.pinch.update(scale: scale) }
        scene.pinch.end()
        #expect(scene.items == before)
    }

    @Test(arguments: DesignInputUnit.allCases)
    func roundedPanelTextNeverBecomesASize(unit: DesignInputUnit) async throws {
        let scene = try await heldTable(unit: unit)
        let newItemShape = scene.harness.state.validatedShape(locale: posix)
        scene.pinch.begin()
        for scale in stride(from: 1.0123, through: 1.3, by: 0.0457) {
            scene.pinch.update(scale: scale)
            await scene.harness.settle()
            let expected = try box(0.1 * scale, 0.1 * scale, 0.4 * scale)
            #expect(try scene.item(scene.leg).shape == expected)
        }
        let last = scene.items
        scene.pinch.end()
        await scene.harness.settle()
        #expect(scene.items == last)
        // The size waiting for the next new item isn't touched either.
        #expect(scene.harness.state.validatedShape(locale: posix) == newItemShape)
    }

    @Test func aPartRemovedDuringThePinchLeavesTheOthersUnchanged() async throws {
        let scene = try await heldTable()
        scene.pinch.begin()
        scene.pinch.update(scale: 1.2)
        #expect(try scene.item(scene.top) != scene.top)
        scene.harness.coordinator.designCoordinatorState.session.remove(id: scene.leg.id)
        let remaining = scene.items

        scene.pinch.update(scale: 0.5)
        #expect(scene.items == remaining)
        #expect(!scene.pinch.isPinching)
        #expect(!scene.pinch.canBegin)
    }

    @Test func narrowingToOnePartEndsThePinch() async throws {
        let scene = try await heldTable()
        scene.pinch.begin()
        scene.pinch.update(scale: 1.2)
        #expect(try scene.item(scene.top) != scene.top)
        scene.harness.coordinator.handleDesignSceneTap(hitItemID: scene.top.id)
        let before = scene.items

        scene.pinch.update(scale: 0.5)
        #expect(!scene.pinch.isPinching)
        #expect(scene.items == before)
    }
}
