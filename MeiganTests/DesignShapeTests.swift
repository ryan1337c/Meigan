import Foundation
import Testing
import simd
@testable import Meigan

struct DesignShapeTests {
    private func sampleDimensions() throws -> DesignDimensions {
        try #require(DesignDimensions(widthMeters: 1.2, depthMeters: 0.6, heightMeters: 0.8))
    }

    @Test func boxParameterSchemaDescribesWidthDepthHeightInMeters() throws {
        let shape = DesignShape.box(try sampleDimensions())
        let schema = shape.parameterSchema

        #expect(schema.count == 3)
        #expect(schema.map(\.id) == ["width", "depth", "height"])
        #expect(schema.map(\.label) == ["Width", "Depth", "Height"])
        for param in schema {
            #expect(param.unit == .length)
            #expect(param.min == DesignDimensions.minMeters)
            #expect(param.max == DesignDimensions.maxMeters)
        }
    }

    @Test func boxLocalBoundsUseBaseCenterOrigin() throws {
        let dims = try sampleDimensions()
        let shape = DesignShape.box(dims)
        let bounds = shape.localBounds

        #expect(simd_distance(bounds.min, SIMD3<Float>(-0.6, 0, -0.3)) < 1e-5)
        #expect(simd_distance(bounds.max, SIMD3<Float>(0.6, 0.8, 0.3)) < 1e-5)
        #expect(simd_distance(bounds.center, SIMD3<Float>(0, 0.4, 0)) < 1e-5)
        #expect(simd_distance(bounds.halfExtents, SIMD3<Float>(0.6, 0.4, 0.3)) < 1e-5)
        #expect(simd_distance(bounds.extents, SIMD3<Float>(1.2, 0.8, 0.6)) < 1e-5)
        #expect(shape.boundingDimensions == dims)
    }

    @Test func boxMeshAndEdgeSegmentsDescribeUnitBoxAndTwelveEdges() throws {
        let shape = DesignShape.box(try sampleDimensions())

        #expect(shape.meshDescriptor == .unitBox)

        let edges = shape.localEdgeSegments
        #expect(edges.count == 12)
        let lengths = edges.map { simd_distance($0.start, $0.end) }.sorted()
        let expected: [Float] = [0.6, 0.6, 0.6, 0.6, 0.8, 0.8, 0.8, 0.8, 1.2, 1.2, 1.2, 1.2]
        for (actual, target) in zip(lengths, expected) {
            #expect(abs(actual - target) < 1e-5)
        }
    }

    @Test func boxLabelSegmentsMatchCanonicalWidthDepthHeightEdges() throws {
        let shape = DesignShape.box(try sampleDimensions())
        let labels = shape.localLabelSegments

        #expect(labels.count == 3)
        // Width: front-bottom (-w/2, 0, +d/2) -> (+w/2, 0, +d/2)
        #expect(simd_distance(labels[0].start, SIMD3<Float>(-0.6, 0, 0.3)) < 1e-5)
        #expect(simd_distance(labels[0].end, SIMD3<Float>(0.6, 0, 0.3)) < 1e-5)
        #expect(abs(labels[0].lengthMeters - 1.2) < 1e-6)
        // Depth: right-bottom (+w/2, 0, +d/2) -> (+w/2, 0, -d/2)
        #expect(simd_distance(labels[1].start, SIMD3<Float>(0.6, 0, 0.3)) < 1e-5)
        #expect(simd_distance(labels[1].end, SIMD3<Float>(0.6, 0, -0.3)) < 1e-5)
        #expect(abs(labels[1].lengthMeters - 0.6) < 1e-6)
        // Height: front-right vertical (+w/2, 0, +d/2) -> (+w/2, h, +d/2)
        #expect(simd_distance(labels[2].start, SIMD3<Float>(0.6, 0, 0.3)) < 1e-5)
        #expect(simd_distance(labels[2].end, SIMD3<Float>(0.6, 0.8, 0.3)) < 1e-5)
        #expect(abs(labels[2].lengthMeters - 0.8) < 1e-6)
    }

    @Test func boxSupportPointsAndVerticalHalfExtentMatchOBB() throws {
        let dims = try sampleDimensions()
        let shape = DesignShape.box(dims)

        #expect(shape.localSupportPoints.count == 8)

        let upright = DesignOrientation.upright(yaw: 0.7)
        #expect(abs(shape.verticalHalfExtent(rotatedBy: upright) - 0.4) < 1e-5)

        // Pitched 45° around X: vertical half-extent = (h/2)*cos(45°) + (d/2)*sin(45°) = 0.7 * sqrt(2)/2
        let pitched = simd_quatf(angle: .pi / 4, axis: SIMD3<Float>(1, 0, 0))
        let expectedHalfY: Float = (0.4 + 0.3) * (Float(2).squareRoot() / 2)
        #expect(abs(shape.verticalHalfExtent(rotatedBy: pitched) - expectedHalfY) < 1e-5)
    }

    @Test func boxCollisionFootprintSupportFacesAndSnapStub() throws {
        let dims = try sampleDimensions()
        let shape = DesignShape.box(dims)
        let pose = DesignItemPose(basePosition: SIMD3<Float>(1, 0.5, -2), yaw: 0)

        let footprint = shape.footprint(at: pose)
        #expect(footprint.vertices.count == 4)
        #expect(abs(footprint.area - 0.72) < 1e-4)

        let faces = shape.supportFaces(at: pose)
        #expect(faces.count == 1)
        #expect(abs(faces[0].heightY - 1.3) < 1e-5)

        if case .orientedBox(let obb) = shape.collisionVolume(at: pose) {
            #expect(simd_distance(obb.center, SIMD3<Float>(1, 0.9, -2)) < 1e-5)
            #expect(simd_distance(obb.halfExtents, SIMD3<Float>(0.6, 0.4, 0.3)) < 1e-5)
        } else {
            Issue.record("Expected box collision volume to use .orientedBox fast path")
        }

        #expect(shape.snapFeatures == .empty)
    }
}
