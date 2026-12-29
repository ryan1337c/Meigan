//
//  DesignJoystickTests.swift
//  MeiganTests
//
//  Joystick pushes sent the way SwiftUI sends them, checked on the resulting Design Items, plus
//  when the joystick is shown and that it stays clear of the other controls.
//

import Foundation
import SwiftUI
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignJoystickTests {
    private let up = SIMD3<Float>(0, 1, 0)
    private let identity = DesignOrientation.upright(yaw: 0)

    /// A Design scene with no camera: screen-right is world +X.
    @MainActor
    private final class Scene {
        let coordinator: ARSceneView.Coordinator
        var state: DesignCoordinatorState { coordinator.designCoordinatorState }

        init() {
            coordinator = .forTesting()
            coordinator.appliedMeasurementModeRaw = ARFooterFeature.design.rawValue
            coordinator.setupDesignRotation()
        }

        func place(_ dimensions: DesignDimensions, at base: SIMD3<Float>, orientation: simd_quatf) throws -> UUID {
            let placed = try #require(
                state.session.place(dimensions: dimensions, basePosition: base, yaw: 0, planeNormal: SIMD3(0, 1, 0))
            )
            state.session.update(placed.reoriented(to: orientation, contactY: base.y))
            return placed.id
        }

        func push(_ deflection: SIMD2<Float>?) {
            coordinator.syncDesignInputFromSwiftUI(DesignSceneInput(joystickDeflection: deflection))
        }

        func hold(seconds: Double) {
            for _ in 0..<Int((seconds * 100).rounded()) { state.joystickController?.advance(by: 0.01) }
        }

        func item(_ id: UUID) throws -> DesignItem { try #require(state.session.item(withID: id)) }
    }

    private func degrees(_ item: DesignItem) -> DesignRotationDegrees {
        DesignRotationDegrees(DesignOrientation.euler(of: item.orientation))
    }

    private func tilted(_ pitch: Float) -> simd_quatf {
        DesignOrientation.quaternion(from: DesignEulerAngles(degrees: pitch, 0, 0))
    }

    // MARK: - Rotating the selection

    @Test func diagonalPushRotatesTheSelectedItemAndKeepsItsContactHeight() throws {
        let scene = Scene()
        let id = try scene.place(try dims(0.4, 0.2, 0.6), at: SIMD3(0.3, 0.7, -1), orientation: identity)
        let other = try scene.place(try dims(0.2, 0.2, 0.2), at: SIMD3(3, 0, 0), orientation: identity)
        scene.state.selectionController.select(id)

        scene.push(SIMD2(0.7, 0.7))
        scene.hold(seconds: 0.3)

        let item = try scene.item(id)
        #expect(simd_act(item.orientation, up).z < -0.1)
        #expect(simd_act(item.orientation, SIMD3<Float>(0, 0, 1)).x > 0.1)
        #expect(abs(item.lowestY - 0.7) < 1e-4)
        #expect(simd_distance(item.centerPosition, SIMD3(0.3, item.centerPosition.y, -1)) < 1e-4)
        #expect(try scene.item(other).orientation == identity)
    }

    @Test func nothingRotatesWithoutASelectionOrInsideTheDeadZone() throws {
        let scene = Scene()
        let id = try scene.place(try dims(0.4, 0.2, 0.6), at: .zero, orientation: tilted(16))
        let before = try scene.item(id)

        scene.push(SIMD2(1, 0))
        scene.hold(seconds: 0.2)
        scene.push(nil)
        #expect(try scene.item(id) == before)

        scene.state.selectionController.select(id)
        scene.push(SIMD2(0.05, 0))
        scene.hold(seconds: 0.2)
        scene.push(nil)
        #expect(try scene.item(id) == before) // a touch without a push doesn't even settle
    }

    @Test func selectingAnotherItemEndsThePushUntilTheFingerLifts() throws {
        let scene = Scene()
        let first = try scene.place(try dims(0.2, 0.2, 0.2), at: .zero, orientation: identity)
        let second = try scene.place(try dims(0.2, 0.2, 0.2), at: SIMD3(2, 0, 0), orientation: identity)
        scene.state.selectionController.select(first)
        scene.push(SIMD2(1, 0))
        scene.hold(seconds: 0.1)

        scene.state.rotationController?.cancel()
        scene.state.selectionController.select(second)
        scene.hold(seconds: 0.1)
        #expect(try scene.item(second).orientation == identity)

        scene.push(nil)
        scene.push(SIMD2(1, 0))
        scene.hold(seconds: 0.1)
        #expect(try scene.item(second).orientation != identity)
    }

    // MARK: - Blocked poses

    @Test func blockedPoseShowsThenRevertsToTheLastOneThatFit() throws {
        let scene = Scene()
        // 5 cm apart: turning the cube swings its corner into the neighbour.
        let id = try scene.place(try dims(0.5, 0.5, 0.5), at: .zero, orientation: identity)
        _ = try scene.place(try dims(0.5, 0.5, 0.5), at: SIMD3(0.55, 0, 0), orientation: identity)
        scene.state.selectionController.select(id)

        scene.push(SIMD2(1, 0))
        scene.hold(seconds: 0.3)
        let blockedYaw = degrees(try scene.item(id)).yaw
        #expect(scene.state.rotationController?.isShowingBlocked == true)
        #expect(blockedYaw > 30)

        scene.push(nil)
        let reverted = try scene.item(id)
        let others = scene.state.session.items.filter { $0.id != id }
        #expect(degrees(reverted).yaw > 1 && degrees(reverted).yaw < blockedYaw)
        #expect(DesignCollisionGeometry.evaluateWallsAndPlacedItems(
            volume: DesignPlacementVolume(item: reverted), walls: [], placedItems: others
        ).isValid)
        #expect(scene.state.rotationController?.isShowingBlocked == false)
    }

    // MARK: - Settling

    @Test func tiltSettlesOnReleaseButNotMidPush() throws {
        let scene = Scene()
        let id = try scene.place(try dims(0.2, 0.2, 0.2), at: .zero, orientation: tilted(10))
        scene.state.selectionController.select(id)

        scene.push(SIMD2(0, -1))
        scene.hold(seconds: 0.04) // 3.6 degrees
        #expect(abs(degrees(try scene.item(id)).pitch - 13.6) < 0.2)

        scene.push(nil)
        let settled = try scene.item(id)
        #expect(abs(degrees(settled).pitch - 15) <= 0.1)
        #expect(abs(settled.lowestY) < 1e-4)
    }

    @Test func anExactAngleSurvivesATurnOnlyPush() throws {
        let scene = Scene()
        let id = try scene.place(try dims(0.2, 0.2, 0.2), at: .zero, orientation: tilted(43))
        scene.state.selectionController.select(id)

        scene.push(SIMD2(1, 0))
        scene.hold(seconds: 0.2)
        scene.push(nil)
        #expect(degrees(try scene.item(id)).pitch == 43)
        #expect(degrees(try scene.item(id)).yaw > 20)
    }

    /// A thumb is never quite level: the push drifts a little up or down.
    @Test(arguments: [Float(0), 0.025, -0.025, 0.035], [0.1, 0.4, 1])
    func anExactAngleSurvivesASidewaysPush(drift: Float, seconds: Double) throws {
        let scene = Scene()
        let id = try scene.place(try dims(0.2, 0.2, 0.2), at: .zero, orientation: tilted(43))
        scene.state.selectionController.select(id)

        scene.push(SIMD2(1, drift))
        scene.hold(seconds: seconds)
        scene.push(nil)
        let item = try scene.item(id)
        #expect(degrees(item).pitch == 43)
        #expect(degrees(item).roll == 0)
        #expect(abs(degrees(item).yaw - 120 * seconds) < 3)
        #expect(abs(item.lowestY) < 1e-4)
    }

    @Test func anExactAngleSurvivesTurningOneWayAndBack() throws {
        let scene = Scene()
        let id = try scene.place(try dims(0.2, 0.2, 0.2), at: .zero, orientation: tilted(43))
        scene.state.selectionController.select(id)

        scene.push(SIMD2(1, 0.03))
        scene.hold(seconds: 0.3)
        scene.push(SIMD2(-1, 0.03))
        scene.hold(seconds: 0.3)
        scene.push(nil)
        #expect(degrees(try scene.item(id)).pitch == 43)
    }

    @Test func anExactAngleSurvivesASidewaysPushIntoSomething() throws {
        let scene = Scene()
        let id = try scene.place(try dims(0.5, 0.5, 0.5), at: .zero, orientation: tilted(43))
        _ = try scene.place(try dims(0.5, 0.5, 1), at: SIMD3(0.52, 0, 0), orientation: identity)
        scene.state.selectionController.select(id)

        scene.push(SIMD2(1, -0.05))
        scene.hold(seconds: 0.4)
        #expect(scene.state.rotationController?.isShowingBlocked == true)
        scene.push(nil)
        #expect(degrees(try scene.item(id)).pitch == 43)
    }

    @Test(arguments: [Float(0), 0.05])
    func aSmallTiltMadeOnPurposeIsKept(drift: Float) throws {
        let scene = Scene()
        let id = try scene.place(try dims(0.2, 0.2, 0.2), at: .zero, orientation: tilted(10))
        scene.state.selectionController.select(id)

        scene.push(SIMD2(drift, -1))
        scene.hold(seconds: 0.02) // 1.8 degrees, still short of the step at 15
        scene.push(nil)
        #expect(abs(degrees(try scene.item(id)).pitch - 11.8) < 0.15)
    }

    @Test func anAngleStillBeingTypedSurvivesATurnOnlyPush() throws {
        let scene = Scene()
        let id = try scene.place(try dims(0.2, 0.2, 0.2), at: .zero, orientation: identity)
        scene.state.selectionController.select(id)
        var typed = DesignRotationDegrees.upright
        typed.pitch = 43
        scene.state.rotationController?.apply(DesignRotationEdit(itemID: id, degrees: typed, isFinal: false, token: 1))

        scene.push(SIMD2(1, 0))
        scene.hold(seconds: 0.2)
        scene.push(nil)
        #expect(degrees(try scene.item(id)).pitch == 43)
    }

    @Test func tiltStaysPutWhenTheSettledPoseWouldNotFit() throws {
        let scene = Scene()
        let post = try dims(0.2, 0.2, 1.0)
        let id = try scene.place(post, at: .zero, orientation: tilted(10))
        scene.state.selectionController.select(id)

        // A block whose near face the post reaches between 13.6 and 15 degrees of tilt.
        let reach = { (pitch: Float) in
            0.5 * sinf(pitch * .pi / 180) + 0.1 * cosf(pitch * .pi / 180)
        }
        let nearFace = (reach(13.6) + reach(15)) / 2
        _ = try scene.place(try dims(1, 0.2, 2), at: SIMD3(0, 0, nearFace + 0.1), orientation: identity)

        scene.push(SIMD2(0, -1))
        scene.hold(seconds: 0.04)
        #expect(scene.state.rotationController?.isShowingBlocked == false)
        scene.push(nil)
        #expect(abs(degrees(try scene.item(id)).pitch - 13.6) < 0.2)
    }

    // MARK: - Panel state

    @Test func joystickNeedsASelectionAndAClosedKeypad() throws {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        state.joystickDeflection = SIMD2(1, 0)
        #expect(!state.showsJoystick)
        #expect(state.sceneInput().joystickDeflection == nil)

        let shape = DesignShape.box(try dims(0.4, 0.4, 0.4))
        state.syncFromSceneStatus(DesignSceneStatus(selectedItemID: UUID(), selectedItemShape: shape))
        #expect(state.showsJoystick)
        #expect(state.sceneInput().joystickDeflection == SIMD2(1, 0))

        state.beginEditing(.width)
        #expect(!state.showsJoystick)
        state.beginEditing(DesignRotationAxis.yaw)
        #expect(!state.showsJoystick)
        #expect(state.sceneInput().joystickDeflection == nil)
        state.endEditing()
        #expect(state.showsJoystick)
    }

    @Test func rotationTabFollowsTheJoystick() throws {
        let id = UUID()
        let shape = DesignShape.box(try dims(0.4, 0.4, 0.4))
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        for yaw in [0.0, 12.5] {
            state.syncFromSceneStatus(DesignSceneStatus(
                selectedItemID: id,
                selectedItemShape: shape,
                selectedItemRotation: DesignRotationDegrees(pitch: -20, yaw: yaw, roll: 0)
            ))
        }
        #expect(state.rotation.degrees == DesignRotationDegrees(pitch: -20, yaw: 12.5, roll: 0))
    }

    // MARK: - Layout

    @Test func joystickClearsThePanelAndTheActionButtons() {
        let size = DesignJoystickLayout.baseSize

        // iPhone SE landscape, the shortest and narrowest rail layout.
        let railLeft = 667 - ARLandscapeActionRail.reservedWidth
        let panelRight = DesignTopChromeLayout.landscapeEdgePadding + DesignTopChromeLayout.landscapePanelWidth
        #expect(railLeft - size > panelRight)

        // The narrowest iPad window that still uses the side panel.
        let columnLeft = 639 - ARModeActionBarMetrics.regularColumnTrailingPadding
            - ARModeActionBarScale.standard.placeFrame
        let joystickRight = 639 - DesignJoystickLayout.regularTrailingPadding
        #expect(joystickRight < columnLeft)
        #expect(joystickRight - size > 16 + DesignDimensionsPanel.sidebarWidth)
    }
}
