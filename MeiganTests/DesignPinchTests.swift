//
//  DesignPinchTests.swift
//  MeiganTests
//
//  Pinching the selection through the real coordinator and panel state: what is resized, what the
//  panel shows, and what may run at the same time.
//

import Foundation
import SwiftUI
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignPinchTests {
    private let posix = Locale(identifier: "en_US_POSIX")

    /// A selected 10 × 10 × 20 cm cuboid on the floor, with a slab whose underside is at 30 cm.
    private func cuboidUnderSlab(unit: DesignInputUnit = .centimeters) async throws -> DesignPanelHarness {
        let harness = DesignPanelHarness(unit: unit, locale: posix)
        harness.coordinator.setupDesignRotation()
        harness.coordinator.setupDesignPinch()
        try harness.place(try box(1, 1, 0.03), at: SIMD3<Float>(0, 0.3, -1))
        try harness.placeAndSelect(try box(0.1, 0.1, 0.2), at: SIMD3<Float>(0, 0, -1))
        await harness.settle()
        return harness
    }

    private func box(_ w: Double, _ d: Double, _ h: Double) throws -> DesignShape {
        .box(try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h)))
    }

    private func pinch(_ harness: DesignPanelHarness) throws -> DesignPinchController {
        try #require(harness.coordinator.designCoordinatorState.pinchController)
    }

    private func height(_ harness: DesignPanelHarness) throws -> Double {
        try #require(harness.selectedShape?.parameterValue(for: .height))
    }

    // MARK: - What the panel shows

    @Test func thePanelFollowsThePinchAndStopsAtContact() async throws {
        let harness = try await cuboidUnderSlab()
        let pinch = try pinch(harness)
        #expect(pinch.begin())

        pinch.update(scale: 1.2345)
        await harness.settle()
        #expect(abs(try height(harness) - 0.2469) < 1e-9)
        #expect(harness.state.draft.heightText == "24.7")
        #expect(harness.state.draft.widthText == "12.3")

        pinch.update(scale: 5)
        await harness.settle()
        #expect(abs(try height(harness) - 0.3) <= 0.0005)
        #expect(harness.state.draft.heightText == "30")
        #expect(harness.state.draft.widthText == "15")

        pinch.end()
        await harness.settle()
        #expect(harness.state.validatedShape(locale: posix) == harness.selectedShape)
        #expect(!harness.state.isEditDimensionsBlocked)
    }

    @Test(arguments: DesignInputUnit.allCases)
    func roundedPanelTextIsNeverSentBackAsAResize(unit: DesignInputUnit) async throws {
        let harness = try await cuboidUnderSlab(unit: unit)
        let pinch = try pinch(harness)
        pinch.begin()
        for scale in stride(from: 1.0123, through: 1.3, by: 0.0457) {
            pinch.update(scale: scale)
            // SwiftUI may send the panel's previous size before it has seen the new one.
            harness.coordinator.syncDesignInputFromSwiftUI(harness.state.sceneInput(locale: posix))
            #expect(abs(try height(harness) - 0.2 * scale) < 1e-9)
            await harness.settle()
            #expect(abs(try height(harness) - 0.2 * scale) < 1e-9)
        }
        let last = harness.selectedShape
        pinch.end()
        harness.coordinator.syncDesignInputFromSwiftUI(harness.state.sceneInput(locale: posix))
        #expect(harness.selectedShape == last)
        await harness.settle()
        #expect(harness.selectedShape == last)
    }

    @Test func thePanelResizesNormallyAfterAPinch() async throws {
        let harness = try await cuboidUnderSlab()
        let pinch = try pinch(harness)
        pinch.begin()
        pinch.update(scale: 1.2345)
        pinch.end()
        await harness.settle()

        harness.state.draft.step(.height, by: 1, locale: posix) // 24.69 → 25 cm
        await harness.settle()
        #expect(abs(try height(harness) - 0.25) < 1e-9)
        #expect(try #require(harness.selectedShape?.parameterValue(for: .width)) == 0.1 * 1.2345)
    }

    @Test func pinchingClosesTheKeypadAndReplacesWhatWasTyped() async throws {
        let harness = try await cuboidUnderSlab()
        harness.state.beginEditing(.height)
        harness.state.draft.heightText = "120"
        await harness.settle()
        #expect(harness.state.isEditDimensionsBlocked)

        let pinch = try pinch(harness)
        pinch.begin()
        pinch.update(scale: 0.5) // from the 30 cm it stopped at
        await harness.settle()
        #expect(!harness.state.isKeypadOpen)
        #expect(!harness.state.isEditDimensionsBlocked)
        #expect(harness.state.draft.heightText == "15")
        #expect(abs(try height(harness) - 0.15) <= 0.0005)
    }

    @Test func aPanelEditDuringAPinchIsDropped() async throws {
        let harness = try await cuboidUnderSlab()
        let pinch = try pinch(harness)
        pinch.begin()
        pinch.update(scale: 1.2)
        await harness.settle()
        harness.state.draft.setValue(5, for: .height, locale: posix)
        await harness.settle()
        #expect(abs(try height(harness) - 0.24) < 1e-9)

        pinch.end()
        await harness.settle()
        #expect(abs(try height(harness) - 0.24) < 1e-9)
        #expect(harness.state.draft.heightText == "24")
    }

    // MARK: - Measured from the start

    @Test func returningTheFingersRestoresTheExactStartingItem() async throws {
        let harness = try await cuboidUnderSlab()
        let design = harness.coordinator.designCoordinatorState
        let before = design.session.items
        let pinch = try pinch(harness)
        pinch.begin()
        for scale in [1.1, 5, 0.37, 0.0001, 2, 1] { pinch.update(scale: scale) }
        pinch.end()
        #expect(design.session.items == before)
    }

    // MARK: - When a pinch may run

    @Test func nothingHappensWithoutASelection() async throws {
        let harness = try await cuboidUnderSlab()
        let design = harness.coordinator.designCoordinatorState
        design.selectionController.clearSelection()
        let before = design.session.items
        let pinch = try pinch(harness)
        #expect(!pinch.begin())
        pinch.update(scale: 0.5)
        #expect(design.session.items == before)
    }

    @Test func anAssemblyIsLeftAlone() async throws {
        let harness = try await cuboidUnderSlab()
        try harness.place(try box(0.1, 0.1, 0.1), at: SIMD3<Float>(0.1, 0, -1))
        let design = harness.coordinator.designCoordinatorState
        let touched = try #require(design.selectionController.selectedItemID)
        design.selectionController.selectAssembly(touching: touched, in: design.session.items)
        #expect(design.selectionController.selectedItemIDs.count == 2)

        let before = design.session.items
        let pinch = try pinch(harness)
        #expect(!pinch.begin())
        pinch.update(scale: 0.5)
        #expect(design.session.items == before)
    }

    @Test func aPinchCannotStartWhileTheJoystickIsTouched() async throws {
        let harness = try await cuboidUnderSlab()
        let pinch = try pinch(harness)
        // Inside the dead zone, so nothing rotates yet.
        for deflection in [SIMD2<Float>(0.05, 0), SIMD2<Float>(1, 0)] {
            harness.state.joystickDeflection = deflection
            await harness.settle()
            harness.coordinator.designCoordinatorState.joystickController?.advance(by: 0.01)
            #expect(!pinch.begin())
        }
        harness.state.joystickDeflection = nil
        await harness.settle()
        #expect(pinch.begin())
    }

    @Test func theJoystickAndRotationPanelWaitForThePinch() async throws {
        let harness = try await cuboidUnderSlab()
        let design = harness.coordinator.designCoordinatorState
        let id = try #require(design.selectionController.selectedItemID)
        let before = try #require(design.session.item(withID: id)).orientation
        let pinch = try pinch(harness)
        pinch.begin()
        pinch.update(scale: 1.1)

        harness.state.joystickDeflection = SIMD2(1, 0)
        harness.state.rotation.setSliderValue(30, for: .yaw)
        await harness.settle()
        design.joystickController?.advance(by: 0.05)
        #expect(design.session.item(withID: id)?.orientation == before)
        #expect(design.rotationController?.isActive == false)
        #expect(abs(try height(harness) - 0.22) < 1e-9)
    }

    @Test func aBlockedTypedRotationRevertsBeforeThePinchStarts() async throws {
        let harness = try await cuboidUnderSlab()
        let design = harness.coordinator.designCoordinatorState
        let id = try #require(design.selectionController.selectedItemID)
        // A neighbour 1 cm away that the cuboid swings into when turned by 45°.
        try harness.place(try box(0.1, 0.1, 0.2), at: SIMD3<Float>(0.11, 0, -1))
        let before = try #require(design.session.item(withID: id)).orientation
        harness.state.beginEditing(DesignRotationAxis.yaw)
        for digit in "45" { harness.state.rotation.apply(.digit(digit), decimalSeparator: ".") }
        await harness.settle()
        #expect(design.rotationController?.isShowingBlocked == true)

        let pinch = try pinch(harness)
        #expect(pinch.begin())
        pinch.update(scale: 0.5)
        await harness.settle()
        pinch.end()
        await harness.settle()
        #expect(design.session.item(withID: id)?.orientation == before)
        #expect(abs(try height(harness) - 0.1) < 1e-9)
        #expect(!harness.state.isKeypadOpen)
    }

    @Test func selectingAnotherItemEndsThePinch() async throws {
        let harness = try await cuboidUnderSlab()
        let design = harness.coordinator.designCoordinatorState
        let other = try harness.place(try box(0.1, 0.1, 0.1), at: SIMD3<Float>(3, 0, 0))
        let pinch = try pinch(harness)
        pinch.begin()
        pinch.update(scale: 1.2)
        harness.coordinator.handleDesignSceneTap(hitItemID: other.id)
        let before = design.session.items

        pinch.update(scale: 0.5)
        #expect(!pinch.isPinching)
        #expect(design.session.items == before)
        await harness.settle()
        #expect(harness.state.draft.heightText == "10")
    }

    @Test func movesAfterAFingerLiftsAreIgnored() async throws {
        let harness = try await cuboidUnderSlab()
        let pinch = try pinch(harness)
        pinch.begin()
        pinch.update(scale: 1.2)
        pinch.end()
        pinch.update(scale: 0.5)
        #expect(abs(try height(harness) - 0.24) < 1e-9)
    }

    @Test func holdingAndDraggingWaitForTwoFingersAndForThePinch() async throws {
        let harness = try await cuboidUnderSlab()
        let pinch = try pinch(harness)
        #expect(pinch.allowsOneFingerGestures(fingersDown: 1))
        // Two resting fingers have not begun a pinch yet, but must not count as a hold either.
        #expect(!pinch.allowsOneFingerGestures(fingersDown: 2))

        #expect(pinch.canBegin)
        pinch.begin()
        #expect(!pinch.canBegin)
        #expect(!pinch.allowsOneFingerGestures(fingersDown: 1))
        pinch.end()
        #expect(pinch.allowsOneFingerGestures(fingersDown: 1))
    }
}
