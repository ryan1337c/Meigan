//
//  DesignAssemblyPinchSpacingTests.swift
//  MeiganTests
//
//  Pinching scales the small gaps and overlaps between touching parts too. These check that an
//  assembly is still the same assembly afterwards, however often it is pinched.
//

import Foundation
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignAssemblyPinchSpacingTests {
    private let up = SIMD3<Float>(0, 1, 0)
    private let connection = DesignAssemblyConnections.connectionToleranceMeters
    private let overlapTolerance = DesignPlacementVolume.placedItemOverlapToleranceMeters
    private let rounding: Float = 0.00001
    private let anywhere = DesignAssemblyFit(isClear: { _ in true }, overlapDepths: { _ in [] })

    // MARK: - Near-touching parts

    @Test(arguments: [1.3, 2, 6])
    func aSmallGapDoesNotSplitTheAssembly(scale: Double) throws {
        let start = try pedestal(gap: 0.0015)
        let scaled = pinched(start, to: scale)
        #expect(scaled.factor == scale)
        expectSameAssembly(scaled.body, as: start)
        #expect(scaled.body.parts[0].shape == start.parts[0].shape.evenlyScaled(by: scale))
        #expect(scaled.body.parts[1].shape == start.parts[1].shape.evenlyScaled(by: scale))
    }

    @Test func aGapThatStaysSmallEnoughScalesLikeEverythingElse() throws {
        let start = try pedestal(gap: 0.0005)
        let scaled = pinched(start, to: 0.6).body
        #expect(abs(gap(scaled) - 0.0003) < rounding)
    }

    @Test func partsThatLookFlushKeepLookingFlush() throws {
        let start = try pedestal(gap: 0.0003)
        #expect(gap(pinched(start, to: 5).body) <= overlapTolerance)
    }

    @Test func anOverlapWithinTheToleranceDoesNotGrowBeyondIt() throws {
        // Growing a leg until it touches leaves an overlap like this.
        let start = try pedestal(gap: -0.00049)
        let scaled = pinched(start, to: 3)
        #expect(scaled.factor == 3)
        #expect(gap(scaled.body) >= -overlapTolerance - rounding)
        expectSameAssembly(scaled.body, as: start)
    }

    // MARK: - Larger assemblies

    @Test func repeatedPinchesKeepEveryKindOfAssemblyTogether() throws {
        for (name, original) in try assemblies() {
            var body = original
            var total = 1.0
            for scale in [1.8, 0.7, 2.2, 0.4, 1.6, 1.3] {
                let start = body
                let scaled = pinched(start, to: scale)
                #expect(scaled.factor == scale, "\(name)")
                expectSameAssembly(scaled.body, as: start, name)
                #expect(pinched(start, from: scaled.factor, to: 1).body == start, "\(name)")
                body = scaled.body
                total *= scale
            }
            // Measured at the original size, no contact has moved by more than the connection rule.
            let base = original.baseCenter
            for (part, before) in zip(body.parts, original.parts) {
                let expected = before.basePosition - base
                let offset = (part.basePosition - body.baseCenter) / Float(total)
                #expect(simd_distance(offset, expected) <= connection * Float(original.parts.count - 1), "\(name)")
            }
        }
    }

    @Test func theTallestPossibleStackStaysTogether() throws {
        let start = try body((0..<DesignSession.defaultMaxCount).map {
            try box(0.2, 0.2, 0.05, at: SIMD3(0, Float($0) * 0.0518, 0))
        })
        let scaled = pinched(start, to: 1.5)
        #expect(scaled.factor == 1.5)
        expectSameAssembly(scaled.body, as: start)
    }

    @Test func legsThatCannotAllStayInTouchStopThePinch() throws {
        // One leg pushes the top up while the other is already 1.5 mm short of it.
        let start = try body([
            box(0.05, 0.05, 0.7, at: SIMD3(-0.4, 0, 0)),
            box(0.05, 0.05, 0.6985, at: SIMD3(0.4, 0, 0)),
            box(1, 0.5, 0.03, at: SIMD3(0, 0.7, 0))
        ])
        let scaled = pinched(start, to: 3)
        #expect(scaled.factor > 1.3 && scaled.factor < 1.8)
        expectSameAssembly(scaled.body, as: start)
        #expect(pinched(start, to: 0.4).factor == 0.4)
    }

    @Test func correctedPartsStillStopAtObstacles() throws {
        let start = try pedestal(gap: 0.0015)
        let shelf = try box(2, 2, 0.03, at: SIMD3(0, 0.8, 0))
        let isClear: (DesignItem) -> Bool = {
            DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                volume: DesignPlacementVolume(item: $0), walls: [], placedItems: [shelf]
            ).isValid
        }
        let scaled = DesignAssemblyGeometry.scale(
            start, to: 5, fit: DesignAssemblyFit(isClear: isClear, overlapDepths: { _ in [] })
        ).body
        #expect(scaled.parts.allSatisfy(isClear))
        let top = scaled.parts[1]
        #expect(abs(top.lowestY + top.shape.localBounds.extents.y - 0.8) <= 0.0006)
        expectSameAssembly(scaled, as: start)
    }

    // MARK: - Through the app

    @Test func holdingAgainAfterPinchingSelectsTheSameParts() async throws {
        let harness = DesignPanelHarness(unit: .centimeters, locale: Locale(identifier: "en_US_POSIX"))
        harness.coordinator.setupDesignRotation()
        harness.coordinator.setupDesignPinch()
        let state = harness.coordinator.designCoordinatorState
        let parts = try pedestal(gap: 0.0015).parts
        let leg = try harness.place(parts[0].shape, at: parts[0].basePosition)
        let top = try harness.place(parts[1].shape, at: parts[1].basePosition)
        let pinch = try #require(state.pinchController)
        for scale in [2.0, 0.5, 2, 1.5, 0.8] {
            state.selectionController.clearSelection()
            harness.coordinator.handleDesignSceneHold(hitItemID: top.id)
            await harness.settle()
            #expect(state.selectionController.selectedItemIDs == [leg.id, top.id])

            let before = state.session.items
            #expect(pinch.begin())
            for step in [scale, 1, scale] {
                pinch.update(scale: step)
                #expect((state.session.items == before) == (step == 1))
            }
            pinch.end()
            await harness.settle()
        }
        state.selectionController.clearSelection()
        harness.coordinator.handleDesignSceneHold(hitItemID: leg.id)
        #expect(state.selectionController.selectedItemIDs == [leg.id, top.id])
    }

    // MARK: - Helpers

    private func pinched(_ start: DesignDragBody, from reached: Double = 1, to scale: Double) -> DesignScaledBody {
        DesignAssemblyGeometry.scale(start, from: reached, to: scale, fit: anywhere)
    }

    private func expectSameAssembly(_ body: DesignDragBody, as start: DesignDragBody, _ name: String = "") {
        for part in body.parts {
            let found = DesignAssemblyConnections.assembly(containing: part.id, in: body.parts)
            #expect(found == Set(start.parts.map(\.id)), "\(name)")
        }
        for (index, first) in body.parts.enumerated() {
            for second in body.parts.dropFirst(index + 1) {
                #expect(overlap(first, second) <= overlapTolerance + rounding, "\(name)")
            }
        }
        #expect(abs(body.lowestY - start.lowestY) < rounding, "\(name)")
        for (part, before) in zip(body.parts, start.parts) where before.lowestY - start.lowestY < rounding {
            #expect(abs(part.lowestY - start.lowestY) < rounding, "\(name)")
        }
    }

    /// Smallest overlap along any direction, measured on the collision volumes themselves.
    private func overlap(_ first: DesignItem, _ second: DesignItem) -> Float {
        DesignCollisionGeometry.volumeOverlapDepth(
            first.shape.collisionVolume(at: first.pose), second.shape.collisionVolume(at: second.pose)
        )
    }

    /// Height between the pedestal's leg and its top.
    private func gap(_ pedestal: DesignDragBody) -> Float {
        let leg = pedestal.parts[0]
        return pedestal.parts[1].lowestY - (leg.lowestY + leg.shape.localBounds.extents.y)
    }

    private func pedestal(gap: Float) throws -> DesignDragBody {
        try body([
            box(0.1, 0.1, 0.4, at: .zero),
            box(0.6, 0.4, 0.05, at: SIMD3(0, 0.4 + gap, 0))
        ])
    }

    private func assemblies() throws -> [(String, DesignDragBody)] {
        let sphere = DesignShape.sphere(try #require(DesignSphereDimensions(diameterMeters: 0.15)))
        let cylinder = DesignShape.cylinder(try #require(DesignCylinderDimensions(diameterMeters: 0.1, heightMeters: 0.2)))
        let ring = DesignShape.torus(try #require(DesignTorusDimensions(outerDiameterMeters: 0.2, tubeDiameterMeters: 0.05)))
        // A table with a ball on it, a stack beside it on the floor and a box held only at its side.
        let furniture = try body([
            box(1, 0.6, 0.03, at: SIMD3(0, 0.7012, 0)),
            box(0.05, 0.05, 0.7, at: SIMD3(-0.4, 0, 0)),
            box(0.05, 0.05, 0.7, at: SIMD3(0.4, 0, 0)),
            item(sphere, at: SIMD3(0.1, 0.7327, 0)),
            box(0.2, 0.2, 0.3, at: SIMD3(0.5262, 0, 0)),
            item(cylinder, at: SIMD3(0.5262, 0.3018, 0)),
            box(0.1, 0.1, 0.1, at: SIMD3(-0.4769, 0.3, 0))
        ])
        let stack = try body((0..<8).map { try box(0.2, 0.2, 0.1, at: SIMD3(0, Float($0) * 0.1015, 0)) })
        let ballOnRing = try body([item(ring, at: .zero), item(sphere, at: SIMD3(0, 0.0125, 0))])
        #expect(DesignAssemblyConnections.areWithin(connection, ballOnRing.parts[0], ballOnRing.parts[1]))
        return [
            ("furniture", furniture),
            ("tilted furniture", try tilted(furniture)),
            ("stack", stack),
            ("ball on ring", ballOnRing)
        ]
    }

    private func tilted(_ start: DesignDragBody) throws -> DesignDragBody {
        let turn = DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 20, 40, 10))
        return try body(start.parts.map { part in
            let center = simd_act(turn, part.centerPosition)
            return part.with(
                basePosition: part.basePosition + (center - part.centerPosition), orientation: turn * part.orientation
            )
        })
    }

    private func item(_ shape: DesignShape, at base: SIMD3<Float>) -> DesignItem {
        DesignItem(shape: shape, basePosition: base, yaw: 0, planeNormal: up)
    }

    private func box(_ w: Double, _ d: Double, _ h: Double, at base: SIMD3<Float>) throws -> DesignItem {
        item(.box(try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))), at: base)
    }

    private func body(_ parts: [DesignItem]) throws -> DesignDragBody {
        try #require(DesignDragBody(parts: parts, leadID: parts[0].id))
    }
}
