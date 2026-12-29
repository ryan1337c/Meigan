//
//  DesignDragStartTests.swift
//  MeiganTests
//
//  What a one-finger drag ends before it moves the selection. The pan itself needs an AR view with
//  a camera, so the move is made directly.
//

import Foundation
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignDragStartTests {
    private let posix = Locale(identifier: "en_US_POSIX")

    @Test func aMoveMadeWhileAnAngleIsBeingTypedIsKept() async throws {
        let harness = DesignPanelHarness(unit: .centimeters, locale: posix)
        harness.coordinator.setupDesignRotation()
        let design = harness.coordinator.designCoordinatorState
        try harness.placeAndSelect(try DesignAssemblySamples.box(0.4, 0.2, 0.3, at: .zero).shape, at: [0, 0, -1])
        await harness.settle()
        harness.state.rotation.beginTyping(.yaw)
        harness.state.rotation.apply(.digit("3"), decimalSeparator: ".")
        await harness.settle()
        #expect(design.rotationController?.isActive == true)

        design.rotationController?.handOverToDrag()
        let item = try #require(design.selectedDragBody()?.lead)
        let typedYaw = item.yaw
        #expect(typedYaw > 0.01)
        design.applyChanges(to: [item.with(basePosition: [1, 0.5, -2])])
        await harness.settle()

        #expect(harness.state.rotation.activeAxis == nil)
        harness.state.rotation.endTyping() // Done, if the keypad were still open
        await harness.settle()
        #expect(design.rotationController?.isActive == false)
        let moved = try #require(design.selectedDragBody()?.lead)
        #expect(simd_distance(moved.basePosition, [1, 0.5, -2]) < 1e-4)
        #expect(abs(moved.yaw - typedYaw) < 1e-4)
    }
}
