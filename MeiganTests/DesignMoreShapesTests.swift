//
//  DesignMoreShapesTests.swift
//  MeiganTests
//
//  Sphere, cone, square/triangular pyramid, triangular prism and torus: catalog and draft
//  defaults, parameter validation, bounds, lean collision hulls, mesh winding, stacking
//  rules, and the torus hole staying open for collision.
//

import Foundation
import Testing
import simd
@testable import Meigan

struct DesignMoreShapesTests {
    private let identity = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
    private let locale = Locale(identifier: "en_US")
    private let newKinds: [DesignShapeKind] = [
        .sphere, .cone, .squarePyramid, .triangularPyramid, .triangularPrism, .torus
    ]

    private func pose(_ base: SIMD3<Float> = .zero, _ orientation: simd_quatf? = nil) -> DesignItemPose {
        DesignItemPose(basePosition: base, orientation: orientation ?? identity)
    }

    private func defaultShape(_ kind: DesignShapeKind) -> DesignShape {
        DesignShapeCatalog.entry(for: kind).defaultShape
    }

    // MARK: - Catalog and drafts

    @Test func catalogListsEveryKindOnceWithMatchingDefault() {
        #expect(DesignShapeCatalog.entries.map(\.kind) == DesignShapeKind.allCases)
        for kind in DesignShapeKind.allCases {
            #expect(defaultShape(kind).kind == kind)
        }
        #expect(DesignShapeCatalog.entry(for: .box).displayName == "Cuboid")
        #expect(DesignShapeCatalog.entry(for: .box).accessibilityLabel == "Cuboid shape")
    }

    @Test func draftDefaultsValidateBackToTheCatalogShapeForEveryKind() throws {
        for kind in DesignShapeKind.allCases {
            let draft = DesignDimensionDraft.populatedWithCatalogDefaults(
                shapeKind: kind,
                unit: .centimeters,
                locale: locale
            )
            let shape = try #require(draft.validatedShape(locale: locale), "kind \(kind)")
            #expect(shape.kind == kind)
            for descriptor in shape.parameterSchema {
                let expected = try #require(defaultShape(kind).parameterValue(for: descriptor.id))
                let actual = try #require(shape.parameterValue(for: descriptor.id))
                #expect(abs(actual - expected) < 1e-6, "\(kind) \(descriptor.id)")
            }
        }
    }

    @Test func eachKindKeepsItsOwnDraft() {
        var state = DesignModeState()
        state.selectShapeKind(.torus, locale: locale)
        #expect(state.draft.shapeKind == .torus)
        #expect(state.draft.parameterSchema.map(\.id) == [.outerDiameter, .tubeDiameter])
        state.selectShapeKind(.triangularPyramid, locale: locale)
        #expect(state.draft.shapeKind == .triangularPyramid)
        #expect(state.draft.parameterSchema.map(\.label) == ["Base Width", "Height"])
        state.selectShapeKind(.triangularPrism, locale: locale)
        #expect(state.draft.parameterSchema.map(\.label) == ["Width", "Height", "Length"])
    }

    // MARK: - Validation

    @Test func torusRejectsClosedHoleAndClampsTubeWhenOuterShrinks() throws {
        #expect(DesignTorusDimensions(outerDiameterMeters: 0.30, tubeDiameterMeters: 0.15) == nil)
        #expect(DesignTorusDimensions(outerDiameterMeters: 0.30, tubeDiameterMeters: 0.145) != nil)

        let torus = defaultShape(.torus)
        let shrunk = try #require(torus.updatingParameter(id: .outerDiameter, value: 0.10))
        let tube = try #require(shrunk.parameterValue(for: .tubeDiameter))
        #expect(abs(tube - 0.045) < 1e-9)
        #expect(torus.updatingParameter(id: .outerDiameter, value: 0.02) == nil)
        #expect(torus.updatingParameter(id: .tubeDiameter, value: 0.2) == nil)
    }

    @Test func pyramidOnlyAcceptsThreeOrFourSidesAndKindFollowsSides() {
        #expect(DesignPyramidDimensions(baseSides: 2, baseWidthMeters: 0.2, heightMeters: 0.2) == nil)
        #expect(DesignPyramidDimensions(baseSides: 5, baseWidthMeters: 0.2, heightMeters: 0.2) == nil)
        #expect(DesignShape.pyramid(.defaultSquare).kind == .squarePyramid)
        #expect(DesignShape.pyramid(.defaultTriangular).kind == .triangularPyramid)
    }

    @Test func lengthsOutsideTheSharedRangeAreRejected() {
        #expect(DesignSphereDimensions(diameterMeters: 0.005) == nil)
        #expect(DesignSphereDimensions(diameterMeters: 10.5) == nil)
        #expect(DesignConeDimensions(diameterMeters: 0.2, heightMeters: .nan) == nil)
        #expect(DesignTriangularPrismDimensions(widthMeters: 0.2, heightMeters: 0.2, lengthMeters: 0) == nil)
    }

    // MARK: - Bounds

    @Test func boundsMatchParametersAndRestOnTheBase() throws {
        func extents(_ kind: DesignShapeKind) -> SIMD3<Float> { defaultShape(kind).localBounds.extents }
        func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool { simd_distance(a, b) < 1e-5 }

        #expect(close(extents(.sphere), SIMD3<Float>(repeating: 0.25)))
        #expect(close(extents(.cone), SIMD3<Float>(0.25, 0.30, 0.25)))
        #expect(close(extents(.squarePyramid), SIMD3<Float>(0.25, 0.25, 0.25)))
        #expect(close(extents(.triangularPyramid), SIMD3<Float>(0.25, 0.25, 0.25 * sqrtf(3) / 2)))
        #expect(close(extents(.triangularPrism), SIMD3<Float>(0.30, 0.20, 0.40)))
        #expect(close(extents(.torus), SIMD3<Float>(0.30, 0.08, 0.30)))

        for kind in newKinds {
            let bounds = defaultShape(kind).localBounds
            #expect(abs(bounds.min.y) < 1e-6)
            #expect(abs(bounds.center.x) < 1e-6 && abs(bounds.center.z) < 1e-6, "\(kind) is centred")
        }

        // A 1 cm triangular pyramid is 0.87 cm deep; bounding dimensions clamp instead of crashing.
        let tiny = try #require(DesignPyramidDimensions(baseSides: 3, baseWidthMeters: 0.01, heightMeters: 0.01))
        #expect(DesignShape.pyramid(tiny).boundingDimensions.depthMeters >= DesignDimensions.minMeters)
    }

    // MARK: - Collision hulls

    @Test func hullsStayLean() throws {
        func hull(_ kind: DesignShapeKind) throws -> DesignConvexHull {
            guard case .convexHull(let hull) = defaultShape(kind).collisionVolume(at: pose()) else {
                throw HullError.unexpectedVolume
            }
            return hull
        }
        let sphere = try hull(.sphere)
        #expect(sphere.vertices.count == 38)
        #expect(sphere.local.faceNormals.count <= 24)
        #expect(sphere.local.edgeDirections.count <= 30)
        #expect(try hull(.cone).vertices.count == 17)
        #expect(try hull(.squarePyramid).vertices.count == 5)
        #expect(try hull(.triangularPyramid).vertices.count == 4)
        #expect(try hull(.triangularPrism).vertices.count == 6)

        guard case .compoundHulls(let parts) = defaultShape(.torus).collisionVolume(at: pose()) else {
            Issue.record("Expected torus collision volume to be .compoundHulls")
            return
        }
        #expect(parts.count == 12)
        #expect(parts.allSatisfy { $0.vertices.count == 16 })
    }

    @Test func torusHoleIsClearButTheRingCollides() throws {
        let torus = defaultShape(.torus).collisionVolume(at: pose())
        let cube = try #require(DesignDimensions(widthMeters: 0.05, depthMeters: 0.05, heightMeters: 0.05))
        let inHole = DesignShape.box(cube).collisionVolume(at: pose())
        let onRing = DesignShape.box(cube).collisionVolume(at: pose(SIMD3<Float>(0.11, 0, 0)))
        #expect(!DesignCollisionGeometry.volumesOverlap(torus, inHole))
        #expect(!DesignCollisionGeometry.volumesOverlap(inHole, torus))
        #expect(DesignCollisionGeometry.volumesOverlap(torus, onRing))
        #expect(DesignCollisionGeometry.volumeOverlapDepth(torus, onRing) > 0)
        #expect(DesignCollisionGeometry.volumeOverlapDepth(torus, inHole) == 0)
    }

    @Test func compoundHullsTranslateInsetAndBoundTogether() {
        let torus = defaultShape(.torus).collisionVolume(at: pose())
        let shift = SIMD3<Float>(1, 2, 3)
        let moved = torus.translated(by: shift)
        #expect(simd_distance(moved.worldAABB.min, torus.worldAABB.min + shift) < 1e-5)
        #expect(simd_distance(moved.worldAABB.max, torus.worldAABB.max + shift) < 1e-5)
        #expect(torus.convexParts.count == 12)
        #expect(torus.inset(by: 0.005).convexParts.count == 12)
        let interval = torus.projectedInterval(onto: SIMD3<Float>(1, 0, 0))
        #expect(interval.max <= 0.15 + 1e-5 && interval.max > 0.14)
    }

    // MARK: - Stacking and resting

    @Test func newShapesOfferNoSupportFaces() {
        for kind in newKinds {
            #expect(defaultShape(kind).supportFaces(at: pose()).isEmpty, "\(kind)")
        }
    }

    @Test func tiltedSphereStillRestsOnItsSurface() {
        let shape = defaultShape(.sphere)
        let tilt = simd_quatf(angle: 0.7, axis: simd_normalize(SIMD3<Float>(1, 0, 0.4)))
        #expect(abs(shape.verticalHalfExtent(rotatedBy: tilt) - 0.125) < 0.125 * 0.03)
    }

    @Test func uprightFootprintsHavePositiveArea() {
        for kind in newKinds {
            let footprint = defaultShape(kind).footprint(at: pose(SIMD3<Float>(0.3, 0, -0.2)))
            #expect(DesignShapeKit.signedArea(footprint.vertices) > 0, "\(kind)")
        }
    }

    // MARK: - Meshes

    @Test func meshesAreClosedOutwardAndCloseToTheirVolume() throws {
        let r: Float = 0.125
        let expected: [DesignShapeKind: Float] = [
            .sphere: 4 / 3 * .pi * r * r * r,
            .cone: .pi * r * r * 0.30 / 3,
            .squarePyramid: 0.25 * 0.25 * 0.25 / 3,
            .triangularPyramid: (sqrtf(3) / 4 * 0.25 * 0.25) * 0.25 / 3,
            .triangularPrism: 0.5 * 0.30 * 0.20 * 0.40,
            .torus: 2 * .pi * .pi * 0.11 * 0.04 * 0.04
        ]
        for kind in newKinds {
            guard case .indexedTriangles(let positions, let indices) = defaultShape(kind).meshDescriptor else {
                Issue.record("\(kind) should use an indexed mesh")
                continue
            }
            #expect(indices.count % 3 == 0)
            var volume: Float = 0
            for t in stride(from: 0, to: indices.count, by: 3) {
                let a = positions[Int(indices[t])]
                let b = positions[Int(indices[t + 1])]
                let c = positions[Int(indices[t + 2])]
                volume += simd_dot(a, simd_cross(b, c)) / 6
            }
            let target = try #require(expected[kind])
            #expect(volume > 0, "\(kind) winding is outward")
            #expect(abs(volume - target) / target < 0.04, "\(kind) volume \(volume) vs \(target)")
        }
    }

    private enum HullError: Error { case unexpectedVolume }
}
