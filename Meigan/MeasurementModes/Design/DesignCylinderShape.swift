//
//  DesignCylinderShape.swift
//  Meigan
//
//  Right circular cylinder implementation of `DesignShapeDefinition` in base-center local
//  space (Diameter = X/Z, Height = Y in [0, height]).
//

import Foundation
import simd

/// Validated physical extents of a right circular cylinder in metres.
nonisolated struct DesignCylinderDimensions: Equatable, Hashable, Sendable {
    static let minMeters: Double = DesignDimensions.minMeters
    static let maxMeters: Double = DesignDimensions.maxMeters

    static let defaultDiameterMeters: Double = 0.4
    static let defaultHeightMeters: Double = 0.5
    static let defaultDimensions = DesignCylinderDimensions(
        diameterMeters: defaultDiameterMeters,
        heightMeters: defaultHeightMeters
    )!

    let diameterMeters: Double
    let heightMeters: Double

    var radiusMeters: Double { diameterMeters * 0.5 }

    init?(diameterMeters: Double, heightMeters: Double) {
        let range = Self.minMeters...Self.maxMeters
        guard diameterMeters.isFinite, heightMeters.isFinite,
              range.contains(diameterMeters),
              range.contains(heightMeters)
        else { return nil }

        self.diameterMeters = diameterMeters
        self.heightMeters = heightMeters
    }
}

nonisolated struct DesignCylinderShape: DesignShapeDefinition, Equatable, Hashable, Sendable {
    /// Side count for the convex collision prism, footprint N-gon, and rim support points.
    static let hullSegments: Int = 24
    /// Side count for the smooth rendered cylinder mesh and rim wireframes.
    static let renderSegments: Int = 48

    let dimensions: DesignCylinderDimensions

    var kind: DesignShapeKind { .cylinder }
    var hasCurvedWall: Bool { true }

    var parameterSchema: [DesignShapeParameterDescriptor] {
        [
            DesignShapeParameterDescriptor(
                id: .diameter,
                label: DesignShapeParameterID.diameter.label,
                unit: .length,
                min: DesignCylinderDimensions.minMeters,
                max: DesignCylinderDimensions.maxMeters
            ),
            DesignShapeParameterDescriptor(
                id: .height,
                label: DesignShapeParameterID.height.label,
                unit: .length,
                min: DesignCylinderDimensions.minMeters,
                max: DesignCylinderDimensions.maxMeters
            )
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
            return DesignCylinderDimensions(
                diameterMeters: value,
                heightMeters: dimensions.heightMeters
            ).map { .cylinder($0) }
        case .height:
            return DesignCylinderDimensions(
                diameterMeters: dimensions.diameterMeters,
                heightMeters: value
            ).map { .cylinder($0) }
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
        let d = formatDistance(dimensions.diameterMeters)
        let h = formatDistance(dimensions.heightMeters)
        return "Cylinder, diameter \(d) by height \(h)"
    }

    private var radius: Float { Float(dimensions.radiusMeters) }
    private var height: Float { Float(dimensions.heightMeters) }

    var localBounds: DesignLocalBounds {
        let r = radius
        return DesignLocalBounds(
            min: SIMD3<Float>(-r, 0, -r),
            max: SIMD3<Float>(r, height, r)
        )
    }

    var boundingDimensions: DesignDimensions {
        DesignDimensions(
            widthMeters: dimensions.diameterMeters,
            depthMeters: dimensions.diameterMeters,
            heightMeters: dimensions.heightMeters
        )!
    }

    /// Smooth closed cylinder mesh (side walls + bottom/top caps) with outward CCW winding.
    var meshDescriptor: DesignShapeMesh {
        let n = Self.renderSegments
        let r = radius
        let h = height

        var positions: [SIMD3<Float>] = []
        positions.reserveCapacity(n * 2 + 2)
        // 0 ..< n: bottom rim; n ..< 2n: top rim
        for i in 0..<n {
            let angle = (Float(i) / Float(n)) * 2.0 * .pi
            positions.append(SIMD3<Float>(r * cosf(angle), 0, r * sinf(angle)))
        }
        for i in 0..<n {
            let angle = (Float(i) / Float(n)) * 2.0 * .pi
            positions.append(SIMD3<Float>(r * cosf(angle), h, r * sinf(angle)))
        }
        let bottomCenter = UInt32(positions.count)
        positions.append(SIMD3<Float>(0, 0, 0))
        let topCenter = UInt32(positions.count)
        positions.append(SIMD3<Float>(0, h, 0))

        var indices: [UInt32] = []
        indices.reserveCapacity(n * 12)
        for i in 0..<n {
            let next = (i + 1) % n
            let b0 = UInt32(i)
            let b1 = UInt32(next)
            let t0 = UInt32(n + i)
            let t1 = UInt32(n + next)

            // Side quad (outward normal)
            indices.append(contentsOf: [b0, t0, b1, t0, t1, b1])
            // Bottom cap (-Y outward)
            indices.append(contentsOf: [bottomCenter, b0, b1])
            // Top cap (+Y outward)
            indices.append(contentsOf: [topCenter, t1, t0])
        }

        return .indexedTriangles(positions: positions, indices: indices)
    }

    /// Top and bottom rim loops only, with no vertical seam lines.
    var localEdgeSegments: [DesignEdgeSegment] {
        let n = Self.renderSegments
        let r = radius
        let h = height
        var segments: [DesignEdgeSegment] = []
        segments.reserveCapacity(n * 2)

        for i in 0..<n {
            let a0 = (Float(i) / Float(n)) * 2.0 * .pi
            let a1 = (Float((i + 1) % n) / Float(n)) * 2.0 * .pi
            let x0 = r * cosf(a0), z0 = r * sinf(a0)
            let x1 = r * cosf(a1), z1 = r * sinf(a1)
            segments.append(DesignEdgeSegment(
                start: SIMD3<Float>(x0, 0, z0),
                end: SIMD3<Float>(x1, 0, z1)
            ))
            segments.append(DesignEdgeSegment(
                start: SIMD3<Float>(x0, h, z0),
                end: SIMD3<Float>(x1, h, z1)
            ))
        }
        return segments
    }

    /// One diameter label across the top cap and one height label along the side.
    var localLabelSegments: [DesignEdgeSegment] {
        let r = radius
        let h = height
        return [
            DesignEdgeSegment(
                start: SIMD3<Float>(-r, h, 0),
                end: SIMD3<Float>(r, h, 0),
                lengthMeters: dimensions.diameterMeters
            ),
            DesignEdgeSegment(
                start: SIMD3<Float>(r, 0, 0),
                end: SIMD3<Float>(r, h, 0),
                lengthMeters: dimensions.heightMeters
            )
        ]
    }

    /// Rim vertices of the bottom and top circles so a tilted cylinder rests on its lowest rim point.
    var localSupportPoints: [SIMD3<Float>] {
        Self.rimVertices(radius: radius, y: 0, count: Self.hullSegments)
            + Self.rimVertices(radius: radius, y: height, count: Self.hullSegments)
    }

    var snapFeatures: DesignSnapFeatures { .empty }

    /// Upright: the N-gon of the base circle. Tilted: XZ convex hull of the rotated rim vertices.
    func footprint(at pose: DesignItemPose) -> DesignXZPolygon {
        guard pose.isUpright else {
            let origin = renderOrigin(at: pose)
            let orientation = DesignOrientation.sanitized(pose.orientation)
            let projected = localSupportPoints.map { point -> SIMD2<Float> in
                let world = origin + simd_act(orientation, point)
                return SIMD2<Float>(world.x, world.z)
            }
            return DesignXZPolygon(vertices: DesignPolygonGeometry.convexHull(projected))
        }

        let n = Self.hullSegments
        let r = radius
        let yaw = DesignOrientation.euler(of: pose.orientation).yaw
        let cx = pose.basePosition.x
        let cz = pose.basePosition.z
        var vertices: [SIMD2<Float>] = []
        vertices.reserveCapacity(n)
        for i in 0..<n {
            // Positive 2D signed area matches `DesignXZPolygon.rectangle` and `DesignPreviewSplitRenderer`.
            let angle = (Float(i) / Float(n)) * 2.0 * .pi - yaw
            vertices.append(SIMD2<Float>(cx + r * cosf(angle), cz + r * sinf(angle)))
        }
        return DesignXZPolygon(vertices: vertices)
    }

    /// Upright: the top cap N-gon. Tilted: no flat upward support face.
    func supportFaces(at pose: DesignItemPose) -> [DesignSupportFace] {
        guard pose.isUpright else { return [] }
        let topY = pose.basePosition.y + height
        return [
            DesignSupportFace(
                heightY: topY,
                outline: footprint(at: pose),
                normal: SIMD3<Float>(0, 1, 0)
            )
        ]
    }

    /// Regular N-sided prism convex hull in world space.
    func collisionVolume(at pose: DesignItemPose) -> DesignCollisionVolume {
        let n = Self.hullSegments
        let r = radius
        let h = height
        let origin = renderOrigin(at: pose)
        let orientation = DesignOrientation.sanitized(pose.orientation)

        let localBottom = Self.rimVertices(radius: r, y: 0, count: n)
        let localTop = Self.rimVertices(radius: r, y: h, count: n)

        var worldVertices: [SIMD3<Float>] = []
        worldVertices.reserveCapacity(n * 2)
        for point in localBottom {
            worldVertices.append(origin + simd_act(orientation, point))
        }
        for point in localTop {
            worldVertices.append(origin + simd_act(orientation, point))
        }

        let upAxis = simd_act(orientation, SIMD3<Float>(0, 1, 0))
        var faceNormals: [SIMD3<Float>] = [upAxis]
        faceNormals.reserveCapacity(n + 1)

        var edgeDirections: [SIMD3<Float>] = [upAxis]
        edgeDirections.reserveCapacity(n + 1)

        for i in 0..<n {
            let next = (i + 1) % n
            let midAngle = (Float(i) + 0.5) / Float(n) * 2.0 * .pi
            let localNormal = SIMD3<Float>(cosf(midAngle), 0, sinf(midAngle))
            faceNormals.append(simd_act(orientation, localNormal))

            let localEdge = localBottom[next] - localBottom[i]
            edgeDirections.append(simd_act(orientation, localEdge))
        }

        return .convexHull(
            DesignConvexHull(
                vertices: worldVertices,
                faceNormals: faceNormals,
                edgeDirections: edgeDirections
            )
        )
    }

    private static func rimVertices(radius: Float, y: Float, count: Int) -> [SIMD3<Float>] {
        var vertices: [SIMD3<Float>] = []
        vertices.reserveCapacity(count)
        for i in 0..<count {
            let angle = (Float(i) / Float(count)) * 2.0 * .pi
            vertices.append(SIMD3<Float>(radius * cosf(angle), y, radius * sinf(angle)))
        }
        return vertices
    }
}
