import Foundation
import Testing
import simd
@testable import Meigan

struct DesignRotationTests {
    private func dims(_ w: Double, _ d: Double, _ h: Double) throws -> DesignDimensions {
        try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))
    }

    private func degrees(_ q: simd_quatf) -> DesignRotationDegrees {
        DesignRotationDegrees(DesignOrientation.euler(of: q))
    }

    private let up = SIMD3<Float>(0, 1, 0)

    // MARK: - Orientation math

    @Test func eulerRoundTripsThroughQuaternion() {
        for (p, y, r) in [(0, 0, 0), (20, -35, 10), (-60, 170, -45), (89, 30, 0)] as [(Float, Float, Float)] {
            let q = DesignOrientation.quaternion(from: DesignEulerAngles(degrees: p, y, r))
            let back = degrees(q)
            #expect(abs(back.pitch - Double(p)) < 0.15)
            #expect(abs(back.yaw - Double(y)) < 0.15)
            #expect(abs(back.roll - Double(r)) < 0.15)
        }
        #expect(DesignOrientation.isUpright(DesignOrientation.upright(yaw: 1.2)))
        #expect(!DesignOrientation.isUpright(DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 5, 0, 0))))
    }

    @Test func softSnapCapturesNearFifteenDegreeSteps() {
        #expect(DesignOrientation.softSnapped(degrees: 2.5) == 0)
        #expect(DesignOrientation.softSnapped(degrees: 16.9) == 15)
        #expect(DesignOrientation.softSnapped(degrees: 22) == 22)
        #expect(DesignOrientation.wrappedDegrees(190) == -170)
    }

    // MARK: - Resting and pivot

    @Test func tiltedItemRestsOnItsLowestPointAndPivotsAboutItsCenter() throws {
        let item = DesignItem(dimensions: try dims(1.0, 0.5, 0.2), basePosition: SIMD3<Float>(0.3, 0.1, -0.2), yaw: 0, planeNormal: up)
        let pitched = DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 90, 0, 0))
        let tilted = item.reoriented(to: pitched, contactY: item.lowestY)

        #expect(abs(tilted.lowestY - 0.1) < 1e-4)
        #expect(abs(tilted.centerPosition.y - (0.1 + 0.25)) < 1e-4) // depth now stands vertical
        #expect(abs(tilted.centerPosition.x - 0.3) < 1e-6)
        #expect(abs(tilted.centerPosition.z - -0.2) < 1e-6)
        #expect(simd_distance(tilted.renderOrigin, tilted.centerPosition) - 0.1 < 1e-4)
        #expect(abs(tilted.restingBaseY(onSurfaceY: 0.1) - tilted.basePosition.y) < 1e-5)

        let upright = tilted.reoriented(to: DesignOrientation.upright(yaw: 0), contactY: tilted.lowestY)
        #expect(abs(upright.basePosition.y - 0.1) < 1e-4)
    }

    @Test func tiltedBoxHasHullFootprintAndNoTopSupport() throws {
        let item = DesignItem(dimensions: try dims(0.6, 0.4, 0.4), basePosition: .zero, yaw: 0, planeNormal: up)
        let rolled = item.reoriented(to: DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 0, 0, 30)), contactY: 0)

        #expect(item.shape.supportFaces(at: item.pose).count == 1)
        #expect(rolled.shape.supportFaces(at: rolled.pose).isEmpty)
        #expect(rolled.shape.footprint(at: rolled.pose).area > item.shape.footprint(at: item.pose).area)
        let centroid = rolled.shape.footprint(at: rolled.pose).centroid
        #expect(simd_length(centroid) < 1e-4)
    }

    // MARK: - Collision

    @Test func rollingIntoANeighborCollidesWhileUprightIsClear() throws {
        let cube = try dims(0.5, 0.5, 0.5)
        let item = DesignItem(dimensions: cube, basePosition: .zero, yaw: 0, planeNormal: up)
        let neighbor = DesignItem(dimensions: cube, basePosition: SIMD3<Float>(0.55, 0, 0), yaw: 0, planeNormal: up)
        let rolled = item.reoriented(to: DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 0, 0, 45)), contactY: 0)

        let clear = DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: DesignPlacementVolume(item: item), walls: [], placedItems: [neighbor])
        let hit = DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: DesignPlacementVolume(item: rolled), walls: [], placedItems: [neighbor])
        #expect(clear.isValid)
        #expect(hit == .blockedWhole)
    }

    @Test func pitchingIntoAWallBlocksTheWholeItem() throws {
        let wall = DesignWallPlane(
            center: SIMD3<Float>(0, 1.0, -0.4),
            normal: SIMD3<Float>(0, 0, 1),
            tangentU: SIMD3<Float>(1, 0, 0),
            tangentV: SIMD3<Float>(0, 1, 0),
            halfWidth: 2.0,
            halfHeight: 1.5
        )
        let item = DesignItem(dimensions: try dims(0.4, 0.4, 1.0), basePosition: .zero, yaw: 0, planeNormal: up)
        let pitched = item.reoriented(to: DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 60, 0, 0)), contactY: 0)

        #expect(DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: DesignPlacementVolume(item: item), walls: [wall], placedItems: []).isValid)
        #expect(DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: DesignPlacementVolume(item: pitched), walls: [wall], placedItems: []) == .blockedWhole)
    }

    // MARK: - Gestures

    @Test func arbiterWaitsForDeadZoneThenLocksTheDominantMotion() {
        var twist = DesignRotationGestureArbiter()
        #expect(twist.update(twistRadians: 0.05, slidePoints: SIMD2<Float>(4, 0)) == .undecided)
        #expect(twist.update(twistRadians: 0.2, slidePoints: SIMD2<Float>(6, 0)) == .twist)
        #expect(twist.update(twistRadians: 0.2, slidePoints: SIMD2<Float>(80, 0)) == .twist)

        var tilt = DesignRotationGestureArbiter()
        #expect(tilt.update(twistRadians: 0.03, slidePoints: SIMD2<Float>(3, 20)) == .tilt)
        #expect(tilt.update(twistRadians: 1.0, slidePoints: SIMD2<Float>(3, 20)) == .tilt)
    }

    @Test func tiltSlideMapsVerticalToPitchAndHorizontalToRollWithSoftSnap() {
        let start = DesignOrientation.upright(yaw: 0.5)
        let down = degrees(DesignTiltPolicy.orientation(from: start, slidePoints: SIMD2<Float>(0, 100)))
        #expect(abs(down.pitch - 35) < 0.2)
        #expect(abs(down.roll) < 0.2)
        #expect(abs(down.yaw - Double(0.5 * 180 / Float.pi)) < 0.2)

        let snapped = degrees(DesignTiltPolicy.orientation(from: start, slidePoints: SIMD2<Float>(-44, 0)))
        #expect(abs(snapped.roll - 15) < 0.05)
        #expect(abs(snapped.pitch) < 0.05)
    }

    @Test func twistKeepsTiltAndAppliesGain() {
        let start = DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 20, 10, 0))
        let turned = degrees(DesignTwistPolicy.orientation(from: start, gestureRotation: -0.2))
        #expect(abs(turned.pitch - 20) < 0.2)
        #expect(abs(turned.yaw - (10 + Double(0.2 * 1.5 * 180 / Float.pi))) < 0.2)
    }

    // MARK: - Edit panel state

    @Test func editorSendsTypedSliderAndResetEditsForTheSelectedItem() throws {
        let id = UUID()
        var editor = DesignRotationEditorState()
        editor.sync(itemID: id, degrees: DesignRotationDegrees(pitch: 0, yaw: 40, roll: 0))

        editor.beginTyping(.pitch)
        editor.apply(.delete, decimalSeparator: ".")
        editor.apply(.digit("3"), decimalSeparator: ".")
        editor.apply(.digit("0"), decimalSeparator: ".")
        editor.toggleSign(decimalSeparator: ".")
        #expect(editor.lastEdit?.degrees.pitch == -30)
        #expect(editor.lastEdit?.isFinal == false)

        editor.sync(itemID: id, degrees: .upright) // ignored while typing
        #expect(editor.degrees.pitch == -30)

        editor.endTyping()
        #expect(editor.lastEdit?.isFinal == true)
        #expect(editor.lastEdit?.itemID == id)

        editor.setSliderValue(150, for: .pitch) // clamps to ±90
        #expect(editor.degrees.pitch == 90)

        editor.resetUpright()
        let reset = try #require(editor.lastEdit)
        #expect(reset.isFinal && reset.degrees.pitch == 0 && reset.degrees.roll == 0 && reset.degrees.yaw == 40)
    }
}
