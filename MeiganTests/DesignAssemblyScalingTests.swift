//
//  DesignAssemblyScalingTests.swift
//  MeiganTests
//
//  Even scaling of a whole Design Assembly in `DesignAssemblyGeometry`, using real collision geometry.
//

import Foundation
import Testing
import simd
@testable import Meigan

struct DesignAssemblyScalingTests {
    private let up = SIMD3<Float>(0, 1, 0)

    private func item(_ shape: DesignShape, at base: SIMD3<Float>) -> DesignItem {
        DesignItem(shape: shape, basePosition: base, yaw: 0, planeNormal: up)
    }

    private func box(_ w: Double, _ d: Double, _ h: Double, at base: SIMD3<Float>) throws -> DesignItem {
        item(.box(try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))), at: base)
    }

    private func body(_ parts: [DesignItem]) throws -> DesignDragBody {
        try #require(DesignDragBody(parts: parts, leadID: parts[0].id))
    }

    /// Table 1 m wide and 0.6 m deep: a 2 cm top on two 5 cm legs, 70 cm tall, whose sides facing
    /// each other are 85 cm apart. The base is centred on `center`.
    private func table(at center: SIMD3<Float> = .zero) throws -> DesignDragBody {
        try body([
            box(0.05, 0.05, 0.7, at: center + SIMD3(-0.45, 0, 0)),
            box(0.05, 0.05, 0.7, at: center + SIMD3(0.45, 0, 0)),
            box(1, 0.6, 0.02, at: center + SIMD3(0, 0.7, 0))
        ])
    }

    private func sphereOnPrism() throws -> DesignDragBody {
        let prism = try #require(DesignTriangularPrismDimensions(widthMeters: 0.2, heightMeters: 0.2, lengthMeters: 0.3))
        let sphere = try #require(DesignSphereDimensions(diameterMeters: 0.1))
        return try body([
            item(.triangularPrism(prism), at: SIMD3(0.4, 0.1, -1)),
            item(.sphere(sphere), at: SIMD3(0.4, 0.3, -1))
        ])
    }

    /// `body` turned as one rigid piece about its lead's centre.
    private func turned(_ body: DesignDragBody, by rotation: simd_quatf) throws -> DesignDragBody {
        let pivot = body.lead.centerPosition
        return try self.body(body.parts.map { part in
            let center = pivot + simd_act(rotation, part.centerPosition - pivot)
            return part.with(
                basePosition: part.basePosition + (center - part.centerPosition),
                orientation: rotation * part.orientation
            )
        })
    }

    private func fit(items: [DesignItem] = []) -> DesignAssemblyFit {
        DesignAssemblyFit(
            isClear: {
                DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                    volume: DesignPlacementVolume(item: $0), walls: [], placedItems: items
                ).isValid
            },
            overlapDepths: {
                DesignWallCollision.overlapDepths(
                    volume: DesignPlacementVolume(item: $0), walls: [], placedItems: items
                )
            }
        )
    }

    private func expectSizes(of scaled: DesignDragBody, toBe factor: Double, times start: DesignDragBody) throws {
        #expect(scaled.parts.map(\.id) == start.parts.map(\.id))
        for (part, original) in zip(scaled.parts, start.parts) {
            for parameter in original.shape.parameterSchema {
                let size = try #require(part.shape.parameterValue(for: parameter.id))
                let before = try #require(original.shape.parameterValue(for: parameter.id))
                #expect(abs(size - before * factor) < 1e-9)
            }
            #expect(part.orientation == original.orientation)
        }
    }

    private func isOneAssembly(_ body: DesignDragBody) -> Bool {
        DesignAssemblyConnections.assembly(containing: body.lead.id, in: body.parts).count == body.parts.count
    }

    // MARK: - Even scaling

    @Test(arguments: [0.5, 1.7])
    func sizesAndSpacingScaleByOneFactorAboutTheMiddleOfTheBase(factor: Double) throws {
        let center = SIMD3<Float>(0.3, 0.7, -1)
        let start = try table(at: center)
        let scaled = DesignAssemblyGeometry.scale(start, to: factor, fit: fit())

        #expect(scaled.factor == factor)
        try expectSizes(of: scaled.body, toBe: factor, times: start)
        for (part, original) in zip(scaled.body.parts, start.parts) {
            let expected = center + (original.basePosition - center) * Float(factor)
            #expect(simd_distance(part.basePosition, expected) < 1e-5)
        }
        #expect(abs(scaled.body.lowestY - 0.7) < 1e-5)
    }

    @Test func aSphereStaysOnItsPrismWhilePinchingDownAndUp() throws {
        let start = try sphereOnPrism()
        var factor = 1.0
        for request in [0.8, 0.5, 0.31, 0.6, 1.4, 2.5] {
            let scaled = DesignAssemblyGeometry.scale(start, from: factor, to: request, fit: fit())
            factor = scaled.factor
            #expect(factor == request)
            // The ridge is 20 cm above the base, where the sphere rests.
            #expect(abs(scaled.body.parts[1].lowestY - (0.1 + 0.2 * Float(request))) < 1e-5)
            #expect(isOneAssembly(scaled.body))
        }
        #expect(DesignAssemblyGeometry.scale(start, from: factor, to: 1, fit: fit()).body == start)
    }

    @Test(arguments: [0.5, 1.9])
    func aTiltedAssemblyKeepsItsTiltAndItsLowestPoint(factor: Double) throws {
        let tilt = DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 25, 40, 10))
        for start in [try turned(sphereOnPrism(), by: tilt), try turned(table(), by: tilt)] {
            let scaled = DesignAssemblyGeometry.scale(start, to: factor, fit: fit())
            try expectSizes(of: scaled.body, toBe: factor, times: start)
            #expect(abs(scaled.body.lowestY - start.lowestY) < 1e-5)
            #expect(isOneAssembly(scaled.body))
            for (part, original) in zip(scaled.body.parts, start.parts) {
                let offset = part.centerPosition - scaled.body.lead.centerPosition
                let before = original.centerPosition - start.lead.centerPosition
                #expect(simd_distance(offset, before * Float(factor)) < 1e-5)
            }
        }
    }

    @Test func aTiltedPartScalesWithTheUprightOneItLeansOn() throws {
        let post = try box(0.1, 0.1, 0.5, at: .zero)
        let plank = try box(0.05, 0.05, 0.4, at: SIMD3(0.1, 0, 0))
            .reoriented(to: DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 0, 0, 20)), contactY: 0)
        let start = try body([post, plank])
        #expect(isOneAssembly(start))
        let scaled = DesignAssemblyGeometry.scale(start, to: 1.8, fit: fit())
        try expectSizes(of: scaled.body, toBe: 1.8, times: start)
        #expect(scaled.body.parts.allSatisfy { abs($0.lowestY) < 1e-5 })
    }

    @Test func manySmallStepsEndExactlyWhereOneBigStepDoes() throws {
        let start = try table(at: SIMD3(0.3, 0.7, -1))
        var factor = 1.0
        for step in 1...50 {
            factor = DesignAssemblyGeometry.scale(start, from: factor, to: 1 + Double(step) * 0.013, fit: fit()).factor
        }
        let stepped = DesignAssemblyGeometry.scale(start, from: factor, to: 1.37, fit: fit())
        #expect(stepped.factor == 1.37)
        #expect(stepped == DesignAssemblyGeometry.scale(start, to: 1.37, fit: fit()))
    }

    // MARK: - Contact

    @Test func everyPartStopsWhenOneMeetsAnObstacle() throws {
        // Only the tabletop reaches this shelf, whose near side is at x = 0.6.
        let scene = fit(items: [try box(0.2, 1, 0.4, at: SIMD3(0.7, 0.7, 0))])
        let start = try table()
        let scaled = DesignAssemblyGeometry.scale(start, to: 3, fit: scene)
        #expect(abs(scaled.factor - 0.6 / 0.5) < 0.002)
        #expect(scaled.body.parts.allSatisfy(scene.isClear))
        try expectSizes(of: scaled.body, toBe: scaled.factor, times: start)
    }

    @Test func aLegStopsAtAPostInsteadOfSkippingPastIt() throws {
        // A low 2 cm post with its near side at x = 0.59; the leg's outer side starts at 0.475.
        let scene = fit(items: [try box(0.02, 0.02, 0.1, at: SIMD3(0.6, 0, 0))])
        let start = try table()
        let past = DesignAssemblyGeometry.scale(start, to: 3, fit: fit()).body
        #expect(past.parts[0].shape != start.parts[0].shape)
        #expect(past.parts.allSatisfy(scene.isClear))

        let scaled = DesignAssemblyGeometry.scale(start, to: 3, fit: scene)
        #expect(abs(scaled.factor - 0.59 / 0.475) < 0.002)
    }

    @Test func shrinkingStopsWhenTheLegsMeetSomethingBetweenThem() throws {
        // A low crate 60 cm wide; the legs' inner sides start 42.5 cm from the middle.
        let scene = fit(items: [try box(0.6, 0.4, 0.1, at: .zero)])
        let scaled = DesignAssemblyGeometry.scale(try table(), to: 0.5, fit: scene)
        #expect(abs(scaled.factor - 0.3 / 0.425) < 0.002)
        #expect(scaled.body.parts.allSatisfy(scene.isClear))
    }

    @Test func anAssemblyWithOneOverlappingPartCanShrinkButNotGrow() throws {
        // The right leg is 1 cm inside this crate.
        let scene = fit(items: [try box(0.2, 0.2, 0.1, at: SIMD3(0.565, 0, 0))])
        let start = try table()
        #expect(start.parts.map(scene.isClear) == [true, false, true])
        #expect(DesignAssemblyGeometry.scale(start, to: 0.8, fit: scene).factor == 0.8)
        #expect(DesignAssemblyGeometry.scale(start, to: 1.2, fit: scene).body == start)
    }

    // MARK: - Size limits

    @Test func theFirstPartToReachItsLimitStopsTheRest() throws {
        let start = try table()
        // The 2 cm top reaches the 1 cm minimum at half size; the legs could go on to a fifth.
        let smallest = DesignAssemblyGeometry.scale(start, to: 0.01, fit: fit())
        #expect(abs(smallest.factor - 0.5) < 1e-9)
        try expectSizes(of: smallest.body, toBe: 0.5, times: start)
        // Its 1 m width reaches the 10 m maximum at ten times; the legs could go on past fourteen.
        let largest = DesignAssemblyGeometry.scale(start, to: 1000, fit: fit())
        #expect(abs(largest.factor - 10) < 1e-9)
        try expectSizes(of: largest.body, toBe: 10, times: start)
    }
}
