//
//  DesignTorusShape.swift
//  Meigan
//
//  Ring torus lying flat in base-center local space. Outer Diameter is the full X/Z
//  extent; Tube Diameter is the tube thickness (and the Y extent). The core circle sits at
//  `y = tube / 2`. Collision uses a ring of convex segment hulls so the hole stays open.
//

import Foundation
import simd

/// Validated torus parameters in metres. The hole (outer − 2 × tube) must be at least
/// `DesignDimensions.minMeters` wide.
nonisolated struct DesignTorusDimensions: Equatable, Hashable, Sendable {
    static let minHoleMeters: Double = DesignDimensions.minMeters
    static let minOuterMeters: Double = DesignDimensions.minMeters * 2 + minHoleMeters
    static let defaultDimensions = DesignTorusDimensions(outerDiameterMeters: 0.30, tubeDiameterMeters: 0.08)!

    let outerDiameterMeters: Double
    let tubeDiameterMeters: Double

    var holeDiameterMeters: Double { outerDiameterMeters - 2 * tubeDiameterMeters }

    init?(outerDiameterMeters: Double, tubeDiameterMeters: Double) {
        guard DesignShapeKit.isValidLength(outerDiameterMeters),
              DesignShapeKit.isValidLength(tubeDiameterMeters),
              outerDiameterMeters - 2 * tubeDiameterMeters >= Self.minHoleMeters - 1e-9
        else { return nil }
        self.outerDiameterMeters = outerDiameterMeters
        self.tubeDiameterMeters = tubeDiameterMeters
    }

    /// Largest tube that still leaves the minimum hole for `outer`.
    static func maxTube(forOuter outer: Double) -> Double {
        (outer - minHoleMeters) * 0.5
    }
}

nonisolated struct DesignTorusShape: DesignShapeDefinition, Equatable, Hashable, Sendable {
    /// Convex segment hulls around the ring; each joins two 8-gon tube cross-sections (16 vertices).
    static let hullSegments: Int = 12
    static let hullTubeSides: Int = 8
    /// Tube samples used to find the lowest point of a tilted torus.
    static let supportRingSegments: Int = 16
    static let footprintSegments: Int = 16
    static let renderRingSegments: Int = 48
    static let renderTubeSegments: Int = 16

    let dimensions: DesignTorusDimensions

    var kind: DesignShapeKind { .torus }
    var hasCurvedWall: Bool { true }
    var containsItsSmallerSizes: Bool { false }

    /// The hole shrinks too, and may reach its minimum before either diameter does.
    var evenScaleLimits: ClosedRange<Double> {
        let limits = parameterScaleLimits
        let smallestForHole = min(1, DesignTorusDimensions.minHoleMeters / dimensions.holeDiameterMeters)
        return max(limits.lowerBound, smallestForHole)...limits.upperBound
    }

    var parameterSchema: [DesignShapeParameterDescriptor] {
        [
            DesignShapeKit.lengthDescriptor(.outerDiameter, min: DesignTorusDimensions.minOuterMeters),
            DesignShapeKit.lengthDescriptor(.tubeDiameter, max: DesignTorusDimensions.maxTube(forOuter: DesignDimensions.maxMeters))
        ]
    }

    func parameterValue(for id: DesignShapeParameterID) -> Double? {
        switch id {
        case .outerDiameter: return dimensions.outerDiameterMeters
        case .tubeDiameter:  return dimensions.tubeDiameterMeters
        default:             return nil
        }
    }

    /// Shrinking the outer diameter clamps the tube so the hole stays open; this also lets the
    /// draft apply Outer Diameter before Tube Diameter starting from the catalog default.
    func updatingParameter(id: DesignShapeParameterID, value: Double) -> DesignShape? {
        switch id {
        case .outerDiameter:
            guard value.isFinite else { return nil }
            let tube = min(dimensions.tubeDiameterMeters, DesignTorusDimensions.maxTube(forOuter: value))
            return DesignTorusDimensions(outerDiameterMeters: value, tubeDiameterMeters: tube).map { .torus($0) }
        case .tubeDiameter:
            return DesignTorusDimensions(
                outerDiameterMeters: dimensions.outerDiameterMeters,
                tubeDiameterMeters: value
            ).map { .torus($0) }
        default:
            return nil
        }
    }

    func compactSummary(unit: DesignInputUnit, locale: Locale) -> String {
        let outer = unit.formatForInput(meters: dimensions.outerDiameterMeters, locale: locale)
        let tube = unit.formatForInput(meters: dimensions.tubeDiameterMeters, locale: locale)
        return "Ø \(outer) × \(tube) \(unit.symbol)"
    }

    func accessibilityLabel(formatDistance: (Double) -> String) -> String {
        let outer = formatDistance(dimensions.outerDiameterMeters)
        let tube = formatDistance(dimensions.tubeDiameterMeters)
        return "Torus, outer diameter \(outer) by tube diameter \(tube)"
    }

    private var outerRadius: Float { Float(dimensions.outerDiameterMeters * 0.5) }
    private var tubeRadius: Float { Float(dimensions.tubeDiameterMeters * 0.5) }
    private var majorRadius: Float { outerRadius - tubeRadius }

    var localBounds: DesignLocalBounds {
        let r = outerRadius
        return DesignLocalBounds(min: SIMD3<Float>(-r, 0, -r), max: SIMD3<Float>(r, 2 * tubeRadius, r))
    }

    var boundingDimensions: DesignDimensions { DesignShapeKit.boundingDimensions(of: localBounds) }

    var meshDescriptor: DesignShapeMesh {
        DesignShapeMeshBuilder.torus(
            major: majorRadius,
            minor: tubeRadius,
            ringSegments: Self.renderRingSegments,
            tubeSegments: Self.renderTubeSegments
        )
    }

    /// Outer equator ring only (merged curved-edge mesh in the renderer).
    var localEdgeSegments: [DesignEdgeSegment] { localGeometry.edgeSegments }

    /// Outer diameter across the top of the hole; tube diameter across the front of the tube.
    var localLabelSegments: [DesignEdgeSegment] {
        let outer = outerRadius, tube = tubeRadius
        return [
            DesignEdgeSegment(
                start: SIMD3<Float>(-outer, 2 * tube, 0),
                end: SIMD3<Float>(outer, 2 * tube, 0),
                lengthMeters: dimensions.outerDiameterMeters
            ),
            DesignEdgeSegment(
                start: SIMD3<Float>(0, tube, outer - 2 * tube),
                end: SIMD3<Float>(0, tube, outer),
                lengthMeters: dimensions.tubeDiameterMeters
            )
        ]
    }

    var localSupportPoints: [SIMD3<Float>] { localGeometry.supportPoints }
    var snapFeatures: DesignSnapFeatures { .empty }

    /// Convex outline (the hole is not represented in the 2D footprint).
    func footprint(at pose: DesignItemPose) -> DesignXZPolygon {
        DesignShapeKit.footprint(of: self, at: pose, uprightXZ: localGeometry.outerXZ, supportPoints: localGeometry.supportPoints)
    }

    /// A torus top is a curved ridge, so nothing rests on it.
    func supportFaces(at pose: DesignItemPose) -> [DesignSupportFace] { [] }

    func collisionVolume(at pose: DesignItemPose) -> DesignCollisionVolume {
        let origin = renderOrigin(at: pose)
        let orientation = DesignOrientation.sanitized(pose.orientation)
        return .compoundHulls(localGeometry.hulls.map { $0.placed(origin: origin, orientation: orientation) })
    }

    // MARK: - Cached local geometry

    private nonisolated struct LocalGeometry: Sendable {
        let hulls: [DesignLocalHull]
        let supportPoints: [SIMD3<Float>]
        let outerXZ: [SIMD2<Float>]
        let edgeSegments: [DesignEdgeSegment]
    }

    private static let localGeometryCache = DesignGeometryCache<DesignTorusDimensions, LocalGeometry>(capacity: 32)

    private var localGeometry: LocalGeometry {
        Self.localGeometryCache.value(for: dimensions) {
            Self.makeLocalGeometry(major: majorRadius, minor: tubeRadius, outer: outerRadius)
        }
    }

    /// One convex hull per ring segment: the 8-gon tube sections at both ends of the segment.
    static func segmentHulls(major R: Float, minor r: Float) -> [DesignLocalHull] {
        let n = hullTubeSides
        let sections = (0..<hullSegments).map { k in
            DesignShapeMeshBuilder.tubeSection(
                major: R, minor: r, angle: Float(k) / Float(hullSegments) * 2.0 * .pi, count: n
            )
        }
        var faces: [[Int]] = [Array(0..<n), Array((n..<(2 * n)).reversed())]
        for j in 0..<n { faces.append([j, (j + 1) % n, n + (j + 1) % n, n + j]) }
        return (0..<hullSegments).map { k in
            DesignShapeKit.hull(vertices: sections[k] + sections[(k + 1) % hullSegments], faces: faces)
        }
    }

    private static func makeLocalGeometry(major R: Float, minor r: Float, outer: Float) -> LocalGeometry {
        var supportPoints: [SIMD3<Float>] = []
        supportPoints.reserveCapacity(supportRingSegments * hullTubeSides)
        for k in 0..<supportRingSegments {
            let angle = Float(k) / Float(supportRingSegments) * 2.0 * .pi
            supportPoints += DesignShapeMeshBuilder.tubeSection(major: R, minor: r, angle: angle, count: hullTubeSides)
        }
        return LocalGeometry(
            hulls: segmentHulls(major: R, minor: r),
            supportPoints: supportPoints,
            outerXZ: DesignShapeKit.ring(radius: outer, y: 0, count: footprintSegments).map { SIMD2<Float>($0.x, $0.z) },
            edgeSegments: DesignShapeKit.loopSegments(DesignShapeKit.ring(radius: outer, y: r, count: renderRingSegments))
        )
    }
}
