//
//  DesignAssemblyConnectionsTests.swift
//  MeiganTests
//
//  Which placed Design Items form one Design Assembly, using real collision geometry.
//

import Foundation
import Testing
import simd
@testable import Meigan

struct DesignAssemblyConnectionsTests {
    private func box(
        _ w: Double, _ d: Double, _ h: Double,
        at base: SIMD3<Float>,
        yaw: Float = 0
    ) throws -> DesignItem {
        let dimensions = try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))
        return item(.box(dimensions), at: base, yaw: yaw)
    }

    private func item(_ shape: DesignShape, at base: SIMD3<Float>, yaw: Float = 0) -> DesignItem {
        DesignItem(shape: shape, basePosition: base, yaw: yaw, planeNormal: SIMD3<Float>(0, 1, 0))
    }

    private func assembly(_ touched: DesignItem, _ others: DesignItem...) -> Set<UUID> {
        DesignAssemblyConnections.assembly(containing: touched.id, in: [touched] + others)
    }

    @Test func legTopAndLampFormOneAssemblyFromAnyPart() throws {
        let leg = try box(0.05, 0.05, 0.7, at: [0, 0, 0])
        let top = try box(1.2, 0.6, 0.04, at: [0, 0.7, 0])
        let lamp = try item(
            .cylinder(#require(DesignCylinderDimensions(diameterMeters: 0.15, heightMeters: 0.4))),
            at: [0.4, 0.74, 0.1]
        )
        let chair = try box(0.4, 0.4, 0.5, at: [2, 0, 0])
        let items = [lamp, chair, leg, top]
        let table: Set<UUID> = [leg.id, top.id, lamp.id]

        for part in [leg, top, lamp] {
            #expect(DesignAssemblyConnections.assembly(containing: part.id, in: items) == table)
        }
        #expect(DesignAssemblyConnections.assembly(containing: chair.id, in: items) == [chair.id])
    }

    @Test func oneMillimetreGapConnectsAndThreeDoesNotInAnyDirection() throws {
        let base = try box(0.2, 0.2, 0.2, at: [0, 1, 0])
        let directions: [SIMD3<Float>] = [
            [1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]
        ]
        for direction in directions {
            let near = try box(0.2, 0.2, 0.2, at: [0, 1, 0] + direction * 0.201)
            let far = try box(0.2, 0.2, 0.2, at: [0, 1, 0] + direction * 0.203)
            #expect(assembly(base, near) == [base.id, near.id], "1 mm along \(direction)")
            #expect(assembly(base, far) == [base.id], "3 mm along \(direction)")
        }
    }

    /// Each axis is only 1.8 mm apart, but the nearest corners are 3.1 mm apart.
    @Test func cornerGapUsesTheRealDistance() throws {
        let base = try box(0.2, 0.2, 0.2, at: [0, 0, 0])
        let far = try box(0.2, 0.2, 0.2, at: [0.2018, 0.2018, 0.2018])
        let near = try box(0.2, 0.2, 0.2, at: [0.2006, 0.2006, 0.2006])
        #expect(assembly(base, far) == [base.id])
        #expect(assembly(base, near) == [base.id, near.id])
    }

    @Test func itemsAwayFromTheOriginAndTurnedStillConnect() throws {
        let yaw: Float = 0.6
        let along = simd_act(simd_quatf(angle: yaw, axis: [0, 1, 0]), SIMD3<Float>(1, 0, 0))
        let origin: SIMD3<Float> = [6, 0.3, -7]
        let base = try box(0.5, 0.3, 0.4, at: origin, yaw: yaw)
        let near = try box(0.5, 0.3, 0.4, at: origin + along * 0.501, yaw: yaw)
        let far = try box(0.5, 0.3, 0.4, at: origin - along * 0.503, yaw: yaw)
        #expect(assembly(base, near, far) == [base.id, near.id])
    }

    @Test func slightlyOverlappingAndNestedItemsConnect() throws {
        let base = try box(0.2, 0.2, 0.2, at: [0, 0, 0])
        let pressed = try box(0.2, 0.2, 0.2, at: [0.1996, 0, 0])
        let inside = try box(0.05, 0.05, 0.05, at: [0, 0.07, 0])
        #expect(assembly(base, pressed) == [base.id, pressed.id])
        #expect(assembly(base, inside) == [base.id, inside.id])
    }

    @Test func sphereOnAPrismUsesTheShapeNotItsBoundingBox() throws {
        let sphere = try DesignShape.sphere(#require(DesignSphereDimensions(diameterMeters: 0.2)))
        let slab = try box(0.2, 0.2, 0.1, at: [0, 0, 0])
        let resting = item(sphere, at: [0, 0.1, 0])
        let floating = item(sphere, at: [0, 0.103, 0])
        // Bounding boxes overlap at this corner, but the ball itself is well clear of the slab.
        let beside = item(sphere, at: [0.19, 0.02, 0.19])
        #expect(assembly(slab, resting) == [slab.id, resting.id])
        #expect(assembly(slab, floating) == [slab.id])
        #expect(assembly(slab, beside) == [slab.id])
    }

    @Test func itemInsideATorusHoleIsNotConnected() throws {
        let ring = try item(
            .torus(#require(DesignTorusDimensions(outerDiameterMeters: 0.6, tubeDiameterMeters: 0.1))),
            at: [0, 0, 0]
        )
        let post = try box(0.1, 0.1, 0.1, at: [0, 0, 0])
        #expect(assembly(ring, post) == [ring.id])
    }

    @Test func unknownItemHasNoAssembly() {
        #expect(DesignAssemblyConnections.assembly(containing: UUID(), in: []).isEmpty)
    }
}
