//
//  DesignPyramidShape.swift
//  Meigan
//
//  Right pyramid with a regular 3- or 4-sided base on `y = 0` and the apex above the
//  base centroid. Base Width is the base edge length; the base is centred on its bounding box.
//

import Foundation
import simd

/// Validated pyramid parameters. `baseSides` is 3 (triangular) or 4 (square).
nonisolated struct DesignPyramidDimensions: Equatable, Hashable, Sendable {
    static let defaultSquare = DesignPyramidDimensions(baseSides: 4, baseWidthMeters: 0.25, heightMeters: 0.25)!
    static let defaultTriangular = DesignPyramidDimensions(baseSides: 3, baseWidthMeters: 0.25, heightMeters: 0.25)!

    let baseSides: Int
    let baseWidthMeters: Double
    let heightMeters: Double

    init?(baseSides: Int, baseWidthMeters: Double, heightMeters: Double) {
        guard baseSides == 3 || baseSides == 4,
              DesignShapeKit.isValidLength(baseWidthMeters),
              DesignShapeKit.isValidLength(heightMeters)
        else { return nil }
        self.baseSides = baseSides
        self.baseWidthMeters = baseWidthMeters
        self.heightMeters = heightMeters
    }
}

nonisolated struct DesignPyramidShape: DesignShapeDefinition, Equatable, Hashable, Sendable {
    let dimensions: DesignPyramidDimensions

    var kind: DesignShapeKind { dimensions.baseSides == 3 ? .triangularPyramid : .squarePyramid }

    var parameterSchema: [DesignShapeParameterDescriptor] {
        [
            DesignShapeKit.lengthDescriptor(.width, label: "Base Width"),
            DesignShapeKit.lengthDescriptor(.height)
        ]
    }

    func parameterValue(for id: DesignShapeParameterID) -> Double? {
        switch id {
        case .width:  return dimensions.baseWidthMeters
        case .height: return dimensions.heightMeters
        default:      return nil
        }
    }

    func updatingParameter(id: DesignShapeParameterID, value: Double) -> DesignShape? {
        let d = dimensions
        switch id {
        case .width:
            return DesignPyramidDimensions(baseSides: d.baseSides, baseWidthMeters: value, heightMeters: d.heightMeters).map { .pyramid($0) }
        case .height:
            return DesignPyramidDimensions(baseSides: d.baseSides, baseWidthMeters: d.baseWidthMeters, heightMeters: value).map { .pyramid($0) }
        default:
            return nil
        }
    }

    func compactSummary(unit: DesignInputUnit, locale: Locale) -> String {
        let w = unit.formatForInput(meters: dimensions.baseWidthMeters, locale: locale)
        let h = unit.formatForInput(meters: dimensions.heightMeters, locale: locale)
        return "\(w) × \(h) \(unit.symbol)"
    }

    func accessibilityLabel(formatDistance: (Double) -> String) -> String {
        let name = dimensions.baseSides == 3 ? "Triangular pyramid" : "Square pyramid"
        return "\(name), base width \(formatDistance(dimensions.baseWidthMeters)) by height \(formatDistance(dimensions.heightMeters))"
    }

    private var width: Float { Float(dimensions.baseWidthMeters) }
    private var height: Float { Float(dimensions.heightMeters) }

    var localBounds: DesignLocalBounds {
        let base = Self.baseVertices(sides: dimensions.baseSides, width: width)
        let lo = base.reduce(SIMD3<Float>(repeating: .greatestFiniteMagnitude)) { simd_min($0, $1) }
        let hi = base.reduce(SIMD3<Float>(repeating: -.greatestFiniteMagnitude)) { simd_max($0, $1) }
        return DesignLocalBounds(min: SIMD3<Float>(lo.x, 0, lo.z), max: SIMD3<Float>(hi.x, height, hi.z))
    }

    var boundingDimensions: DesignDimensions { DesignShapeKit.boundingDimensions(of: localBounds) }

    var meshDescriptor: DesignShapeMesh {
        let (vertices, faces) = Self.polyhedron(sides: dimensions.baseSides, width: width, height: height)
        return DesignShapeMeshBuilder.convexPolyhedron(vertices: vertices, faces: faces)
    }

    /// Base loop plus one edge from each base corner to the apex.
    var localEdgeSegments: [DesignEdgeSegment] {
        let (vertices, _) = Self.polyhedron(sides: dimensions.baseSides, width: width, height: height)
        let base = Array(vertices.dropLast())
        let apex = vertices[vertices.count - 1]
        return DesignShapeKit.loopSegments(base) + base.map { DesignEdgeSegment(start: $0, end: apex) }
    }

    /// Base width along the front base edge and height from base centroid to apex.
    var localLabelSegments: [DesignEdgeSegment] {
        let (vertices, _) = Self.polyhedron(sides: dimensions.baseSides, width: width, height: height)
        let apex = vertices[vertices.count - 1]
        let frontZ = localBounds.max.z
        let w = width * 0.5
        return [
            DesignEdgeSegment(start: SIMD3<Float>(-w, 0, frontZ), end: SIMD3<Float>(w, 0, frontZ), lengthMeters: dimensions.baseWidthMeters),
            DesignEdgeSegment(start: SIMD3<Float>(apex.x, 0, apex.z), end: apex, lengthMeters: dimensions.heightMeters)
        ]
    }

    var localSupportPoints: [SIMD3<Float>] { localGeometry.vertices }
    var snapFeatures: DesignSnapFeatures { .empty }

    func footprint(at pose: DesignItemPose) -> DesignXZPolygon {
        let base = Self.baseVertices(sides: dimensions.baseSides, width: width).map { SIMD2<Float>($0.x, $0.z) }
        return DesignShapeKit.footprint(of: self, at: pose, uprightXZ: base, supportPoints: localSupportPoints)
    }

    /// Nothing rests on a pyramid's apex.
    func supportFaces(at pose: DesignItemPose) -> [DesignSupportFace] { [] }

    func collisionVolume(at pose: DesignItemPose) -> DesignCollisionVolume {
        let orientation = DesignOrientation.sanitized(pose.orientation)
        return .convexHull(localGeometry.hull.placed(origin: renderOrigin(at: pose), orientation: orientation))
    }

    // MARK: - Geometry

    /// Base corners in loop order, front (full-width) edge at max Z.
    static func baseVertices(sides: Int, width w: Float) -> [SIMD3<Float>] {
        let half = w * 0.5
        if sides == 3 {
            let depth = w * sqrtf(3) * 0.5
            return [
                SIMD3<Float>(-half, 0, depth * 0.5),
                SIMD3<Float>(half, 0, depth * 0.5),
                SIMD3<Float>(0, 0, -depth * 0.5)
            ]
        }
        return [
            SIMD3<Float>(-half, 0, half),
            SIMD3<Float>(half, 0, half),
            SIMD3<Float>(half, 0, -half),
            SIMD3<Float>(-half, 0, -half)
        ]
    }

    /// Base corners followed by the apex (above the base centroid), with face loops.
    static func polyhedron(sides: Int, width: Float, height: Float) -> (vertices: [SIMD3<Float>], faces: [[Int]]) {
        let base = baseVertices(sides: sides, width: width)
        let centroid = base.reduce(SIMD3<Float>.zero, +) / Float(base.count)
        let n = base.count
        var faces: [[Int]] = [Array((0..<n).reversed())]
        for i in 0..<n { faces.append([i, (i + 1) % n, n]) }
        return (base + [SIMD3<Float>(centroid.x, height, centroid.z)], faces)
    }

    private nonisolated struct LocalGeometry: Sendable {
        let vertices: [SIMD3<Float>]
        let hull: DesignLocalHull
    }

    private static let localGeometryCache = DesignGeometryCache<DesignPyramidDimensions, LocalGeometry>(capacity: 32)

    private var localGeometry: LocalGeometry {
        Self.localGeometryCache.value(for: dimensions) {
            let (vertices, faces) = Self.polyhedron(sides: dimensions.baseSides, width: width, height: height)
            return LocalGeometry(vertices: vertices, hull: DesignShapeKit.hull(vertices: vertices, faces: faces))
        }
    }
}
