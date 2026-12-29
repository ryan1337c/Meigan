//
//  DesignTriangularPrismShape.swift
//  Meigan
//
//  Tent-style triangular prism in base-center local space: an isosceles triangle
//  (Width along X, Height along Y, ridge on top) extruded along Z by Length.
//

import Foundation
import simd

/// Validated triangular prism extents in metres.
nonisolated struct DesignTriangularPrismDimensions: Equatable, Hashable, Sendable {
    static let defaultDimensions = DesignTriangularPrismDimensions(
        widthMeters: 0.30,
        heightMeters: 0.20,
        lengthMeters: 0.40
    )!

    let widthMeters: Double
    let heightMeters: Double
    let lengthMeters: Double

    init?(widthMeters: Double, heightMeters: Double, lengthMeters: Double) {
        guard DesignShapeKit.isValidLength(widthMeters),
              DesignShapeKit.isValidLength(heightMeters),
              DesignShapeKit.isValidLength(lengthMeters)
        else { return nil }
        self.widthMeters = widthMeters
        self.heightMeters = heightMeters
        self.lengthMeters = lengthMeters
    }
}

nonisolated struct DesignTriangularPrismShape: DesignShapeDefinition, Equatable, Hashable, Sendable {
    /// Face loops over `vertices` (back triangle 0-2, front triangle 3-5).
    static let faces: [[Int]] = [[0, 2, 1], [3, 4, 5], [0, 1, 4, 3], [1, 2, 5, 4], [2, 0, 3, 5]]
    static let edges: [(Int, Int)] = [(0, 1), (1, 2), (2, 0), (3, 4), (4, 5), (5, 3), (0, 3), (1, 4), (2, 5)]

    let dimensions: DesignTriangularPrismDimensions

    var kind: DesignShapeKind { .triangularPrism }

    var parameterSchema: [DesignShapeParameterDescriptor] {
        [
            DesignShapeKit.lengthDescriptor(.width),
            DesignShapeKit.lengthDescriptor(.height),
            DesignShapeKit.lengthDescriptor(.depth, label: "Length")
        ]
    }

    func parameterValue(for id: DesignShapeParameterID) -> Double? {
        switch id {
        case .width:  return dimensions.widthMeters
        case .height: return dimensions.heightMeters
        case .depth:  return dimensions.lengthMeters
        default:      return nil
        }
    }

    func updatingParameter(id: DesignShapeParameterID, value: Double) -> DesignShape? {
        let d = dimensions
        let updated: DesignTriangularPrismDimensions?
        switch id {
        case .width:  updated = .init(widthMeters: value, heightMeters: d.heightMeters, lengthMeters: d.lengthMeters)
        case .height: updated = .init(widthMeters: d.widthMeters, heightMeters: value, lengthMeters: d.lengthMeters)
        case .depth:  updated = .init(widthMeters: d.widthMeters, heightMeters: d.heightMeters, lengthMeters: value)
        default:      updated = nil
        }
        return updated.map { .triangularPrism($0) }
    }

    func parameterStretching(_ axis: DesignLocalAxis) -> DesignShapeParameterID? {
        switch axis {
        case .x: return .width
        case .y: return .height
        case .z: return .depth
        }
    }

    func compactSummary(unit: DesignInputUnit, locale: Locale) -> String {
        let w = unit.formatForInput(meters: dimensions.widthMeters, locale: locale)
        let h = unit.formatForInput(meters: dimensions.heightMeters, locale: locale)
        let l = unit.formatForInput(meters: dimensions.lengthMeters, locale: locale)
        return "\(w) × \(h) × \(l) \(unit.symbol)"
    }

    func accessibilityLabel(formatDistance: (Double) -> String) -> String {
        let w = formatDistance(dimensions.widthMeters)
        let h = formatDistance(dimensions.heightMeters)
        let l = formatDistance(dimensions.lengthMeters)
        return "Triangular prism, width \(w) by height \(h) by length \(l)"
    }

    private var halfWidth: Float { Float(dimensions.widthMeters * 0.5) }
    private var height: Float { Float(dimensions.heightMeters) }
    private var halfLength: Float { Float(dimensions.lengthMeters * 0.5) }

    var localBounds: DesignLocalBounds {
        DesignLocalBounds(
            min: SIMD3<Float>(-halfWidth, 0, -halfLength),
            max: SIMD3<Float>(halfWidth, height, halfLength)
        )
    }

    var boundingDimensions: DesignDimensions { DesignShapeKit.boundingDimensions(of: localBounds) }

    /// Back triangle (z = -L/2) then front triangle (z = +L/2): left foot, right foot, ridge.
    var vertices: [SIMD3<Float>] {
        let w = halfWidth, h = height, l = halfLength
        return [
            SIMD3<Float>(-w, 0, -l), SIMD3<Float>(w, 0, -l), SIMD3<Float>(0, h, -l),
            SIMD3<Float>(-w, 0, l), SIMD3<Float>(w, 0, l), SIMD3<Float>(0, h, l)
        ]
    }

    var meshDescriptor: DesignShapeMesh {
        DesignShapeMeshBuilder.convexPolyhedron(vertices: vertices, faces: Self.faces)
    }

    var localEdgeSegments: [DesignEdgeSegment] {
        let v = vertices
        return Self.edges.map { DesignEdgeSegment(start: v[$0.0], end: v[$0.1]) }
    }

    /// Width along the front base edge, height up the front face, length along the right foot.
    var localLabelSegments: [DesignEdgeSegment] {
        let w = halfWidth, h = height, l = halfLength
        return [
            DesignEdgeSegment(start: SIMD3<Float>(-w, 0, l), end: SIMD3<Float>(w, 0, l), lengthMeters: dimensions.widthMeters),
            DesignEdgeSegment(start: SIMD3<Float>(0, 0, l), end: SIMD3<Float>(0, h, l), lengthMeters: dimensions.heightMeters),
            DesignEdgeSegment(start: SIMD3<Float>(w, 0, -l), end: SIMD3<Float>(w, 0, l), lengthMeters: dimensions.lengthMeters)
        ]
    }

    var localSupportPoints: [SIMD3<Float>] { vertices }
    var snapFeatures: DesignSnapFeatures { .empty }

    func footprint(at pose: DesignItemPose) -> DesignXZPolygon {
        let w = halfWidth, l = halfLength
        let base: [SIMD2<Float>] = [SIMD2(w, l), SIMD2(w, -l), SIMD2(-w, -l), SIMD2(-w, l)]
        return DesignShapeKit.footprint(of: self, at: pose, uprightXZ: base, supportPoints: vertices)
    }

    /// The ridge is a line, so nothing rests on a triangular prism.
    func supportFaces(at pose: DesignItemPose) -> [DesignSupportFace] { [] }

    func collisionVolume(at pose: DesignItemPose) -> DesignCollisionVolume {
        let orientation = DesignOrientation.sanitized(pose.orientation)
        return .convexHull(localHull.placed(origin: renderOrigin(at: pose), orientation: orientation))
    }

    private static let hullCache = DesignGeometryCache<DesignTriangularPrismDimensions, DesignLocalHull>(capacity: 32)

    private var localHull: DesignLocalHull {
        Self.hullCache.value(for: dimensions) { DesignShapeKit.hull(vertices: vertices, faces: Self.faces) }
    }
}
