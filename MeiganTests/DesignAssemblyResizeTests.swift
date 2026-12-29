//
//  DesignAssemblyResizeTests.swift
//  MeiganTests
//
//  Contact-limited resizing in `DesignAssemblyGeometry`, using real collision geometry.
//

import Foundation
import Testing
import simd
@testable import Meigan

struct DesignAssemblyResizeTests {
    private let up = SIMD3<Float>(0, 1, 0)
    /// Existing placed-item overlap tolerance.
    private let tolerance = 0.0005

    private func box(_ w: Double, _ d: Double, _ h: Double) throws -> DesignShape {
        .box(try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h)))
    }

    private func cylinder(_ diameter: Double, _ height: Double) throws -> DesignShape {
        .cylinder(try #require(DesignCylinderDimensions(diameterMeters: diameter, heightMeters: height)))
    }

    private func sphere(_ diameter: Double) throws -> DesignShape {
        .sphere(try #require(DesignSphereDimensions(diameterMeters: diameter)))
    }

    private func torus(_ outer: Double, _ tube: Double) throws -> DesignShape {
        .torus(try #require(DesignTorusDimensions(outerDiameterMeters: outer, tubeDiameterMeters: tube)))
    }

    private func item(_ shape: DesignShape, _ x: Float = 0, _ y: Float = 0, _ z: Float = 0, yaw: Float = 0) -> DesignItem {
        DesignItem(shape: shape, basePosition: SIMD3<Float>(x, y, z), yaw: yaw, planeNormal: up)
    }

    private func fit(walls: [DesignWallPlane] = [], items: [DesignItem] = []) -> DesignAssemblyFit {
        DesignAssemblyFit(
            isClear: {
                DesignCollisionGeometry.evaluateWallsAndPlacedItems(
                    volume: DesignPlacementVolume(item: $0), walls: walls, placedItems: items
                ).isValid
            },
            overlapDepths: {
                DesignWallCollision.overlapDepths(
                    volume: DesignPlacementVolume(item: $0), walls: walls, placedItems: items
                )
            }
        )
    }

    private func value(_ item: DesignItem, _ id: DesignShapeParameterID) throws -> Double {
        try #require(item.shape.parameterValue(for: id))
    }

    // MARK: - Contact

    @Test func anUnobstructedItemGetsExactlyTheRequestedSize() throws {
        let target = try box(0.05, 0.05, 0.7123456789)
        let resized = DesignAssemblyGeometry.resize(item(try box(0.05, 0.05, 0.7)), to: target, fit: fit())
        #expect(resized.shape == target)
        #expect(abs(resized.lowestY) < 1e-6)
    }

    @Test(arguments: [0.705, 0.75, 10.0])
    func aLegGrowsToTheTabletopHoweverMuchIsAskedFor(requested: Double) throws {
        let top = item(try box(0.6, 0.6, 0.03), 0, 0.703)
        let scene = fit(items: [top])
        for (leg, target) in [
            (try box(0.05, 0.05, 0.7), try box(0.05, 0.05, requested)),
            (try cylinder(0.05, 0.7), try cylinder(0.05, requested))
        ] {
            let resized = DesignAssemblyGeometry.resize(item(leg, yaw: 0.4), to: target, fit: scene)
            #expect(abs(try value(resized, .height) - 0.703) <= tolerance)
            #expect(scene.isClear(resized))
        }
    }

    @Test func aSphereAndATiltedBoxAlsoStopAtTheTabletop() throws {
        let scene = fit(items: [item(try box(1, 1, 0.03), 0, 0.5)])
        let ball = DesignAssemblyGeometry.resize(item(try sphere(0.2)), to: try sphere(2), fit: scene)
        #expect(abs(try value(ball, .diameter) - 0.5) <= 2 * tolerance)

        let tilted = item(try box(0.1, 0.1, 0.3))
            .reoriented(to: DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 0, 0, 30)), contactY: 0)
        let grown = DesignAssemblyGeometry.resize(tilted, to: try box(0.1, 0.1, 2), fit: scene)
        // Vertical extent of a box tilted by 30°: h·cos 30° + w·sin 30°.
        let expected = (0.5 - 0.1 * 0.5) / 0.8660254
        #expect(abs(try value(grown, .height) - expected) <= 2 * tolerance)
        #expect(abs(grown.lowestY) < 1e-5)
    }

    @Test func wideningStopsAtAWall() throws {
        // Wall plane at x = 0.5 facing the item; the item grows evenly about its centre.
        let wall = DesignWallPlane(
            center: SIMD3<Float>(0.5, 1, 0),
            normal: SIMD3<Float>(-1, 0, 0),
            tangentU: SIMD3<Float>(0, 0, 1),
            tangentV: SIMD3<Float>(0, 1, 0),
            halfWidth: 1,
            halfHeight: 1
        )
        let scene = fit(walls: [wall])
        let resized = DesignAssemblyGeometry.resize(item(try box(0.4, 0.4, 0.4)), to: try box(3, 0.4, 0.4), fit: scene)
        #expect(abs(try value(resized, .width) - 1) <= 2 * tolerance)
    }

    @Test func growthStopsAtAScannedSurface() throws {
        // A scanned underside at 0.6 m, tested the way the LiDAR checker tests mesh triangles.
        let scanned = DesignAssemblyFit(
            isClear: { item in
                guard let volume = DesignPlacementVolume(item: item).trimmedCollisionVolume() else { return true }
                return !DesignCollisionGeometry.volumeIntersectsTriangle(
                    volume, SIMD3<Float>(-1, 0.6, -1), SIMD3<Float>(1, 0.6, -1), SIMD3<Float>(0, 0.6, 1)
                )
            },
            overlapDepths: { _ in [] }
        )
        let resized = DesignAssemblyGeometry.resize(
            item(try box(0.05, 0.05, 0.5)), to: try box(0.05, 0.05, 0.9), fit: scanned
        )
        #expect(abs(try value(resized, .height) - 0.6) <= tolerance)
    }

    @Test func aBlockedParameterDoesNotHoldBackTheOthers() throws {
        let scene = fit(items: [item(try box(0.6, 0.6, 0.03), 0, 0.703)])
        let resized = DesignAssemblyGeometry.resize(
            item(try box(0.05, 0.05, 0.7)), to: try box(0.08, 0.05, 1), fit: scene
        )
        #expect(try value(resized, .width) == 0.08)
        #expect(abs(try value(resized, .height) - 0.703) <= tolerance)
    }

    // MARK: - Getting unstuck

    @Test func anItemAtContactCanBeMadeSmaller() throws {
        let scene = fit(items: [item(try box(0.6, 0.6, 0.03), 0, 0.703)])
        let atContact = DesignAssemblyGeometry.resize(
            item(try box(0.05, 0.05, 0.7)), to: try box(0.05, 0.05, 1), fit: scene
        )
        let smaller = try box(0.05, 0.05, 0.702)
        #expect(DesignAssemblyGeometry.resize(atContact, to: smaller, fit: scene).shape == smaller)
        // Asking for more again changes nothing visible.
        let again = DesignAssemblyGeometry.resize(atContact, to: try box(0.05, 0.05, 1), fit: scene)
        #expect(abs(try value(again, .height) - value(atContact, .height)) < 0.0001)
    }

    @Test func anOverlappingItemCanShrinkButNotGrow() throws {
        let scene = fit(items: [item(try box(0.6, 0.6, 0.03), 0, 0.68)])
        let overlapping = item(try box(0.05, 0.05, 0.7))
        #expect(!scene.isClear(overlapping))

        let stillOverlapping = try box(0.05, 0.05, 0.69)
        #expect(DesignAssemblyGeometry.resize(overlapping, to: stillOverlapping, fit: scene).shape == stillOverlapping)
        let clear = try box(0.05, 0.05, 0.6)
        #expect(DesignAssemblyGeometry.resize(overlapping, to: clear, fit: scene).shape == clear)
        #expect(DesignAssemblyGeometry.resize(overlapping, to: try box(0.05, 0.05, 0.75), fit: scene) == overlapping)
    }

    @Test func aRingOverlappingAPostCanGrowClearOfIt() throws {
        // Post centred 13 cm out, inside the tube of a 30 cm ring; a wider ring clears it.
        let scene = fit(items: [item(try cylinder(0.02, 0.5), 0.13)])
        let ring = item(try torus(0.30, 0.04))
        #expect(!scene.isClear(ring))
        let wider = try torus(0.60, 0.04)
        #expect(DesignAssemblyGeometry.resize(ring, to: wider, fit: scene).shape == wider)
    }

    // MARK: - Torus

    @Test func aTorusStopsBeforeAPostInsteadOfSkippingPastIt() throws {
        // The post is outside the 30 cm ring but would sit in the hole of the 100 cm one.
        let post = item(try cylinder(0.02, 0.5), 0.25)
        let scene = fit(items: [post])
        let target = try torus(1.0, 0.04)
        #expect(scene.isClear(item(target)))

        let resized = DesignAssemblyGeometry.resize(item(try torus(0.30, 0.04)), to: target, fit: scene)
        let outer = try value(resized, .outerDiameter)
        #expect(scene.isClear(resized))
        // The post's near side is 24 cm out; the collision hulls are slightly coarser than the round shapes.
        #expect(outer > 0.46 && outer < 0.50)
    }

    @Test func aTorusShrinkingAroundAPostStopsAtThePost() throws {
        let scene = fit(items: [item(try cylinder(0.1, 0.5))])
        let resized = DesignAssemblyGeometry.resize(item(try torus(1.0, 0.04)), to: try torus(0.13, 0.04), fit: scene)
        // Hole of 10 cm plus two 4 cm tubes.
        let outer = try value(resized, .outerDiameter)
        #expect(outer > 0.17 && outer < 0.20)
        #expect(try value(resized, .tubeDiameter) == 0.04)
    }
}
