//
//  DesignAssemblyHeightTests.swift
//  MeiganTests
//
//  Changing the overall height of a Design Assembly: floor parts grow, what rests on them
//  rides along, and nothing comes apart. Uses real collision geometry.
//

import Foundation
import Testing
import simd
@testable import Meigan

struct DesignAssemblyHeightTests {
    /// Existing placed-item overlap tolerance.
    private let tolerance = 0.0005

    private func box(_ w: Double, _ d: Double, _ h: Double, at base: SIMD3<Float>, yaw: Float = 0) throws -> DesignItem {
        item(.box(try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))), at: base, yaw: yaw)
    }

    private func sphere(_ diameter: Double, at base: SIMD3<Float>) throws -> DesignItem {
        item(.sphere(try #require(DesignSphereDimensions(diameterMeters: diameter))), at: base)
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

    private func resized(_ parts: [DesignItem], to height: Double, around obstacles: [DesignItem] = []) -> [DesignItem] {
        resized(parts, contacts: DesignAssemblyContacts(parts: parts), to: height, around: obstacles)
    }

    private func resized(
        _ parts: [DesignItem], contacts: DesignAssemblyContacts, to height: Double, around obstacles: [DesignItem] = []
    ) -> [DesignItem] {
        DesignAssemblyGeometry.resize(
            .height, of: parts, contacts: contacts, layout: DesignAssemblyLayout(parts: parts, touchedItemID: parts[0].id),
            to: height, fit: fit(items: obstacles)
        )
    }

    private func block(_ parts: [DesignItem]) -> DesignAssemblyResizeBlock? {
        DesignAssemblyGeometry.resizeBlocks(
            of: parts, contacts: DesignAssemblyContacts(parts: parts),
            layout: DesignAssemblyLayout(parts: parts, touchedItemID: parts[0].id)
        )[.height]
    }

    private func height(_ item: DesignItem) throws -> Double {
        try #require(item.shape.parameterValue(for: .height))
    }

    private func overallHeight(_ parts: [DesignItem]) throws -> Double {
        try #require(DesignAssemblyBounds(items: parts, touchedItemID: parts[0].id)).meters(.height)
    }

    /// Four 70 cm legs, then a 4 cm top: 74 cm overall.
    private func table(floorY: Float = 0) throws -> [DesignItem] {
        let legs = try [SIMD2<Float>(-0.5, -0.2), [0.5, -0.2], [-0.5, 0.2], [0.5, 0.2]].map {
            try box(0.05, 0.05, 0.7, at: [$0.x, floorY, $0.y])
        }
        return try legs + [box(1.2, 0.6, 0.04, at: [0, floorY + 0.7, 0])]
    }

    // MARK: - Growing and riding

    @Test(arguments: [0.94, 0.54], [Float(0), -1.37])
    func aTableChangesHeightThroughItsLegsAlone(target: Double, floorY: Float) throws {
        let start = try table(floorY: floorY)
        let result = resized(start, to: target)
        #expect(result.map(\.id) == start.map(\.id))
        for (before, after) in zip(start, result).prefix(4) {
            #expect(abs(try height(after) - (0.7 + target - 0.74)) < 1e-9)
            #expect(after.shape.parameterValue(for: .width) == 0.05)
            #expect(after.shape.parameterValue(for: .depth) == 0.05)
            #expect(simd_distance(after.basePosition, before.basePosition) < 1e-6)
        }
        #expect(result[4].shape == start[4].shape)
        #expect(abs(Double(result[4].basePosition.y - floorY) - (target - 0.04)) < 1e-6)
        #expect(try overallHeight(result) == target)
    }

    @Test func whatRestsIndirectlyRidesAlongAtTheSameSize() throws {
        let start = try [
            box(0.3, 0.3, 0.5, at: [0, 0, 0]), box(0.4, 0.4, 0.02, at: [0, 0.5, 0]), sphere(0.2, at: [0, 0.52, 0])
        ]
        let result = resized(start, to: 0.92)
        #expect(abs(try height(result[0]) - 0.7) < 1e-9)
        #expect(result[2].shape == start[2].shape)
        #expect(abs(result[2].basePosition.y - 0.72) < 1e-6)
    }

    /// The ball touches only the ring's sloping inside, well below the ring's top. Its position is
    /// where the collision hulls meet, 4 mm lower than the ideal curves would.
    @Test func aBallSittingInARingRidesWithIt() throws {
        let ring = item(.torus(try #require(DesignTorusDimensions(outerDiameterMeters: 0.3, tubeDiameterMeters: 0.06))), at: [0, 0.5, 0])
        let ball = try sphere(0.3, at: [0, 0.51, 0])
        let result = resized([try box(0.5, 0.5, 0.5, at: .zero), ring, ball], to: 0.9)
        #expect(abs(try height(result[0]) - 0.59) < 1e-5)
        #expect(abs(result[2].basePosition.y - 0.6) < 1e-5)
    }

    /// A shorter block standing beside a leg grows by the same amount, not in proportion.
    @Test func everyFloorPartGrowsByTheSameAmount() throws {
        let start = try table() + [box(0.1, 0.1, 0.2, at: [-0.425, 0, -0.2])]
        let result = resized(start, to: 0.84)
        #expect(abs(try height(result[0]) - 0.8) < 1e-9)
        #expect(abs(try height(result[5]) - 0.3) < 1e-9)
    }

    @Test func aPartAttachedOnlyAtTheSideStaysPut() throws {
        let bar = try box(0.95, 0.03, 0.03, at: [0, 0.3, -0.2])
        let start = try table() + [bar]
        #expect(block(start) == nil)
        #expect(resized(start, to: 1.0)[5] == bar)
    }

    // MARK: - Stopping

    @Test func aShrinkingLegStopsBeforeItLeavesACrossbarBehind() throws {
        let bar = try box(0.95, 0.03, 0.03, at: [0, 0.3, -0.2])
        let result = resized(try table() + [bar], to: 0.1)
        // The top would hit the bar's upper side at 33 cm before the legs drop below it.
        #expect(abs(try height(result[0]) - 0.33) <= tolerance + 0.0001)
        #expect(result[5] == bar)

        // A peg on the side of a short block that stands by a leg: the block may not drop below it.
        let block = try box(0.1, 0.1, 0.2, at: [-0.425, 0, -0.2])
        let peg = try box(0.1, 0.03, 0.03, at: [-0.325, 0.15, -0.2])
        let shortened = resized(try table() + [block, peg], to: 0.6)
        #expect(abs(try height(shortened[5]) - 0.15) <= tolerance + 0.0001)
        #expect(shortened[6] == peg)
    }

    @Test func aTopStopsAtAnItemStandingOnASideShelf() throws {
        let post = try box(0.1, 0.1, 0.7, at: [0, 0, 0])
        let top = try box(0.6, 0.6, 0.04, at: [0, 0.7, 0])
        let shelf = try box(0.2, 0.2, 0.02, at: [0.15, 0.3, 0])
        let vase = try box(0.05, 0.05, 0.2, at: [0.15, 0.32, 0])
        let start = [post, top, shelf, vase]
        let result = resized(start, to: 0.4)
        #expect(abs(try height(result[0]) - 0.52) <= tolerance + 0.0001)
        #expect(result[2...] == start[2...])

        // Contacts are those from the hold, so landing on the vase doesn't pin the top there.
        let contacts = DesignAssemblyContacts(parts: start)
        let regrown = resized(result, contacts: contacts, to: 0.8)
        #expect(abs(try height(regrown[0]) - 0.76) < 1e-6)
    }

    @Test func growthStopsAtAnObstacleOutsideTheAssembly() throws {
        // A thin shelf over one edge only: tall requests must not step through it.
        let shelf = try box(0.3, 0.3, 0.01, at: [0.6, 0.9, 0])
        for target in [0.95, 3.0] {
            let result = resized(try table(), to: target, around: [shelf])
            #expect(abs(try overallHeight(result) - 0.9) <= tolerance)
            #expect(result.allSatisfy(fit(items: [shelf]).isClear))
        }
    }

    @Test func loweringStopsAtAnObstacleUnderTheTop() throws {
        let chair = try box(0.4, 0.3, 0.45, at: [0, 0, 0])
        let result = resized(try table(), to: 0.2, around: [chair])
        #expect(abs(try overallHeight(result) - 0.49) <= tolerance)
    }

    @Test func aChangeStopsAtTheShortestFloorPartsLimit() throws {
        let start = try table() + [box(0.1, 0.1, 0.2, at: [-0.425, 0, -0.2])]
        let result = resized(start, to: 0.05)
        #expect(abs(try height(result[5]) - DesignDimensions.minMeters) < 1e-6)
        #expect(abs(try height(result[0]) - 0.51) < 1e-6)
    }

    @Test func repeatedBlockedRequestsDoNotCreepPastContact() throws {
        let bar = try box(0.95, 0.03, 0.03, at: [0, 0.3, -0.2])
        var parts = try table() + [bar]
        let contacts = DesignAssemblyContacts(parts: parts)
        for _ in 0..<40 {
            parts = resized(parts, contacts: contacts, to: 0.1)
        }
        #expect(try height(parts[0]) > 0.3294)
    }

    @Test func manySmallChangesKeepTheTableTogether() throws {
        var parts = try table(floorY: -1.37)
        let contacts = DesignAssemblyContacts(parts: parts)
        for step in 1...300 {
            let target = 0.74 + 0.4 * sin(Double(step) * 0.7)
            parts = resized(parts, contacts: contacts, to: target)
            #expect(abs(try overallHeight(parts) - target) < 2e-6)
        }
        #expect(DesignAssemblyConnections.assembly(containing: parts[0].id, in: parts).count == 5)
    }

    // MARK: - Unavailable

    @Test func aSphereTorusOrTiltedPartOnTheFloorBlocksHeight() throws {
        let ball = try sphere(0.2, at: [0, 0, 0])
        #expect(try block([ball, box(0.3, 0.3, 0.02, at: [0, 0.2, 0])]) == .cannotStretch(.sphere, .height))

        let ring = item(.torus(try #require(DesignTorusDimensions(outerDiameterMeters: 0.4, tubeDiameterMeters: 0.1))), at: .zero)
        #expect(try block([ring, box(0.5, 0.5, 0.02, at: [0, 0.1, 0])]) == .cannotStretch(.torus, .height))

        let leaning = try box(0.1, 0.1, 0.5, at: .zero)
            .reoriented(to: DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 0, 0, 30)), contactY: 0)
        let start = [leaning, try box(0.1, 0.1, 0.1, at: [0, leaning.shape.worldCenter(at: leaning.pose).y + 0.24, 0])]
        #expect(block(start) == .tiltedPart)
        #expect(resized(start, to: 1) == start)
    }

    @Test func aTopAlsoRestingOnSomethingThatStaysPutBlocksHeight() throws {
        let start = try [
            box(0.1, 0.1, 0.7, at: [0, 0, 0]), box(0.6, 0.6, 0.04, at: [0, 0.7, 0]), box(0.1, 0.1, 0.2, at: [0.1, 0.5, 0])
        ]
        #expect(block(start) == .partsWouldSeparate)
        let result = resized(start, to: 1)
        #expect(try overallHeight(result) - 0.74 <= tolerance + 0.0001)
    }

    @Test func aTallerPartAttachedAtTheSideBlocksHeight() throws {
        let start = try [box(0.1, 0.1, 0.5, at: .zero), box(0.05, 0.05, 1, at: [0.075, 0.3, 0])]
        #expect(block(start) == .tallestPartStaysPut)
        #expect(resized(start, to: 2) == start)
    }

    @Test func everyBlockHasAShortExplanation() {
        let blocks: [DesignAssemblyResizeBlock] = [
            .cannotStretch(.sphere, .height), .cannotStretch(.torus, .height), .tiltedPart, .tallestPartStaysPut, .partsWouldSeparate
        ]
        for block in blocks {
            #expect(!block.message.isEmpty && block.message.count <= 50)
        }
    }
}
