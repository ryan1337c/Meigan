//
//  DesignAssemblyWidthDepthTests.swift
//  MeiganTests
//
//  Changing the overall width or depth of a Design Assembly: wide parts stretch, the others keep
//  their size and follow the edges, and nothing comes apart. Uses real collision geometry.
//

import Foundation
import Testing
import simd
@testable import Meigan

struct DesignAssemblyWidthDepthTests {
    /// Existing placed-item overlap tolerance.
    private let tolerance = 0.0005

    private func box(_ w: Double, _ d: Double, _ h: Double, at base: SIMD3<Float>, yaw: Float = 0) throws -> DesignItem {
        item(.box(try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))), at: base, yaw: yaw)
    }

    private func item(_ shape: DesignShape, at base: SIMD3<Float>, yaw: Float = 0) -> DesignItem {
        DesignItem(shape: shape, basePosition: base, yaw: yaw, planeNormal: [0, 1, 0])
    }

    private func fit(items: [DesignItem] = []) -> DesignAssemblyFit {
        DesignAssemblyFit(
            isClear: {
                DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                    volume: DesignPlacementVolume(item: $0), walls: [], placedItems: items
                ).isValid
            },
            overlapDepths: {
                DesignWallCollision.overlapDepths(volume: DesignPlacementVolume(item: $0), walls: [], placedItems: items)
            }
        )
    }

    /// An assembly as it was held. The last part is the one touched, unless given.
    private struct Held {
        let contacts: DesignAssemblyContacts
        let layout: DesignAssemblyLayout

        init(_ parts: [DesignItem], touching index: Int? = nil) {
            contacts = DesignAssemblyContacts(parts: parts)
            layout = DesignAssemblyLayout(parts: parts, touchedItemID: parts[index ?? parts.count - 1].id)
        }

        func resize(
            _ dimension: DesignAssemblyDimension, of parts: [DesignItem], to meters: Double, fit: DesignAssemblyFit
        ) -> [DesignItem] {
            DesignAssemblyGeometry.resize(dimension, of: parts, contacts: contacts, layout: layout, to: meters, fit: fit)
        }
    }

    private func resized(
        _ dimension: DesignAssemblyDimension, _ parts: [DesignItem], to meters: Double,
        touching index: Int? = nil, around obstacles: [DesignItem] = []
    ) -> [DesignItem] {
        Held(parts, touching: index).resize(dimension, of: parts, to: meters, fit: fit(items: obstacles))
    }

    private func blocks(
        _ parts: [DesignItem], touching index: Int? = nil
    ) -> [DesignAssemblyDimension: DesignAssemblyResizeBlock] {
        let held = Held(parts, touching: index)
        return DesignAssemblyGeometry.resizeBlocks(of: parts, contacts: held.contacts, layout: held.layout)
    }

    private func overall(_ dimension: DesignAssemblyDimension, _ parts: [DesignItem]) throws -> Double {
        try #require(DesignAssemblyBounds(items: parts, touchedItemID: parts[parts.count - 1].id)).meters(dimension)
    }

    private func value(_ item: DesignItem, _ parameter: DesignShapeParameterID) throws -> Double {
        try #require(item.shape.parameterValue(for: parameter))
    }

    private func isClose(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool { simd_distance(a, b) < 2e-6 }

    /// Four 5 cm legs inset by 7.5 cm, then a 120 × 60 × 4 cm top, turned as one about the origin.
    private func table(yaw: Float = 0, legYaw: Float = 0) throws -> [DesignItem] {
        let turn = DesignOrientation.upright(yaw: yaw)
        let legs = try [SIMD3<Float>(-0.5, 0, -0.2), [0.5, 0, -0.2], [-0.5, 0, 0.2], [0.5, 0, 0.2]].map {
            try box(0.05, 0.05, 0.7, at: simd_act(turn, $0), yaw: yaw + legYaw)
        }
        return try legs + [box(1.2, 0.6, 0.04, at: [0, 0.7, 0], yaw: yaw)]
    }

    // MARK: - Stretching and following

    @Test(arguments: [1.6, 0.9])
    func aTableChangesWidthThroughItsTopAndTheLegsFollow(target: Double) throws {
        let start = try table()
        let result = resized(.width, start, to: target)
        #expect(result.map(\.id) == start.map(\.id))
        #expect(try value(result[4], .width) == target)
        #expect(try value(result[4], .depth) == 0.6)
        #expect(result[4].basePosition == start[4].basePosition)
        let legX = Float(target / 2 - 0.1)
        for (leg, x) in zip(result, [-legX, legX, -legX, legX]) {
            #expect(leg.shape == start[0].shape)
            #expect(abs(leg.basePosition.x - x) < 1e-6)
            #expect(leg.basePosition.y == 0 && abs(leg.basePosition.z) == 0.2)
        }
        #expect(try overall(.width, result) == target)
        #expect(try overall(.depth, result) == 0.6)
    }

    @Test func aTableChangesDepthThroughItsTopAndTheLegsFollow() throws {
        let start = try table()
        let result = resized(.depth, start, to: 0.8)
        #expect(try value(result[4], .depth) == 0.8)
        #expect(try value(result[4], .width) == 1.2)
        for (before, after) in zip(start, result).prefix(4) {
            #expect(after.shape == before.shape)
            #expect(after.basePosition.x == before.basePosition.x)
            #expect(abs(abs(after.basePosition.z) - 0.3) < 1e-6)
        }
    }

    @Test func theAxesTurnWithTheHeldPart() throws {
        let yaw: Float = 0.6
        let start = try table(yaw: yaw)
        let result = resized(.width, start, to: 1.4)
        let along = simd_act(DesignOrientation.upright(yaw: yaw), SIMD3<Float>(1, 0, 0))
        #expect(abs(try value(result[4], .width) - 1.4) < 1e-6)
        #expect(isClose(result[0].basePosition, start[0].basePosition - along * 0.1))
        #expect(isClose(result[1].basePosition, start[1].basePosition + along * 0.1))
    }

    /// Held by a leg that was turned a quarter, the table's long side is its depth.
    @Test func aPartTurnedAQuarterStretchesAlongItsOtherSide() throws {
        let start = try table(legYaw: .pi / 2)
        let result = resized(.depth, start, to: 1.4, touching: 0)
        #expect(abs(try value(result[4], .width) - 1.4) < 1e-6)
        #expect(try value(result[4], .depth) == 0.6)
        #expect(abs(abs(result[0].basePosition.x) - 0.6) < 1e-6)
        #expect(result[0].shape == start[0].shape)
    }

    /// A board on its side is as long as its own height.
    @Test func aBoardLyingOnItsSideStretchesAlongItsOwnHeight() throws {
        let lying = try box(0.04, 0.6, 1.2, at: .zero)
            .reoriented(to: DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 0, 0, 90)), contactY: 0.7)
        let start = try Array(table().prefix(4)) + [lying]
        #expect(blocks(start, touching: 0)[.width] == nil)
        let result = resized(.width, start, to: 1.5, touching: 0)
        #expect(abs(try value(result[4], .height) - 1.5) < 1e-6)
        #expect(isClose(result[4].centerPosition, start[4].centerPosition))
        #expect(abs(result[1].basePosition.x - 0.65) < 1e-6)
    }

    @Test func aPrismStretchesAlongItsWidthOrLength() throws {
        let roof = item(.triangularPrism(try #require(
            DesignTriangularPrismDimensions(widthMeters: 0.8, heightMeters: 0.3, lengthMeters: 1)
        )), at: [0, 0.5, 0])
        let start = [try box(0.8, 1, 0.5, at: .zero), roof]
        #expect(abs(try value(resized(.width, start, to: 0.9)[1], .width) - 0.9) < 1e-6)
        #expect(abs(try value(resized(.depth, start, to: 1.2)[1], .depth) - 1.2) < 1e-6)
    }

    // MARK: - Centred parts

    @Test(arguments: [Float(0), 0.012])
    func aPedestalTableKeepsItsLegCentred(offset: Float) throws {
        let start = try [box(0.1, 0.1, 0.7, at: [offset, 0, 0]), box(1.2, 1.2, 0.04, at: [0, 0.7, 0])]
        for dimension in [DesignAssemblyDimension.width, .depth] {
            let result = resized(dimension, start, to: 1.6)
            #expect(result[0] == start[0])
            #expect(try overall(dimension, result) == 1.6)
        }
    }

    @Test func aPartOffToOneSideKeepsItsDistanceFromTheNearestEdge() throws {
        let lamp = try box(0.2, 0.2, 0.3, at: [0.2, 0.74, 0])
        let result = resized(.width, try [lamp] + table(), to: 1.4)
        #expect(result[0].shape == lamp.shape)
        #expect(abs(result[0].basePosition.x - 0.3) < 1e-6)
    }

    // MARK: - Stopping

    @Test func wideningStopsAtTheFirstThingOutsideTheAssembly() throws {
        let post = try box(0.02, 0.02, 2, at: [0.75, 0, 0])
        for target in [1.5, 6.0] {
            let result = resized(.width, try table(), to: target, around: [post])
            #expect(abs(try overall(.width, result) - 1.48) <= 2 * tolerance)
            #expect(result.allSatisfy(fit(items: [post]).isClear))
        }
    }

    /// A thin rod between the legs: a leg moving in must not pass through it.
    @Test func aLegMovingInStopsAtAnObstacleItWouldPassThrough() throws {
        let rod = try box(0.01, 0.01, 0.3, at: [0.3, 0, 0.2])
        let result = resized(.width, try table(), to: 0.5, around: [rod])
        #expect(abs(result[3].basePosition.x - 0.33) <= Float(tolerance) + 0.0001)
        #expect(result.allSatisfy(fit(items: [rod]).isClear))
    }

    @Test func legsStopWhenTheyMeetInTheMiddle() throws {
        let result = resized(.width, try table(), to: 0.1)
        #expect(abs(try overall(.width, result) - 0.25) <= 2 * tolerance)
        #expect(result[0].basePosition.x < result[1].basePosition.x)
    }

    @Test func narrowingStopsBeforeAPartWouldStickOut() throws {
        // Its far side reaches the left edge when the top is 50 cm wide.
        let shelf = try box(0.5, 0.2, 0.1, at: [0.35, 0.6, 0])
        let top = try box(1.2, 0.6, 0.04, at: [0, 0.7, 0])
        let result = resized(.width, [shelf, top], to: 0.2)
        #expect(abs(try overall(.width, result) - 0.5) < 1e-5)
        #expect(abs(try value(result[1], .width) - 0.5) < 1e-5)
    }

    @Test func aPartAlreadyTouchingSomethingCanStillGetNarrower() throws {
        let post = try box(0.02, 0.02, 2, at: [0.61, 0, 0])
        #expect(try overall(.width, resized(.width, table(), to: 1.3, around: [post])) - 1.2 <= 2 * tolerance)
        #expect(try overall(.width, resized(.width, table(), to: 1, around: [post])) == 1)
    }

    // MARK: - Going back and forth

    /// The shelf is wider than half the table only at first, so its part in the change must not flip.
    @Test func narrowingInStepsAndWideningAgainRestoresTheTable() throws {
        let shelf = try box(0.7, 0.3, 0.02, at: [0, 0.68, 0])
        let sideBlock = try box(0.1, 0.1, 0.1, at: [0.2, 0.74, 0])
        let start = [shelf, sideBlock, try box(1.2, 0.6, 0.04, at: [0, 0.7, 0])]
        let held = Held(start)
        var parts = start
        for step in 1...30 { parts = held.resize(.width, of: parts, to: 1.2 - Double(step) * 0.02, fit: fit()) }
        #expect(abs(try value(parts[0], .width) - 0.1) < 1e-5)
        for step in 1...30 { parts = held.resize(.width, of: parts, to: 0.6 + Double(step) * 0.02, fit: fit()) }
        #expect(abs(try value(parts[0], .width) - 0.7) < 1e-5)
        #expect(abs(parts[1].basePosition.x - 0.2) < 1e-5)
        #expect(try overall(.width, parts) == 1.2)
    }

    @Test func manySmallChangesKeepTheTableTogether() throws {
        let start = try table(yaw: 0.6)
        let held = Held(start)
        var parts = start
        for step in 1...200 {
            let target = 1.2 + 0.4 * sin(Double(step) * 0.7)
            parts = held.resize(.width, of: parts, to: target, fit: fit())
            #expect(abs(try overall(.width, parts) - target) < 3e-6)
        }
        #expect(DesignAssemblyConnections.assembly(containing: parts[0].id, in: parts).count == 5)
        #expect(try overall(.depth, parts) == 0.6)
    }

    /// Tipping the table on its end makes its old height the new width.
    @Test func tiltingTheAssemblyChoosesTheStretchingPartsAgain() throws {
        let post = try box(0.1, 0.1, 1, at: .zero)
        let foot = try box(0.1, 0.1, 0.1, at: [0.1, 0, 0])
        let upright = [foot, post]
        let held = Held(upright)
        let result = held.resize(.width, of: tippedOver(upright), to: 1.2, fit: fit())
        #expect(abs(try value(result[1], .height) - 1.2) < 1e-5)
        #expect(result[0].shape == foot.shape)
    }

    /// The part each one plays is settled again when the rotation ends, not at every step.
    @MainActor
    @Test func narrowingInStepsAndWideningAgainRestoresATippedAssembly() throws {
        let upright = try [box(0.1, 0.1, 0.6, at: [0.1, 0, 0]), box(0.1, 0.1, 1, at: .zero)]
        let controller = DesignSelectionController()
        controller.selectAssembly(touching: upright[1].id, in: upright)
        var parts = tippedOver(upright)
        controller.updateAssemblySupport(in: parts)
        let contacts = try #require(controller.assemblyContacts)
        let layout = try #require(controller.assemblyLayout)
        let targets = (1...20).map { 1 - Double($0) * 0.02 } + (1...20).map { 0.6 + Double($0) * 0.02 }
        for target in targets {
            parts = DesignAssemblyGeometry.resize(.width, of: parts, contacts: contacts, layout: layout, to: target, fit: fit())
        }
        #expect(abs(try value(parts[0], .height) - 0.6) < 1e-5)
        #expect(abs(try value(parts[1], .height) - 1) < 1e-5)
    }

    /// `parts` turned a quarter about the depth axis, as one.
    private func tippedOver(_ parts: [DesignItem]) -> [DesignItem] {
        let tip = DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 0, 0, 90))
        return parts.map { part in
            part.with(
                basePosition: simd_act(tip, part.centerPosition) + [0, 1, 0] - part.shape.localBounds.center,
                orientation: tip * part.orientation
            )
        }
    }

    // MARK: - Unavailable

    @Test func aTopMadeOfTwoHalvesCannotBePulledApart() throws {
        let legs = try Array(table().prefix(4))
        let halves = try [box(0.6, 0.6, 0.04, at: [-0.3, 0.7, 0]), box(0.6, 0.6, 0.04, at: [0.3, 0.7, 0])]
        let start = legs + halves
        #expect(blocks(start) == [.width: .partsWouldSeparate])
        for target in [1.0, 1.5] {
            let result = resized(.width, start, to: target)
            #expect(abs(try overall(.width, result) - 1.2) <= 2 * tolerance)
        }
        #expect(try overall(.depth, resized(.depth, start, to: 0.8)) == 0.8)
    }

    @Test func aRoundTopBlocksWidthAndDepthButNotHeight() throws {
        let cylinder = DesignShape.cylinder(try #require(DesignCylinderDimensions(diameterMeters: 1, heightMeters: 0.04)))
        let leg = try box(0.1, 0.1, 0.7, at: .zero)
        for yaw: Float in [0, 0.6] {
            #expect(blocks([leg, item(cylinder, at: [0, 0.7, 0], yaw: yaw)], touching: 0) == [
                .width: .cannotStretch(.cylinder, .width), .depth: .cannotStretch(.cylinder, .depth)
            ])
        }
    }

    @Test func aWidePartAtAnotherAngleBlocksWidth() throws {
        let start = try table(legYaw: 0.3)
        #expect(blocks(start, touching: 0)[.width] == .turnedPart)
        #expect(resized(.width, start, to: 1.4, touching: 0) == start)
        // Held by the top, the turned legs only move.
        #expect(blocks(start).isEmpty)
        #expect(try overall(.width, resized(.width, start, to: 1.4)) == 1.4)
    }

    @Test func widthAndDepthAreBlockedIndependently() throws {
        // A round bar as long as the table is wide, lying along it.
        let bar = item(.cylinder(try #require(DesignCylinderDimensions(diameterMeters: 0.35, heightMeters: 1.2))), at: .zero)
            .reoriented(to: DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 0, 0, 90)), contactY: 0)
        let start = [bar, try box(1.2, 0.6, 0.04, at: [0, 0.35, 0])]
        let found = blocks(start)
        #expect(found[.width] == nil)
        #expect(found[.depth] == .cannotStretch(.cylinder, .depth))
        #expect(abs(try value(resized(.width, start, to: 1.4)[0], .height) - 1.4) < 1e-6)
    }

    @Test func everyBlockHasAShortExplanationNamingTheRightChange() {
        #expect(DesignAssemblyResizeBlock.cannotStretch(.sphere, .width).message == "A sphere can't get wider on its own")
        #expect(DesignAssemblyResizeBlock.cannotStretch(.sphere, .depth).message == "A sphere can't get deeper on its own")
        #expect(DesignAssemblyResizeBlock.cannotStretch(.sphere, .height).message == "A sphere can't get taller on its own")
        for kind in DesignShapeKind.allCases {
            for dimension in DesignAssemblyDimension.allCases {
                #expect(DesignAssemblyResizeBlock.cannotStretch(kind, dimension).message.count <= 50)
            }
        }
        #expect(DesignAssemblyResizeBlock.turnedPart.message.count <= 50)
    }
}
