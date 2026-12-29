//
//  DesignAssemblyRotationTests.swift
//  MeiganTests
//
//  Joystick pushes on a held Design Assembly, checked on the resulting Design Items: it turns and
//  tilts as one rigid body, rests on its support, and turns completely or not at all.
//

import Foundation
import SwiftUI
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignAssemblyRotationTests {
    private let up = SIMD3<Float>(0, 1, 0)
    private let front = SIMD3<Float>(0, 0, 1)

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

        func place(
            _ w: Double, _ d: Double, _ h: Double,
            at base: SIMD3<Float>,
            yawDegrees: Float = 0
        ) throws -> UUID {
            let dimensions = try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))
            return try #require(state.session.place(
                dimensions: dimensions, basePosition: base, yaw: yawDegrees * .pi / 180, planeNormal: [0, 1, 0]
            )).id
        }

        func holdAssembly(touching id: UUID, expecting parts: [UUID]) {
            coordinator.handleDesignSceneHold(hitItemID: id)
            #expect(state.selectionController.selectedItemIDs == Set(parts))
        }

        func push(_ deflection: SIMD2<Float>?) {
            coordinator.syncDesignInputFromSwiftUI(DesignSceneInput(joystickDeflection: deflection))
        }

        func hold(seconds: Double) {
            for _ in 0..<Int((seconds * 100).rounded()) { state.joystickController?.advance(by: 0.01) }
        }

        var isShowingBlocked: Bool { state.rotationController?.isShowingBlocked == true }

        func item(_ id: UUID) throws -> DesignItem { try #require(state.session.item(withID: id)) }
        func items(_ ids: [UUID]) throws -> [DesignItem] { try ids.map(item) }
    }

    /// Every part's place and angle as seen from the first part must be what it was.
    private func expectSameArrangement(
        _ parts: [DesignItem],
        as original: [DesignItem],
        within tolerance: Float = 1e-4,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        func seenFromFirst(_ items: [DesignItem]) -> [(center: SIMD3<Float>, front: SIMD3<Float>, up: SIMD3<Float>)] {
            let toFirst = items[0].orientation.inverse
            return items.map {
                let relative = toFirst * $0.orientation
                return (
                    simd_act(toFirst, $0.centerPosition - items[0].centerPosition),
                    simd_act(relative, front),
                    simd_act(relative, up)
                )
            }
        }
        for (now, before) in zip(seenFromFirst(parts), seenFromFirst(original)) {
            #expect(simd_distance(now.center, before.center) < tolerance, sourceLocation: sourceLocation)
            #expect(simd_distance(now.front, before.front) < tolerance, sourceLocation: sourceLocation)
            #expect(simd_distance(now.up, before.up) < tolerance, sourceLocation: sourceLocation)
        }
    }

    private func lowestY(_ parts: [DesignItem]) -> Float {
        parts.map(\.lowestY).min() ?? .nan
    }

    private func pitchDegrees(_ item: DesignItem) -> Float {
        DesignOrientation.euler(of: item.orientation).degrees(.pitch)
    }

    // MARK: - One rigid body

    @Test func diagonalPushTurnsAndTiltsEveryPartTogether() throws {
        let scene = Scene()
        // A table facing 35 degrees, with an off-centre lamp facing elsewhere.
        let leg = try scene.place(0.1, 0.1, 0.7, at: [0.3, 0.5, -1], yawDegrees: 35)
        let top = try scene.place(1.2, 0.6, 0.04, at: [0.3, 1.2, -1], yawDegrees: 35)
        let lamp = try scene.place(0.1, 0.1, 0.3, at: [0.6, 1.24, -1.1], yawDegrees: 80)
        let ids = [leg, top, lamp]
        let before = try scene.items(ids)
        scene.holdAssembly(touching: leg, expecting: ids)

        scene.push([0.7, 0.7])
        scene.hold(seconds: 0.3)

        let after = try scene.items(ids)
        #expect(!scene.isShowingBlocked)
        // Tips straight away from the viewer and turns right, whatever way the table faces.
        #expect(simd_act(after[0].orientation, up).z < -0.1)
        let turned = after[0].yaw - before[0].yaw
        #expect(turned > 0.1)
        expectSameArrangement(after, as: before)
        #expect(abs(lowestY(after) - 0.5) < 1e-4)
    }

    @Test func arrangementSurvivesManySmallStepsAndPushes() throws {
        let scene = Scene()
        let leg = try scene.place(0.1, 0.1, 0.7, at: [2, 0, -3], yawDegrees: 35)
        let top = try scene.place(1.2, 0.6, 0.04, at: [2, 0.7, -3], yawDegrees: 35)
        let lamp = try scene.place(0.1, 0.1, 0.3, at: [2.3, 0.74, -3.1], yawDegrees: 80)
        let ids = [leg, top, lamp]
        let before = try scene.items(ids)
        scene.holdAssembly(touching: top, expecting: ids)

        for deflection in [[0.7, 0.4], [-0.3, 0.8], [0.9, -0.3], [-0.5, -0.6], [0.2, 0.9]] as [SIMD2<Float>] {
            scene.push(deflection)
            scene.hold(seconds: 4)
            scene.push(nil)
        }

        let after = try scene.items(ids)
        #expect(after != before)
        expectSameArrangement(after, as: before)
        #expect(abs(lowestY(after)) < 1e-4)
    }

    /// Rounding must not add up over a long push: 20,000 steps end as exact as a few.
    @Test func aVeryLongPushDoesNotPullThePartsApart() throws {
        let scene = Scene()
        let leg = try scene.place(0.1, 0.1, 0.7, at: [2, 0, -3], yawDegrees: 35)
        let top = try scene.place(1.2, 0.6, 0.04, at: [2, 0.7, -3], yawDegrees: 35)
        let lamp = try scene.place(0.1, 0.1, 0.3, at: [2.3, 0.74, -3.1], yawDegrees: 80)
        let ids = [leg, top, lamp]
        let before = try scene.items(ids)
        scene.holdAssembly(touching: top, expecting: ids)

        scene.push([0.7, 0.4])
        scene.hold(seconds: 200)

        expectSameArrangement(try scene.items(ids), as: before, within: 3e-6)
    }

    // MARK: - Pivot and support

    @Test func turnsAboutTheOverallCentreNotTheTouchedPart() throws {
        let scene = Scene()
        // Together they span x = -0.2 ... 1.0, so the overall centre is x = 0.4.
        let small = try scene.place(0.4, 0.4, 0.4, at: [0, 0, 0])
        let long = try scene.place(0.8, 0.4, 0.4, at: [0.6, 0, 0])
        scene.holdAssembly(touching: small, expecting: [small, long])

        scene.push([1, 0])
        scene.hold(seconds: 0.75) // a quarter turn at 120 degrees per second
        scene.push(nil)

        #expect(simd_distance(try scene.item(small).basePosition, [0.4, 0, 0.4]) < 1e-3)
        #expect(simd_distance(try scene.item(long).basePosition, [0.4, 0, -0.2]) < 1e-3)
    }

    @Test func tippedOverItLiesOnTheSameSupport() throws {
        let scene = Scene()
        // 1.4 m tall on a surface at 0.7 m: the overall centre is 0.7 m above it.
        let base = try scene.place(0.4, 0.4, 0.4, at: [0, 0.7, 0])
        let post = try scene.place(0.2, 0.2, 1, at: [0, 1.1, 0])
        scene.holdAssembly(touching: post, expecting: [base, post])

        scene.push([0, -1])
        scene.hold(seconds: 1) // 90 degrees towards the viewer
        scene.push(nil)

        #expect(simd_distance(try scene.item(base).centerPosition, [0, 0.9, -0.5]) < 1e-3)
        #expect(simd_distance(try scene.item(post).centerPosition, [0, 0.9, 0.2]) < 1e-3)
        #expect(abs(lowestY(try scene.items([base, post])) - 0.7) < 1e-4)
    }

    // MARK: - Blocked poses

    @Test func anyBlockedPartHoldsBackTheWholeAssembly() throws {
        let scene = Scene()
        let small = try scene.place(0.4, 0.4, 0.4, at: [0, 0, 0])
        let long = try scene.place(0.8, 0.4, 0.4, at: [0.6, 0, 0])
        // In the path of the long part's far end only; the touched part never gets near it.
        let obstacle = try scene.place(0.2, 0.2, 0.5, at: [0.9, 0, -0.5])
        let ids = [small, long]
        let before = try scene.items(ids)
        let obstacleBefore = try scene.item(obstacle)
        scene.holdAssembly(touching: small, expecting: ids)

        scene.push([1, 0])
        scene.hold(seconds: 0.3)
        let blocked = try scene.items(ids)
        #expect(scene.isShowingBlocked)
        #expect(scene.state.lastPublishedStatus.rotationBlocked)
        expectSameArrangement(blocked, as: before)

        scene.push(nil)
        let reverted = try scene.items(ids)
        #expect(!scene.isShowingBlocked)
        #expect(!scene.state.lastPublishedStatus.rotationBlocked)
        #expect(reverted[0].yaw > 0.02 && reverted[0].yaw < blocked[0].yaw)
        expectSameArrangement(reverted, as: before)
        for part in reverted {
            #expect(DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                volume: DesignPlacementVolume(item: part), walls: [], placedItems: [obstacleBefore]
            ).isValid)
        }
        #expect(try scene.item(obstacle) == obstacleBefore)
    }

    @Test func endingAPushElsewhereRevertsEveryPart() throws {
        let scene = Scene()
        let small = try scene.place(0.4, 0.4, 0.4, at: [0, 0, 0])
        let long = try scene.place(0.8, 0.4, 0.4, at: [0.6, 0, 0])
        _ = try scene.place(0.2, 0.2, 0.5, at: [0.9, 0, -0.5])
        let ids = [small, long]
        let before = try scene.items(ids)
        scene.holdAssembly(touching: small, expecting: ids)

        scene.push([1, 0])
        scene.hold(seconds: 0.3)
        let blocked = try scene.items(ids)
        #expect(scene.isShowingBlocked)
        scene.state.rotationController?.cancel()

        let reverted = try scene.items(ids)
        #expect(reverted[0].yaw < blocked[0].yaw)
        #expect(reverted[1].yaw < blocked[1].yaw)
        expectSameArrangement(reverted, as: before)
    }

    // MARK: - Settling

    @Test func tiltSettlesForTheWholeAssembly() throws {
        let scene = Scene()
        let base = try scene.place(0.2, 0.2, 0.2, at: [0, 0, 0])
        let post = try scene.place(0.2, 0.2, 0.8, at: [0, 0.2, 0], yawDegrees: 20)
        let before = try scene.items([base, post])
        scene.holdAssembly(touching: base, expecting: [base, post])

        scene.push([0, -1])
        scene.hold(seconds: 0.15) // 13.5 degrees
        #expect(abs(pitchDegrees(try scene.item(base)) - 13.5) < 0.2)
        scene.push(nil)

        let settled = try scene.items([base, post])
        #expect(abs(pitchDegrees(settled[0]) - 15) < 0.1)
        expectSameArrangement(settled, as: before)
        #expect(abs(lowestY(settled)) < 1e-4)
    }

    @Test func tiltStaysPutWhenAnotherPartWouldNotFitSettled() throws {
        let scene = Scene()
        let base = try scene.place(0.2, 0.2, 0.2, at: [0, 0, 0])
        let post = try scene.place(0.2, 0.2, 0.8, at: [0, 0.2, 0])
        scene.holdAssembly(touching: base, expecting: [base, post])

        // A block whose near face the top of the post reaches between 13.5 and 15 degrees.
        let reach = { (pitch: Float) in 0.5 * sinf(pitch * .pi / 180) + 0.1 * cosf(pitch * .pi / 180) }
        let nearFace = (reach(13.5) + reach(15)) / 2
        _ = try scene.place(1, 0.2, 2, at: [0, 0, nearFace + 0.1])

        scene.push([0, -1])
        scene.hold(seconds: 0.15)
        #expect(!scene.isShowingBlocked)
        scene.push(nil)
        #expect(abs(pitchDegrees(try scene.item(base)) - 13.5) < 0.2)
        #expect(abs(pitchDegrees(try scene.item(post)) - 13.5) < 0.2)
    }

    /// A board leaning at `pitch` on an upright slab.
    private func leaningBoardOnSlab(_ pitch: Float, in scene: Scene) throws -> (slab: UUID, board: UUID) {
        let slab = try scene.place(0.6, 0.6, 0.1, at: [0, 0, 0])
        let board = try scene.place(0.3, 0.05, 0.5, at: [0, 0.1, 0])
        let lean = DesignOrientation.quaternion(from: DesignEulerAngles(degrees: pitch, 0, 0))
        scene.state.session.update(try scene.item(board).reoriented(to: lean, contactY: 0.1))
        return (slab, board)
    }

    @Test func turningByALeaningPartLeavesTheAssemblyLevel() throws {
        let scene = Scene()
        let (slab, board) = try leaningBoardOnSlab(43, in: scene)
        scene.holdAssembly(touching: board, expecting: [slab, board])

        scene.push([1, 0])
        scene.hold(seconds: 0.2)
        scene.push(nil)

        #expect(try scene.item(slab).yaw > 0.1)
        #expect(simd_act(try scene.item(slab).orientation, up).y > 1 - 1e-6)
        #expect(abs(pitchDegrees(try scene.item(board)) - 43) < 0.05)
    }

    @Test func tiltingByALeaningPartSettlesTheAssemblyAndNotThePart() throws {
        let scene = Scene()
        let (slab, board) = try leaningBoardOnSlab(35, in: scene)
        let before = try scene.items([slab, board])
        scene.holdAssembly(touching: board, expecting: [slab, board])

        scene.push([0, -1])
        scene.hold(seconds: 0.15) // 13.5 degrees: the board is at 48.5, not near a step
        scene.push(nil)

        let settled = try scene.items([slab, board])
        #expect(abs(pitchDegrees(settled[0]) - 15) < 0.1)
        #expect(abs(pitchDegrees(settled[1]) - 50) < 0.1)
        expectSameArrangement(settled, as: before)
    }

    @Test func anAssemblyHeldWhileTiltedStillFindsUpright() throws {
        let scene = Scene()
        let base = try scene.place(0.2, 0.2, 0.2, at: [0, 0, 0])
        let post = try scene.place(0.2, 0.2, 0.8, at: [0, 0.2, 0])
        scene.holdAssembly(touching: base, expecting: [base, post])
        scene.push([0, -1])
        scene.hold(seconds: 0.1) // 9 degrees, which doesn't settle
        scene.push(nil)
        #expect(abs(pitchDegrees(try scene.item(base)) - 9) < 0.1)

        scene.holdAssembly(touching: base, expecting: [base, post])
        scene.push([0, 1])
        scene.hold(seconds: 0.08) // back to 1.8 degrees
        scene.push(nil)
        #expect(abs(pitchDegrees(try scene.item(base))) < 0.05)
    }

    @Test(arguments: [Float(0), 0.025, -0.05])
    func aSidewaysPushKeepsATiltedAssemblysAngle(drift: Float) throws {
        let scene = Scene()
        let base = try scene.place(0.2, 0.2, 0.2, at: [0, 0, 0])
        let post = try scene.place(0.2, 0.2, 0.8, at: [0, 0.2, 0])
        scene.holdAssembly(touching: post, expecting: [base, post])
        scene.push([0, -1])
        scene.hold(seconds: 0.1) // 9 degrees, which doesn't settle
        scene.push(nil)
        let before = try scene.items([base, post])

        scene.push([1, drift])
        scene.hold(seconds: 0.5)
        scene.push(nil)
        let after = try scene.items([base, post])
        #expect(abs(pitchDegrees(after[0]) - pitchDegrees(before[0])) < 0.02)
        #expect(after[0].yaw > 0.9)
        expectSameArrangement(after, as: before)
    }

    /// Slabs with the same shape in the room, whichever way their own axes point.
    @Test(arguments: [
        (size: SIMD3<Double>(0.6, 0.6, 0.1), pitch: Float(0), roll: Float(180)),
        (size: SIMD3<Double>(0.1, 0.6, 0.6), pitch: Float(0), roll: Float(90)),
        (size: SIMD3<Double>(0.1, 0.6, 0.6), pitch: Float(0), roll: Float(-90)),
        (size: SIMD3<Double>(0.6, 0.1, 0.6), pitch: Float(90), roll: Float(0)),
        (size: SIMD3<Double>(0.6, 0.1, 0.6), pitch: Float(-90), roll: Float(0))
    ])
    func aSlabOnItsSideOrUpsideDownKeepsTheAssemblyLevel(slab pose: (size: SIMD3<Double>, pitch: Float, roll: Float)) throws {
        let scene = Scene()
        let slab = try scene.place(pose.size.x, pose.size.y, pose.size.z, at: .zero)
        let board = try scene.place(0.3, 0.05, 0.5, at: [0, 0.1, 0])
        // Off the 15 degree steps, so a heading pulled onto one would show.
        let lying = DesignOrientation.quaternion(from: DesignEulerAngles(degrees: pose.pitch, 28, pose.roll))
        let lean = DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 43, 0, 0))
        scene.state.session.update(try scene.item(slab).reoriented(to: lying, contactY: 0))
        scene.state.session.update(try scene.item(board).reoriented(to: lean, contactY: 0.1))
        let before = try scene.items([slab, board])
        scene.holdAssembly(touching: board, expecting: [slab, board])

        scene.push([0, -1])
        scene.hold(seconds: 0.02) // 1.8 degrees, so level is the nearest step
        scene.push(nil)

        let after = try scene.items([slab, board])
        for (now, was) in zip(after, before) {
            #expect(abs(simd_dot(now.orientation.vector, was.orientation.vector)) > 1 - 1e-6)
        }
        expectSameArrangement(after, as: before)
    }

    // MARK: - Other changes during a push

    @Test func aSizeChangedDuringAPushIsKept() throws {
        let scene = Scene()
        let base = try scene.place(0.4, 0.4, 0.4, at: [0, 0, 0])
        let post = try scene.place(0.2, 0.2, 0.5, at: [0, 0.4, 0])
        scene.holdAssembly(touching: base, expecting: [base, post])
        scene.push([1, 0])
        scene.hold(seconds: 0.1)

        let taller = DesignShape.box(try #require(
            DesignDimensions(widthMeters: 0.2, depthMeters: 0.2, heightMeters: 0.8)
        ))
        #expect(scene.state.applyChanges(to: [try scene.item(post).with(shape: taller)]))
        scene.hold(seconds: 0.1)
        scene.push(nil)

        #expect(try scene.item(post).shape == taller)
        #expect(abs(try scene.item(post).lowestY - 0.4) < 1e-4)
        #expect(abs(try scene.item(base).yaw - 24 * .pi / 180) < 0.01)
    }

    @Test(arguments: [true, false])
    func aSizeChangedWhileBlockedIsKeptWhenThePoseReverts(isReleased: Bool) throws {
        let scene = Scene()
        let small = try scene.place(0.4, 0.4, 0.4, at: [0, 0, 0])
        let long = try scene.place(0.8, 0.4, 0.4, at: [0.6, 0, 0])
        _ = try scene.place(0.2, 0.2, 0.5, at: [0.9, 0, -0.5])
        scene.holdAssembly(touching: small, expecting: [small, long])
        scene.push([1, 0])
        scene.hold(seconds: 0.3)
        #expect(scene.isShowingBlocked)
        let blockedYaw = try scene.item(small).yaw

        let lower = DesignShape.box(try #require(
            DesignDimensions(widthMeters: 0.8, depthMeters: 0.4, heightMeters: 0.3)
        ))
        #expect(scene.state.applyChanges(to: [try scene.item(long).with(shape: lower)]))
        if isReleased { scene.push(nil) } else { scene.state.rotationController?.cancel() }

        #expect(try scene.item(long).shape == lower)
        #expect(try scene.item(small).yaw > 0.02 && scene.item(small).yaw < blockedYaw)
        #expect(abs(try scene.item(long).lowestY) < 1e-4)
    }

    /// Which part holds up which depends on the way up, so it can't stay as it was at the hold.
    @Test func heightWorksAfterStandingUpAnAssemblyThatWasHeldLyingDown() throws {
        let scene = Scene()
        let base = try scene.place(0.4, 0.4, 0.4, at: [0, 0, 0])
        let post = try scene.place(0.2, 0.2, 1, at: [0, 0.4, 0])
        scene.holdAssembly(touching: base, expecting: [base, post])
        scene.push([0, -1])
        scene.hold(seconds: 1) // 90 degrees: lying down
        scene.push(nil)

        scene.holdAssembly(touching: base, expecting: [base, post])
        #expect(scene.state.lastPublishedStatus.selectedAssembly?.resizeBlocks[.height] == .tiltedPart)
        scene.push([0, 1])
        scene.hold(seconds: 1)
        scene.push(nil)

        let assembly = try #require(scene.state.lastPublishedStatus.selectedAssembly)
        #expect(abs(assembly.heightMeters - 1.4) < 1e-4)
        #expect(assembly.resizeBlocks[.height] == nil)
    }

    // MARK: - Panel state

    private let table = DesignAssemblySummary(
        partCount: 5, widthMeters: 1.2, depthMeters: 0.6, heightMeters: 0.74
    )

    private func publish(_ status: DesignSceneStatus, to state: inout DesignModeState) {
        state.sceneStatus = status
        state.syncFromSceneStatus(status)
    }

    @Test func joystickShowsForASelectedAssembly() {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        state.joystickDeflection = [1, 0]
        publish(DesignSceneStatus(placedItemCount: 5, selectedAssembly: table), to: &state)
        #expect(state.showsJoystick)
        #expect(state.sceneInput().joystickDeflection == [1, 0])
        // Exact angles stay with single items.
        state.selectInspectorTab(.rotation)
        #expect(state.inspectorTab == .dimensions)
    }

    @Test func joystickStaysHiddenForACopiedAssembly() throws {
        let scene = Scene()
        let base = try scene.place(0.4, 0.4, 0.4, at: [0, 0, 0])
        let post = try scene.place(0.2, 0.2, 0.5, at: [0, 0.4, 0])
        scene.holdAssembly(touching: base, expecting: [base, post])
        scene.coordinator.copyDesignSelection()

        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        publish(scene.state.lastPublishedStatus, to: &state)
        #expect(state.shownAssembly != nil)
        #expect(state.selectedAssembly == nil)
        #expect(!state.showsJoystick)
    }

    @Test func aBlockedAssemblyRotationSaysItDoesNotFit() {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        publish(DesignSceneStatus(selectedAssembly: table, rotationBlocked: true), to: &state)
        #expect(state.showsCompactFitWarning)
        publish(DesignSceneStatus(selectedAssembly: table), to: &state)
        #expect(!state.showsCompactFitWarning)
    }
}
