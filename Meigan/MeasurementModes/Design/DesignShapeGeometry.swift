//
//  DesignShapeGeometry.swift
//  Meigan
//
//  Shape-agnostic geometry for Design Items: a world-space footprint, upward
//  support faces, and a collision volume. `DesignBoxGeometry` is the v1 shape.
//  A later round table or L-desk plugs in by conforming to `DesignShapeGeometry`.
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
/// compound boxes and convex hulls are reserved for later shapes.
nonisolated enum DesignCollisionVolume: Equatable, Sendable {
    case orientedBox(DesignOBB)
    case compoundBoxes([DesignOBB])
    case convexHull(vertices: [SIMD3<Float>])

    func inset(by tolerance: Float) -> DesignCollisionVolume {
        switch self {
        case .orientedBox(let box):
            return .orientedBox(box.inset(by: tolerance))
        case .compoundBoxes(let boxes):
            return .compoundBoxes(boxes.map { $0.inset(by: tolerance) })
        case .convexHull(let vertices):
            return .convexHull(vertices: vertices)
        }
    }
}

/// Answers footprint, support faces, and collision volume in world space for a pose.
nonisolated protocol DesignShapeGeometry: Sendable {
    func footprint(at pose: DesignItemPose) -> DesignXZPolygon
    func supportFaces(at pose: DesignItemPose) -> [DesignSupportFace]
    func collisionVolume(at pose: DesignItemPose) -> DesignCollisionVolume
}

/// Axis-aligned-in-local box: Width × Depth base, Height up, any orientation about its center.
nonisolated struct DesignBoxGeometry: DesignShapeGeometry {
    var dimensions: DesignDimensions

    /// Upright: the base rectangle. Tilted: the convex hull of the box's shadow on XZ.
    func footprint(at pose: DesignItemPose) -> DesignXZPolygon {
        guard pose.isUpright else {
            let corners = volume(at: pose).obb.corners.map { SIMD2<Float>($0.x, $0.z) }
            return DesignXZPolygon(vertices: DesignPolygonGeometry.convexHull(corners))
        }
        return DesignXZPolygon.rectangle(
            centerX: pose.basePosition.x,
            centerZ: pose.basePosition.z,
            width: Float(dimensions.widthMeters),
            depth: Float(dimensions.depthMeters),
            yaw: DesignOrientation.euler(of: pose.orientation).yaw
        )
    }

    /// Only an upright box offers its top as a support; a tilted top is not flat in world space.
    func supportFaces(at pose: DesignItemPose) -> [DesignSupportFace] {
        guard pose.isUpright else { return [] }
        let topY = pose.basePosition.y + Float(dimensions.heightMeters)
        return [
            DesignSupportFace(
                heightY: topY,
                outline: footprint(at: pose),
                normal: SIMD3<Float>(0, 1, 0)
            )
        ]
    }

    func collisionVolume(at pose: DesignItemPose) -> DesignCollisionVolume {
        .orientedBox(volume(at: pose).obb)
    }

    private func volume(at pose: DesignItemPose) -> DesignPlacementVolume {
        DesignPlacementVolume(basePosition: pose.basePosition, orientation: pose.orientation, dimensions: dimensions)
    }
}

nonisolated extension DesignItem {
    var pose: DesignItemPose { DesignItemPose(self) }

    /// v1 items are boxes. Swap this for a shape registry when new kinds land.
    var shape: DesignBoxGeometry { DesignBoxGeometry(dimensions: dimensions) }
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

    var aabb: (min: SIMD3<Float>, max: SIMD3<Float>) { worldAABB }
}
