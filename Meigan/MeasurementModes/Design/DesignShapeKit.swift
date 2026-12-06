//
//  DesignShapeKit.swift
//  Meigan
//
//  Pose-independent helpers shared by the polyhedral and revolved Design Shapes:
//  ring sampling, wireframe loops, face-list convex hulls, and footprint projection.
//

import Foundation
import simd

nonisolated enum DesignShapeKit {
    /// `count` points on a horizontal circle of `radius` at height `y`, centred on `center`.
    static func ring(
        radius: Float,
        y: Float,
        count: Int,
        center: SIMD2<Float> = .zero
    ) -> [SIMD3<Float>] {
        (0..<count).map { i in
            let angle = (Float(i) / Float(count)) * 2.0 * .pi
            return SIMD3<Float>(center.x + radius * cosf(angle), y, center.y + radius * sinf(angle))
        }
    }

    /// Closed wireframe loop through `points` (last point connects back to the first).
    static func loopSegments(_ points: [SIMD3<Float>]) -> [DesignEdgeSegment] {
        guard points.count > 1 else { return [] }
        return points.indices.map { i in
            DesignEdgeSegment(start: points[i], end: points[(i + 1) % points.count])
        }
    }

    /// Convex hull from vertices and planar face loops. Face normals use Newell's method;
    /// edge directions come from each face loop. Both are deduplicated by `DesignLocalHull`.
    static func hull(vertices: [SIMD3<Float>], faces: [[Int]]) -> DesignLocalHull {
        var normals: [SIMD3<Float>] = []
        var edges: [SIMD3<Float>] = []
        normals.reserveCapacity(faces.count)
        for face in faces {
            var normal = SIMD3<Float>.zero
            for i in face.indices {
                let a = vertices[face[i]]
                let b = vertices[face[(i + 1) % face.count]]
                normal.x += (a.y - b.y) * (a.z + b.z)
                normal.y += (a.z - b.z) * (a.x + b.x)
                normal.z += (a.x - b.x) * (a.y + b.y)
                let edge = b - a
                if simd_length_squared(edge) > 1e-12 { edges.append(edge) }
            }
            if simd_length_squared(normal) > 1e-12 { normals.append(simd_normalize(normal)) }
        }
        return DesignLocalHull(vertices: vertices, faceNormals: normals, edgeDirections: edges)
    }

    /// Upright: `uprightXZ` (local, base-centred) rotated by the pose yaw about the base.
    /// Tilted: XZ convex hull of the rotated `supportPoints`.
    static func footprint(
        of shape: some DesignShapeDefinition,
        at pose: DesignItemPose,
        uprightXZ: [SIMD2<Float>],
        supportPoints: [SIMD3<Float>]
    ) -> DesignXZPolygon {
        guard pose.isUpright else {
            let origin = shape.renderOrigin(at: pose)
            let orientation = DesignOrientation.sanitized(pose.orientation)
            let projected = supportPoints.map { point -> SIMD2<Float> in
                let world = origin + simd_act(orientation, point)
                return SIMD2<Float>(world.x, world.z)
            }
            return DesignXZPolygon(vertices: DesignPolygonGeometry.convexHull(projected))
        }
        // Same yaw convention as `DesignCylinderShape`, preserving positive signed area.
        let yaw = DesignOrientation.euler(of: pose.orientation).yaw
        let c = cosf(yaw)
        let s = sinf(yaw)
        let center = SIMD2<Float>(pose.basePosition.x, pose.basePosition.z)
        let ordered = signedArea(uprightXZ) < 0 ? Array(uprightXZ.reversed()) : uprightXZ
        return DesignXZPolygon(vertices: ordered.map { p in
            center + SIMD2<Float>(p.x * c + p.y * s, p.y * c - p.x * s)
        })
    }

    /// Shoelace signed area in (x, z); footprints are emitted with positive area.
    static func signedArea(_ points: [SIMD2<Float>]) -> Float {
        guard points.count > 2 else { return 0 }
        var sum: Float = 0
        for i in points.indices {
            let a = points[i], b = points[(i + 1) % points.count]
            sum += a.x * b.y - b.x * a.y
        }
        return sum * 0.5
    }

    /// Axis-aligned extents as `DesignDimensions`, clamped into the valid range so derived
    /// extents (e.g. a 1 cm triangle's 0.87 cm depth) never fail validation.
    static func boundingDimensions(of bounds: DesignLocalBounds) -> DesignDimensions {
        let e = bounds.extents
        func clamp(_ v: Float) -> Double {
            min(DesignDimensions.maxMeters, max(DesignDimensions.minMeters, Double(v)))
        }
        return DesignDimensions(widthMeters: clamp(e.x), depthMeters: clamp(e.z), heightMeters: clamp(e.y))!
    }

    /// Length-parameter descriptor using the shared Design range unless overridden.
    static func lengthDescriptor(
        _ id: DesignShapeParameterID,
        label: String? = nil,
        min: Double = DesignDimensions.minMeters,
        max: Double = DesignDimensions.maxMeters
    ) -> DesignShapeParameterDescriptor {
        DesignShapeParameterDescriptor(id: id, label: label ?? id.label, unit: .length, min: min, max: max)
    }

    /// True when `value` is finite and inside the shared Design length range.
    static func isValidLength(_ value: Double) -> Bool {
        value.isFinite && (DesignDimensions.minMeters...DesignDimensions.maxMeters).contains(value)
    }
}
