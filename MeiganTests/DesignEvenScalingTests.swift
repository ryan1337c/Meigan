//
//  DesignEvenScalingTests.swift
//  MeiganTests
//
//  Even scaling of one Design Item in `DesignAssemblyGeometry`, using real collision geometry.
//

import Foundation
import Testing
import simd
@testable import Meigan

struct DesignEvenScalingTests {
    private let up = SIMD3<Float>(0, 1, 0)
    private let tilt = DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 25, 40, 10))

    private func box(_ w: Double, _ d: Double, _ h: Double) throws -> DesignShape {
        .box(try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h)))
    }

    private func torus(_ outer: Double, _ tube: Double) throws -> DesignShape {
        .torus(try #require(DesignTorusDimensions(outerDiameterMeters: outer, tubeDiameterMeters: tube)))
    }

    private func item(_ shape: DesignShape, at base: SIMD3<Float> = .zero) -> DesignItem {
        DesignItem(shape: shape, basePosition: base, yaw: 0, planeNormal: up)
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

    private func value(_ item: DesignItem, _ id: DesignShapeParameterID) throws -> Double {
        try #require(item.shape.parameterValue(for: id))
    }

    // MARK: - Even scaling

    @Test(arguments: DesignShapeKind.allCases, [0.5, 1.7])
    func everyParameterScalesAndTheBaseStaysPut(kind: DesignShapeKind, factor: Double) throws {
        let shape = DesignShapeCatalog.entry(for: kind).defaultShape
        let base = SIMD3<Float>(0.3, 0.7, -1)
        for start in [item(shape, at: base), item(shape, at: base).reoriented(to: tilt, contactY: 0.7)] {
            let scaled = DesignAssemblyGeometry.scale(start, to: factor, fit: fit())
            #expect(scaled.factor == factor)
            for parameter in shape.parameterSchema {
                #expect(abs(try value(scaled.item, parameter.id) - value(start, parameter.id) * factor) < 1e-9)
            }
            #expect(abs(scaled.item.lowestY - 0.7) < 1e-5)
            #expect(scaled.item.basePosition.x == 0.3 && scaled.item.basePosition.z == -1)
            #expect(scaled.item.orientation == start.orientation)
            #expect(scaled.item.id == start.id)
        }
    }

    @Test func manySmallStepsEndExactlyWhereOneBigStepDoes() throws {
        let start = item(try box(0.31, 0.17, 0.23)).reoriented(to: tilt, contactY: 0.2)
        var factor = 1.0
        for step in 1...200 {
            factor = DesignAssemblyGeometry.scale(start, from: factor, to: 1 + Double(step) * 0.005, fit: fit()).factor
        }
        let stepped = DesignAssemblyGeometry.scale(start, from: factor, to: 1.37, fit: fit())
        #expect(stepped == DesignAssemblyGeometry.scale(start, to: 1.37, fit: fit()))
        #expect(DesignAssemblyGeometry.scale(start, from: 1.37, to: 1, fit: fit()).item.shape == start.shape)
    }

    // MARK: - Contact

    @Test func growthStopsAtContactInProportion() throws {
        let scene = fit(items: [item(try box(2, 2, 0.03), at: SIMD3(0, 0.3, 0))])
        let scaled = DesignAssemblyGeometry.scale(item(try box(0.1, 0.05, 0.2)), to: 4, fit: scene)
        #expect(scene.isClear(scaled.item))
        #expect(abs(try value(scaled.item, .height) - 0.3) <= 0.0005)
        #expect(abs(try value(scaled.item, .width) - 0.15) <= 0.0005)
        #expect(abs(try value(scaled.item, .depth) - 0.075) <= 0.0005)
    }

    @Test func aTiltedItemStopsAtContact() throws {
        let scene = fit(items: [item(try box(3, 3, 0.03), at: SIMD3(0, 0.5, 0))])
        let start = item(try box(0.1, 0.1, 0.2))
            .reoriented(to: DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 0, 0, 30)), contactY: 0)
        let scaled = DesignAssemblyGeometry.scale(start, to: 10, fit: scene)
        // Height of the start box tilted by 30°: 0.2·cos 30° + 0.1·sin 30° = 22.32 cm.
        #expect(abs(scaled.factor - 0.5 / 0.2232051) < 0.005)
        #expect(abs(scaled.item.lowestY) < 1e-5)
    }

    @Test func aRingStopsBeforeAPostInsteadOfSkippingPastIt() throws {
        let cylinder = try #require(DesignCylinderDimensions(diameterMeters: 0.02, heightMeters: 0.5))
        let scene = fit(items: [item(.cylinder(cylinder), at: SIMD3(0.25, 0, 0))])
        let start = item(try torus(0.30, 0.02))
        let past = DesignAssemblyGeometry.scale(start, to: 3, fit: fit()).item
        #expect(scene.isClear(past)) // the post would sit inside the bigger ring's hole

        let scaled = DesignAssemblyGeometry.scale(start, to: 3, fit: scene)
        #expect(scene.isClear(scaled.item))
        let outer = try value(scaled.item, .outerDiameter)
        #expect(outer > 0.46 && outer < 0.50)
    }

    @Test func anOverlappingItemCanShrinkButNotGrow() throws {
        let scene = fit(items: [item(try box(0.6, 0.6, 0.03), at: SIMD3(0, 0.68, 0))])
        let start = item(try box(0.05, 0.05, 0.7))
        #expect(!scene.isClear(start))
        #expect(DesignAssemblyGeometry.scale(start, to: 0.99, fit: scene).factor == 0.99)
        #expect(DesignAssemblyGeometry.scale(start, to: 0.5, fit: scene).factor == 0.5)
        #expect(DesignAssemblyGeometry.scale(start, to: 1.2, fit: scene).item == start)
    }

    // MARK: - Size limits

    @Test func theFirstParameterToReachItsLimitStopsTheRest() throws {
        let start = item(try box(0.5, 0.2, 0.1))
        let largest = DesignAssemblyGeometry.scale(start, to: 1000, fit: fit()).item
        #expect(try value(largest, .width) == 10)
        #expect(abs(try value(largest, .depth) - 4) < 1e-9)
        #expect(abs(try value(largest, .height) - 2) < 1e-9)

        let smallest = DesignAssemblyGeometry.scale(start, to: 0.0001, fit: fit()).item
        #expect(abs(try value(smallest, .width) - 0.05) < 1e-9)
        #expect(abs(try value(smallest, .depth) - 0.02) < 1e-9)
        #expect(try value(smallest, .height) == 0.01)
    }

    @Test func aRingStopsShrinkingWhenItsHoleIsAsSmallAsAllowed() throws {
        // 30 cm across with 14 cm tubes leaves a 2 cm hole; the smallest allowed is 1 cm.
        let smallest = DesignAssemblyGeometry.scale(item(try torus(0.30, 0.14)), to: 0.1, fit: fit()).item
        #expect(abs(try value(smallest, .outerDiameter) - 0.15) < 1e-6)
        #expect(abs(try value(smallest, .tubeDiameter) - 0.07) < 1e-6)
    }

    @Test(arguments: DesignShapeKind.allCases)
    func everyShapeReachesBothLimitsAndComesBack(kind: DesignShapeKind) throws {
        let start = item(DesignShapeCatalog.entry(for: kind).defaultShape)
        for request in [0.0001, 1000] {
            let limited = DesignAssemblyGeometry.scale(start, to: request, fit: fit())
            #expect(limited.item.shape != start.shape)
            let again = DesignAssemblyGeometry.scale(limited.item, to: request, fit: fit())
            #expect(abs(again.factor - 1) < 1e-6)
            #expect(DesignAssemblyGeometry.scale(start, from: limited.factor, to: 1, fit: fit()).item == start)
        }
    }

    @Test func aMeaninglessFactorChangesNothing() throws {
        let start = item(try box(0.5, 0.2, 0.1))
        #expect(DesignAssemblyGeometry.scale(start, to: .nan, fit: fit()).item == start)
    }
}
