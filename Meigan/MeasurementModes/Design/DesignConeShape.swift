//
//  DesignConeShape.swift
//  Meigan
//
//  Right circular cone in base-center local space: base circle on `y = 0`
//  (Base Diameter = X/Z extent), apex at `(0, height, 0)`.
//

import Foundation
import simd

/// Validated cone extents in metres.
nonisolated struct DesignConeDimensions: Equatable, Hashable, Sendable {
    static let defaultDimensions = DesignConeDimensions(diameterMeters: 0.25, heightMeters: 0.30)!

    let diameterMeters: Double
    let heightMeters: Double

    init?(diameterMeters: Double, heightMeters: Double) {
        guard DesignShapeKit.isValidLength(diameterMeters),
              DesignShapeKit.isValidLength(heightMeters)
        else { return nil }
        self.diameterMeters = diameterMeters
        self.heightMeters = heightMeters
    }
}

nonisolated struct DesignConeShape: DesignShapeDefinition, Equatable, Hashable, Sendable {
    /// Base-rim sides of the convex collision hull (16 rim vertices + apex).
    static let hullSegments: Int = 16
    static let renderSegments: Int = 48

    let dimensions: DesignConeDimensions

    var kind: DesignShapeKind { .cone }
    var hasCurvedWall: Bool { true }

    var parameterSchema: [DesignShapeParameterDescriptor] {
        [
            DesignShapeKit.lengthDescriptor(.diameter, label: "Base Diameter"),
            DesignShapeKit.lengthDescriptor(.height)
        ]
    }

    func parameterValue(for id: DesignShapeParameterID) -> Double? {
        switch id {
        case .diameter: return dimensions.diameterMeters
        case .height:   return dimensions.heightMeters
        default:        return nil
        }
    }

    func updatingParameter(id: DesignShapeParameterID, value: Double) -> DesignShape? {
        switch id {
        case .diameter:
            return DesignConeDimensions(diameterMeters: value, heightMeters: dimensions.heightMeters).map { .cone($0) }
        case .height:
            return DesignConeDimensions(diameterMeters: dimensions.diameterMeters, heightMeters: value).map { .cone($0) }
        default:
            return nil
        }
    }

    func compactSummary(unit: DesignInputUnit, locale: Locale) -> String {
        let d = unit.formatForInput(meters: dimensions.diameterMeters, locale: locale)
        let h = unit.formatForInput(meters: dimensions.heightMeters, locale: locale)
        return "Ø \(d) × \(h) \(unit.symbol)"
    }

    func accessibilityLabel(formatDistance: (Double) -> String) -> String {
        "Cone, base diameter \(formatDistance(dimensions.diameterMeters)) by height \(formatDistance(dimensions.heightMeters))"
    }

    private var radius: Float { Float(dimensions.diameterMeters * 0.5) }
    private var height: Float { Float(dimensions.heightMeters) }

    var localBounds: DesignLocalBounds {
        let r = radius
        return DesignLocalBounds(min: SIMD3<Float>(-r, 0, -r), max: SIMD3<Float>(r, height, r))
    }

    var boundingDimensions: DesignDimensions { DesignShapeKit.boundingDimensions(of: localBounds) }

    var meshDescriptor: DesignShapeMesh {
        DesignShapeMeshBuilder.cone(radius: radius, height: height, segments: Self.renderSegments)
    }

    /// Base rim only; the slanted wall has no real edges.
    var localEdgeSegments: [DesignEdgeSegment] { localGeometry.edgeSegments }

    /// Base diameter across the base and height along the axis.
    var localLabelSegments: [DesignEdgeSegment] {
        let r = radius
        return [
            DesignEdgeSegment(start: SIMD3<Float>(-r, 0, 0), end: SIMD3<Float>(r, 0, 0), lengthMeters: dimensions.diameterMeters),
            DesignEdgeSegment(start: .zero, end: SIMD3<Float>(0, height, 0), lengthMeters: dimensions.heightMeters)
        ]
    }

    /// Hull rim vertices plus the apex.
    var localSupportPoints: [SIMD3<Float>] { localGeometry.hull.vertices }
    var snapFeatures: DesignSnapFeatures { .empty }

    func footprint(at pose: DesignItemPose) -> DesignXZPolygon {
        DesignShapeKit.footprint(of: self, at: pose, uprightXZ: localGeometry.baseRimXZ, supportPoints: localSupportPoints)
    }

    /// Nothing rests on a cone's apex.
    func supportFaces(at pose: DesignItemPose) -> [DesignSupportFace] { [] }

    func collisionVolume(at pose: DesignItemPose) -> DesignCollisionVolume {
        let orientation = DesignOrientation.sanitized(pose.orientation)
        return .convexHull(localGeometry.hull.placed(origin: renderOrigin(at: pose), orientation: orientation))
    }

    // MARK: - Cached local geometry

    private nonisolated struct LocalGeometry: Sendable {
        let hull: DesignLocalHull
        let baseRimXZ: [SIMD2<Float>]
        let edgeSegments: [DesignEdgeSegment]
    }

    private static let localGeometryCache = DesignGeometryCache<DesignConeDimensions, LocalGeometry>(capacity: 32)

    private var localGeometry: LocalGeometry {
        Self.localGeometryCache.value(for: dimensions) { Self.makeLocalGeometry(radius: radius, height: height) }
    }

    private static func makeLocalGeometry(radius r: Float, height h: Float) -> LocalGeometry {
        let n = hullSegments
        let rim = DesignShapeKit.ring(radius: r, y: 0, count: n)
        let vertices = rim + [SIMD3<Float>(0, h, 0)]
        var faces: [[Int]] = [Array((0..<n).reversed())]
        for i in 0..<n { faces.append([i, n, (i + 1) % n]) }
        return LocalGeometry(
            hull: DesignShapeKit.hull(vertices: vertices, faces: faces),
            baseRimXZ: rim.map { SIMD2<Float>($0.x, $0.z) },
            edgeSegments: DesignShapeKit.loopSegments(DesignShapeKit.ring(radius: r, y: 0, count: renderSegments))
        )
    }
}
