//
//  DesignShapeGeometry.swift
//  Meigan
//
//  World-space pose, footprint polygon, support face, and collision volume types
//  shared across Design Shape definitions and placement/collision logic.
//

import Foundation
import simd

/// World pose of a Design Item: base position (center minus half height) and full orientation.
nonisolated struct DesignItemPose: Equatable, Sendable {
    var basePosition: SIMD3<Float>
    var orientation: simd_quatf

    init(basePosition: SIMD3<Float>, orientation: simd_quatf) {
        self.basePosition = basePosition
        self.orientation = orientation
    }

    /// Upright pose turned `yaw` radians around world `+Y`.
    init(basePosition: SIMD3<Float>, yaw: Float) {
        self.init(basePosition: basePosition, orientation: DesignOrientation.upright(yaw: yaw))
    }

    init(_ item: DesignItem) {
        self.init(basePosition: item.basePosition, orientation: item.orientation)
    }

    init(_ volume: DesignPlacementVolume) {
        self.init(basePosition: volume.basePosition, orientation: volume.orientation)
    }

    var isUpright: Bool { DesignOrientation.isUpright(orientation) }
}

/// Simple polygon in world XZ, stored as `(x, z)` vertices.
nonisolated struct DesignXZPolygon: Equatable, Sendable {
    var vertices: [SIMD2<Float>]

    var area: Float { DesignPolygonGeometry.area(vertices) }

    var centroid: SIMD2<Float> {
        guard !vertices.isEmpty else { return .zero }
        return vertices.reduce(SIMD2<Float>.zero, +) / Float(vertices.count)
    }

    func movedBy(_ delta: SIMD2<Float>) -> DesignXZPolygon {
        DesignXZPolygon(vertices: vertices.map { $0 + delta })
    }

    func movedToCenter(_ newCenter: SIMD2<Float>) -> DesignXZPolygon {
        movedBy(newCenter - centroid)
    }

    /// Axis-aligned or yawed rectangle, matching a box base / top.
    static func rectangle(
        centerX: Float,
        centerZ: Float,
        width: Float,
        depth: Float,
        yaw: Float = 0
    ) -> DesignXZPolygon {
        let c = SIMD2<Float>(centerX, centerZ)
        let u = SIMD2<Float>(cosf(yaw), -sinf(yaw)) * (width * 0.5)
        let v = SIMD2<Float>(sinf(yaw), cosf(yaw)) * (depth * 0.5)
        return DesignXZPolygon(vertices: [c + u + v, c - u + v, c - u - v, c + u - v])
    }
}

/// An upward-facing flat region a Design Item can rest on (a box has one: its top).
nonisolated struct DesignSupportFace: Equatable, Sendable {
    var heightY: Float
    var outline: DesignXZPolygon
    var normal: SIMD3<Float>
}

/// Collision representation for a shape at a pose. Box v1 uses a single OBB;
/// compound boxes and convex hulls handle concave and curved/polygonal shapes;
/// compound hulls cover non-convex curved shapes (the torus ring of segment hulls).
nonisolated enum DesignCollisionVolume: Equatable, Sendable {
    case orientedBox(DesignOBB)
    case compoundBoxes([DesignOBB])
    case convexHull(DesignConvexHull)
    case compoundHulls([DesignConvexHull])

    func inset(by tolerance: Float) -> DesignCollisionVolume {
        switch self {
        case .orientedBox(let box):
            return .orientedBox(box.inset(by: tolerance))
        case .compoundBoxes(let boxes):
            return .compoundBoxes(boxes.map { $0.inset(by: tolerance) })
        case .convexHull(let hull):
            return .convexHull(hull.inset(by: tolerance))
        case .compoundHulls(let hulls):
            return .compoundHulls(hulls.map { $0.inset(by: tolerance) })
        }
    }

    func translated(by offset: SIMD3<Float>) -> DesignCollisionVolume {
        switch self {
        case .orientedBox(let box):
            return .orientedBox(box.translated(by: offset))
        case .compoundBoxes(let boxes):
            return .compoundBoxes(boxes.map { $0.translated(by: offset) })
        case .convexHull(let hull):
            return .convexHull(hull.translated(by: offset))
        case .compoundHulls(let hulls):
            return .compoundHulls(hulls.map { $0.translated(by: offset) })
        }
    }

    var worldAABB: (min: SIMD3<Float>, max: SIMD3<Float>) {
        switch self {
        case .orientedBox(let box):
            return box.worldAABB
        case .compoundBoxes(let boxes):
            guard let first = boxes.first else {
                return (.zero, .zero)
            }
            var lo = first.worldAABB.min
            var hi = first.worldAABB.max
            for box in boxes.dropFirst() {
                let bounds = box.worldAABB
                lo = simd_min(lo, bounds.min)
                hi = simd_max(hi, bounds.max)
            }
            return (lo, hi)
        case .convexHull(let hull):
            return hull.worldAABB
        case .compoundHulls(let hulls):
            guard let first = hulls.first else { return (.zero, .zero) }
            var bounds = first.worldAABB
            for hull in hulls.dropFirst() {
                let next = hull.worldAABB
                bounds = (simd_min(bounds.min, next.min), simd_max(bounds.max, next.max))
            }
            return bounds
        }
    }

    /// Projection interval `(min, max)` of this collision volume onto `direction`.
    func projectedInterval(onto direction: SIMD3<Float>) -> (min: Float, max: Float) {
        switch self {
        case .orientedBox(let box):
            let c = simd_dot(box.center, direction)
            let r = box.projectedRadius(onto: direction)
            return (c - r, c + r)
        case .compoundBoxes(let boxes):
            guard let first = boxes.first else { return (0, 0) }
            let firstCenter = simd_dot(first.center, direction)
            let firstRadius = first.projectedRadius(onto: direction)
            var lo = firstCenter - firstRadius
            var hi = firstCenter + firstRadius
            for box in boxes.dropFirst() {
                let c = simd_dot(box.center, direction)
                let r = box.projectedRadius(onto: direction)
                lo = min(lo, c - r)
                hi = max(hi, c + r)
            }
            return (lo, hi)
        case .convexHull(let hull):
            return hull.projectedInterval(onto: direction)
        case .compoundHulls(let hulls):
            guard let first = hulls.first else { return (0, 0) }
            var interval = first.projectedInterval(onto: direction)
            for hull in hulls.dropFirst() {
                let next = hull.projectedInterval(onto: direction)
                interval = (min(interval.min, next.min), max(interval.max, next.max))
            }
            return interval
        }
    }

    /// Convex parts representing this collision volume for general SAT checks.
    var convexParts: [DesignConvexHull] {
        switch self {
        case .orientedBox(let box):
            return [DesignConvexHull(obb: box)]
        case .compoundBoxes(let boxes):
            return boxes.map(DesignConvexHull.init(obb:))
        case .convexHull(let hull):
            return [hull]
        case .compoundHulls(let hulls):
            return hulls
        }
    }
}

nonisolated extension DesignItem {
    var pose: DesignItemPose { DesignItemPose(self) }
}

nonisolated extension DesignOBB {
    func inset(by tolerance: Float) -> DesignOBB {
        DesignOBB(
            center: center,
            axisX: axisX,
            axisY: axisY,
            axisZ: axisZ,
            halfExtents: SIMD3<Float>(
                max(1e-4, halfExtents.x - tolerance),
                max(1e-4, halfExtents.y - tolerance),
                max(1e-4, halfExtents.z - tolerance)
            )
        )
    }

    func translated(by offset: SIMD3<Float>) -> DesignOBB {
        DesignOBB(
            center: center + offset,
            axisX: axisX,
            axisY: axisY,
            axisZ: axisZ,
            halfExtents: halfExtents
        )
    }

    var aabb: (min: SIMD3<Float>, max: SIMD3<Float>) { worldAABB }
}
