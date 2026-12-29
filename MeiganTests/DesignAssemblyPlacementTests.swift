//
//  DesignAssemblyPlacementTests.swift
//  MeiganTests
//
//  Placing several parts at once: a copied Design Assembly keeps its parts' exact relative
//  poses, fits only if every part fits, and is added to the Design Session whole or not at all.
//

import Foundation
import Testing
import simd
@testable import Meigan

/// Assemblies shared by the copy and placement tests.
enum DesignAssemblySamples {
    static func box(
        _ w: Double, _ d: Double, _ h: Double,
        at base: SIMD3<Float>,
        orientation: simd_quatf = DesignOrientation.upright(yaw: 0)
    ) throws -> DesignItem {
        let dimensions = try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))
        return DesignItem(dimensions: dimensions, basePosition: base, orientation: orientation, planeNormal: [0, 1, 0])
    }

    /// Four 5 cm legs flush under a 120 × 60 × 4 cm top, 74 cm tall. The legs come first.
    static func table(at base: SIMD3<Float> = .zero, yaw: Float = 0) throws -> [DesignItem] {
        let turn = DesignOrientation.upright(yaw: yaw)
        let corners: [SIMD3<Float>] = [[-0.55, 0, -0.25], [0.55, 0, -0.25], [-0.55, 0, 0.25], [0.55, 0, 0.25]]
        let legs = try corners.map { try box(0.05, 0.05, 0.7, at: base + simd_act(turn, $0), orientation: turn) }
        return try legs + [box(1.2, 0.6, 0.04, at: base + [0, 0.7, 0], orientation: turn)]
    }
}

struct DesignAssemblyPlacementTests {
    private let up = SIMD3<Float>(0, 1, 0)

    private func angle(_ a: simd_quatf, _ b: simd_quatf) -> Float {
        2 * asinf(min(1, simd_length((a.inverse * b).imag)))
    }

    private func table(at base: SIMD3<Float> = .zero, yaw: Float = 0) throws -> [DesignItem] {
        try DesignAssemblySamples.table(at: base, yaw: yaw)
    }

    /// Every part's pose as seen from the first part must match the original.
    private func expectSameArrangement(_ copies: [DesignItem], as originals: [DesignItem]) throws {
        let copy = try #require(copies.first), original = try #require(originals.first)
        #expect(copies.map(\.shape) == originals.map(\.shape))
        for (a, b) in zip(copies, originals) {
            let copied = simd_act(copy.orientation.inverse, a.centerPosition - copy.centerPosition)
            let expected = simd_act(original.orientation.inverse, b.centerPosition - original.centerPosition)
            #expect(simd_distance(copied, expected) < 1e-5)
            #expect(angle(copy.orientation.inverse * a.orientation, original.orientation.inverse * b.orientation) < 1e-3)
        }
    }

    // MARK: - Relative poses

    @Test func copiedTableTurnsAboutItsBasePointToTheNewHeading() throws {
        let originals = try table(at: [3, 0.4, -2], yaw: 0.7)
        let template = try #require(DesignPlacementTemplate(copying: originals, touchedItemID: originals[1].id))
        let target = SIMD3<Float>(-4, 1.1, 6)
        let copies = template.items(on: target, heading: 2.1, planeNormal: up)

        try expectSameArrangement(copies, as: originals)
        // The table is symmetric, so its base point is on the floor under the middle of the top.
        #expect(simd_distance(copies[4].basePosition, target + [0, 0.7, 0]) < 1e-5)
        #expect(copies.allSatisfy { abs($0.yaw - 2.1) < 1e-4 })
        #expect(Set(copies.map(\.id)).isDisjoint(with: originals.map(\.id)))
        #expect(Set(copies.map(\.id)).count == 5)
    }

    @Test(arguments: [0, 1.234, -2.9] as [Float])
    func everyPartOfACopyIsStillConnected(heading: Float) throws {
        let ball = try DesignItem(
            shape: .sphere(#require(DesignSphereDimensions(diameterMeters: 0.2))),
            basePosition: [3.2, 1.14, -2.1], yaw: 0.3, planeNormal: up
        )
        // 1.9 mm above the top: just inside the 2 mm that still counts as touching.
        let hovering = try DesignAssemblySamples.box(0.1, 0.1, 0.1, at: [2.8, 1.1419, -2])
        let originals = try table(at: [3, 0.4, -2], yaw: 0.7) + [ball, hovering]
        let all = Set(originals.map(\.id))
        try #require(DesignAssemblyConnections.assembly(containing: ball.id, in: originals) == all)

        let template = try #require(DesignPlacementTemplate(copying: originals, touchedItemID: ball.id))
        let copies = template.items(on: [8, 0, -9], heading: heading, planeNormal: up)
        try expectSameArrangement(copies, as: originals)
        for copy in copies {
            #expect(DesignAssemblyConnections.assembly(containing: copy.id, in: copies) == Set(copies.map(\.id)))
        }
    }

    @Test func theLowestPartRestsOnTheSurfaceEvenWhenItIsTilted() throws {
        let tilt = DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 20, 50, 30))
        let foot = try DesignAssemblySamples.box(0.3, 0.2, 0.1, at: [0, 0.5, 0], orientation: tilt)
        let post = try DesignAssemblySamples.box(0.05, 0.05, 0.8, at: [0, 0.55, 0])
        try #require(foot.lowestY < post.lowestY)

        let template = try #require(DesignPlacementTemplate(copying: [post, foot], touchedItemID: post.id))
        let copies = template.items(on: [1, 0.25, 1], heading: 0.9, planeNormal: up)
        try expectSameArrangement(copies, as: [post, foot])
        #expect(abs(copies[1].lowestY - 0.25) < 1e-5)
        #expect(copies[0].lowestY > 0.25)
    }

    @Test func aCopyOfACopyDoesNotDrift() throws {
        let originals = try table(at: [3, 0.4, -2], yaw: 0.7)
        var latest = originals
        for step in 1...10 {
            let template = try #require(DesignPlacementTemplate(copying: latest, touchedItemID: latest[0].id))
            latest = template.items(on: [Float(step), 0, 2], heading: Float(step), planeNormal: up)
        }
        try expectSameArrangement(latest, as: originals)
    }

    @Test func oneItemIsCopiedTheSameWayThroughEitherPath() throws {
        let tilt = DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 20, 50, 30))
        let item = try DesignAssemblySamples.box(0.3, 0.2, 0.1, at: [1, 0.5, 0], orientation: tilt)
        #expect(DesignPlacementTemplate(copying: [item], touchedItemID: item.id) == DesignPlacementTemplate(copying: item))
    }

    @Test func nothingIsCopiedWithoutTheTouchedItem() throws {
        #expect(DesignPlacementTemplate(copying: try table(), touchedItemID: UUID()) == nil)
        #expect(DesignPlacementTemplate(copying: [], touchedItemID: UUID()) == nil)
    }

    // MARK: - Fit

    /// A wall crossing world X at `x`, seen from the -X side.
    private func wall(atX x: Float) -> DesignWallPlane {
        DesignWallPlane(
            center: [x, 1, 0], normal: [-1, 0, 0], tangentU: [0, 0, 1], tangentV: [0, 1, 0],
            halfWidth: 2, halfHeight: 1
        )
    }

    private func fit(
        _ items: [DesignItem], walls: [DesignWallPlane] = [], placed: [DesignItem] = []
    ) -> DesignFitResult {
        PlaneDesignCollisionChecker().checkFit(
            volumes: items.map(DesignPlacementVolume.init(item:)),
            walls: walls,
            placedItems: placed,
            meshFrame: nil,
            cameraPosition: [-2, 1.5, 0]
        )
    }

    @Test func partsDoNotBlockEachOther() throws {
        // Sunk 1 cm into the top, further than two placed items may overlap.
        let sunk = try DesignAssemblySamples.box(0.1, 0.1, 0.1, at: [0, 0.73, 0])
        #expect(fit(try table() + [sunk]) == .valid)
    }

    @Test func aWallThroughOnePartBlocksTheWholePreview() throws {
        let parts = try table()
        let nearWall = wall(atX: 0.59) // cuts the top's edge; every leg is clear of it
        try #require(fit(Array(parts.dropLast()), walls: [nearWall]) == .valid)
        guard case .blockedByWalls = fit([parts[4]], walls: [nearWall]) else {
            Issue.record("The top alone should be split by the wall")
            return
        }
        #expect(fit(parts, walls: [nearWall]) == .blockedWhole)
        #expect(fit(parts, walls: [wall(atX: 2)]) == .valid)
    }

    @Test func aPlacedItemUnderOneLegBlocksTheWholePreview() throws {
        let brick = try DesignAssemblySamples.box(0.1, 0.1, 0.1, at: [0.55, 0, 0.25])
        let clear = try DesignAssemblySamples.box(0.1, 0.1, 0.1, at: [0, 0, 0])
        #expect(fit(try table(), placed: [brick]) == .blockedWhole)
        #expect(fit(try table(), placed: [clear]) == .valid)
    }

    // MARK: - Slots

    @MainActor @Test func aSessionAddsEveryPartOrNone() throws {
        let session = DesignSession(maxCount: 8)
        #expect(session.place(try table()))
        #expect(session.count == 5)

        #expect(!session.place(try table(at: [5, 0, 0])))
        #expect(session.count == 5)

        let three = Array(try table(at: [5, 0, 0]).prefix(3))
        #expect(session.place(three))
        #expect(Array(session.items.suffix(3)) == three)
        #expect(session.slotsLeft == 0)
    }

    @Test func aShortageSaysHowManySlotsAreNeededAndLeft() {
        #expect(DesignSlotShortage(needed: 5, left: 3)?.message == "Needs 5 slots, 3 left")
        #expect(DesignSlotShortage(needed: 5, left: 0)?.message == "Needs 5 slots, 0 left")
        #expect(DesignSlotShortage(needed: 5, left: 5) == nil)
    }
}
