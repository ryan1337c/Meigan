//
//  DesignSphereShape.swift
//  Meigan
//
//  Sphere implementation of `DesignShapeDefinition` in base-center local space
//  (centre at (0, r, 0), Diameter = X/Y/Z extent).
//

import Foundation
import simd

/// Validated sphere diameter in metres.
nonisolated struct DesignSphereDimensions: Equatable, Hashable, Sendable {
    static let defaultDimensions = DesignSphereDimensions(diameterMeters: 0.25)!

    let diameterMeters: Double

    init?(diameterMeters: Double) {
        guard DesignShapeKit.isValidLength(diameterMeters) else { return nil }
        self.diameterMeters = diameterMeters
    }
}

nonisolated struct DesignSphereShape: DesignShapeDefinition, Equatable, Hashable, Sendable {
    /// Hull longitudes; with latitude rings at -45°, 0° and +45° plus both poles the inscribed
    /// hull has 38 vertices, 24 unique face normals and 30 unique edge directions.
    static let hullLongitudes: Int = 12
    static let hullLatitudesDegrees: [Float] = [45, 0, -45]
    /// Fibonacci-sphere samples used to find the lowest point of a tilted sphere (≤ ~2% of the radius).
    static let supportSampleCount: Int = 96
    static let footprintSegments: Int = 16
    static let renderSegments: Int = 48

    let dimensions: DesignSphereDimensions

    var kind: DesignShapeKind { .sphere }
    var hasCurvedWall: Bool { true }

    var parameterSchema: [DesignShapeParameterDescriptor] {
        [DesignShapeKit.lengthDescriptor(.diameter)]
    }

    func parameterValue(for id: DesignShapeParameterID) -> Double? {
        id == .diameter ? dimensions.diameterMeters : nil
    }

    func updatingParameter(id: DesignShapeParameterID, value: Double) -> DesignShape? {
        guard id == .diameter else { return nil }
        return DesignSphereDimensions(diameterMeters: value).map { .sphere($0) }
    }

    func compactSummary(unit: DesignInputUnit, locale: Locale) -> String {
        "Ø \(unit.formatForInput(meters: dimensions.diameterMeters, locale: locale)) \(unit.symbol)"
    }

    func accessibilityLabel(formatDistance: (Double) -> String) -> String {
        "Sphere, diameter \(formatDistance(dimensions.diameterMeters))"
    }

    private var radius: Float { Float(dimensions.diameterMeters * 0.5) }

    var localBounds: DesignLocalBounds {
        let r = radius
        return DesignLocalBounds(min: SIMD3<Float>(-r, 0, -r), max: SIMD3<Float>(r, 2 * r, r))
    }

    var boundingDimensions: DesignDimensions { DesignShapeKit.boundingDimensions(of: localBounds) }

    var meshDescriptor: DesignShapeMesh {
        DesignShapeMeshBuilder.sphere(radius: radius, segments: Self.renderSegments, rings: Self.renderSegments / 2)
    }

    /// Equator ring only (merged curved-edge mesh in the renderer).
    var localEdgeSegments: [DesignEdgeSegment] { localGeometry.edgeSegments }

    /// One diameter label across the top of the sphere.
    var localLabelSegments: [DesignEdgeSegment] {
        let r = radius
        return [DesignEdgeSegment(
            start: SIMD3<Float>(-r, 2 * r, 0),
            end: SIMD3<Float>(r, 2 * r, 0),
            lengthMeters: dimensions.diameterMeters
        )]
    }

    var localSupportPoints: [SIMD3<Float>] { localGeometry.supportPoints }
    var snapFeatures: DesignSnapFeatures { .empty }

    func footprint(at pose: DesignItemPose) -> DesignXZPolygon {
        DesignShapeKit.footprint(
            of: self,
            at: pose,
            uprightXZ: localGeometry.equatorXZ,
            supportPoints: localGeometry.supportPoints
        )
    }

    /// Nothing rests on a sphere: it has no flat upward face.
    func supportFaces(at pose: DesignItemPose) -> [DesignSupportFace] { [] }

    func collisionVolume(at pose: DesignItemPose) -> DesignCollisionVolume {
        let orientation = DesignOrientation.sanitized(pose.orientation)
        return .convexHull(localGeometry.hull.placed(origin: renderOrigin(at: pose), orientation: orientation))
    }

    // MARK: - Cached local geometry

    private nonisolated struct LocalGeometry: Sendable {
        let hull: DesignLocalHull
        let supportPoints: [SIMD3<Float>]
        let equatorXZ: [SIMD2<Float>]
        let edgeSegments: [DesignEdgeSegment]
    }

    private static let localGeometryCache = DesignGeometryCache<DesignSphereDimensions, LocalGeometry>(capacity: 32)

    private var localGeometry: LocalGeometry {
        Self.localGeometryCache.value(for: dimensions) { Self.makeLocalGeometry(radius: radius) }
    }

    static func hullVertices(radius r: Float) -> (vertices: [SIMD3<Float>], faces: [[Int]]) {
        let n = hullLongitudes
        var vertices: [SIMD3<Float>] = [SIMD3<Float>(0, 2 * r, 0)]
        for degrees in hullLatitudesDegrees {
            let lat = degrees * .pi / 180
            vertices += DesignShapeKit.ring(radius: r * cosf(lat), y: r + r * sinf(lat), count: n)
        }
        vertices.append(SIMD3<Float>(0, 0, 0))
        let bottom = vertices.count - 1
        let rings = hullLatitudesDegrees.count
        func at(_ ring: Int, _ i: Int) -> Int { 1 + ring * n + i % n }

        var faces: [[Int]] = []
        for i in 0..<n {
            faces.append([0, at(0, i), at(0, i + 1)])
            faces.append([bottom, at(rings - 1, i + 1), at(rings - 1, i)])
            for ring in 0..<(rings - 1) {
                faces.append([at(ring, i), at(ring + 1, i), at(ring + 1, i + 1), at(ring, i + 1)])
            }
        }
        return (vertices, faces)
    }

    private static func makeLocalGeometry(radius r: Float) -> LocalGeometry {
        let hullData = hullVertices(radius: r)
        let center = SIMD3<Float>(0, r, 0)
        return LocalGeometry(
            hull: DesignShapeKit.hull(vertices: hullData.vertices, faces: hullData.faces),
            supportPoints: fibonacciPoints(count: supportSampleCount).map { center + $0 * r },
            equatorXZ: DesignShapeKit.ring(radius: r, y: 0, count: footprintSegments).map { SIMD2<Float>($0.x, $0.z) },
            edgeSegments: DesignShapeKit.loopSegments(DesignShapeKit.ring(radius: r, y: r, count: renderSegments))
        )
    }

    /// Near-uniform unit directions including both poles.
    private static func fibonacciPoints(count: Int) -> [SIMD3<Float>] {
        let golden = Float.pi * (3 - sqrtf(5))
        return (0..<count).map { i in
            let y = 1 - 2 * Float(i) / Float(count - 1)
            let ring = sqrtf(max(0, 1 - y * y))
            let theta = golden * Float(i)
            return SIMD3<Float>(ring * cosf(theta), y, ring * sinf(theta))
        }
    }
}
