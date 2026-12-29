//
//  DesignDragStartTests.swift
//  MeiganTests
//
//  Setting an angle in the panel just before or during a one-finger drag. The pan itself needs a
//  camera, so the drag is started and the move made directly.
//

import CoreGraphics
import Foundation
import RealityKit
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignDragStartTests {
    private let posix = Locale(identifier: "en_US_POSIX")

    private func selectedItem(_ harness: DesignPanelHarness) throws -> DesignItem {
        try #require(harness.coordinator.designCoordinatorState.selectedBody()?.lead)
    }

    @Test func aRotationSliderMovedDuringADragIsIgnored() async throws {
        let harness = DesignPanelHarness(unit: .centimeters, locale: posix)
        harness.coordinator.setupDesignRotation()
        let design = harness.coordinator.designCoordinatorState
        let handler = DesignManipulationHandler(coordinator: harness.coordinator, arView: ARView(frame: .zero))
        design.manipulationHandler = handler
        try harness.placeAndSelect(try box(0.4, 0.2, 0.3), at: [0, 0, -1])
        await harness.settle()
        harness.state.rotation.setSliderActive(true)
        harness.state.rotation.setSliderValue(30, for: .yaw)
        await harness.settle()

        try #require(handler.startDragging() != nil)
        harness.state.rotation.setSliderValue(50, for: .yaw)
        await harness.settle()
        #expect(design.rotationController?.isActive == false)
        design.applyChanges(to: [try selectedItem(harness).with(basePosition: [1, 0.5, -2])])
        harness.state.rotation.setSliderValue(60, for: .yaw)
        await harness.settle()
        harness.state.rotation.setSliderActive(false)
        await harness.settle()

        let dragged = try selectedItem(harness)
        #expect(simd_distance(dragged.basePosition, [1, 0.5, -2]) < 1e-4)
        #expect(abs(dragged.yaw * 180 / .pi - 30) < 0.01)
        #expect(harness.state.rotation.degrees.yaw == 30)

        handler.stopDragging()
        harness.state.rotation.setSliderActive(true)
        harness.state.rotation.setSliderValue(45, for: .yaw)
        harness.state.rotation.setSliderActive(false)
        await harness.settle()
        let turned = try selectedItem(harness)
        #expect(abs(turned.yaw * 180 / .pi - 45) < 0.01)
        #expect(abs(turned.lowestY - 0.5) < 1e-4)
    }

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
        let item = try #require(design.selectedBody()?.lead)
        let typedYaw = item.yaw
        #expect(typedYaw > 0.01)
        design.applyChanges(to: [item.with(basePosition: [1, 0.5, -2])])
        await harness.settle()

        #expect(harness.state.rotation.activeAxis == nil)
        harness.state.rotation.endTyping() // Done, if the keypad were still open
        await harness.settle()
        #expect(design.rotationController?.isActive == false)
        let moved = try #require(design.selectedBody()?.lead)
        #expect(simd_distance(moved.basePosition, [1, 0.5, -2]) < 1e-4)
        #expect(abs(moved.yaw - typedYaw) < 1e-4)
    }
}
