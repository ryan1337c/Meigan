//
//  DesignShape.swift
//  Meigan
//
//  Pure Foundation + simd shape abstraction for Design Mode items.
//  All local-space geometry uses a base-center origin (Y in [0, height],
//  bounding-box center at (0, height / 2, 0)).
//

import Foundation
import simd

/// Unit family for a Design Shape Parameter.
nonisolated enum DesignParameterUnit: Equatable, Hashable, Sendable {
    case length
}

/// Read-only metadata describing a single editable parameter on a Design Shape.
nonisolated struct DesignShapeParameterDescriptor: Equatable, Hashable, Sendable, Identifiable {
    let id: String
    let label: String
    let unit: DesignParameterUnit
    let min: Double
    let max: Double
}

/// Axis-aligned bounding box of a Design Shape in base-center local space (`Y >= 0`).
nonisolated struct DesignLocalBounds: Equatable, Hashable, Sendable {
    let min: SIMD3<Float>
    let max: SIMD3<Float>

    var extents: SIMD3<Float> { max - min }
    var halfExtents: SIMD3<Float> { extents * 0.5 }
    var center: SIMD3<Float> { (min + max) * 0.5 }
}

/// Pure geometry description of a shape's fill mesh (adapted to RealityKit by the renderer).
nonisolated enum DesignShapeMesh: Equatable, Sendable {
    /// Unit box scaled to `localBounds.extents` and positioned at `localBounds.center`.
    case unitBox
    /// General indexed triangle mesh in base-center local space (ready for non-box shapes).
    case indexedTriangles(positions: [SIMD3<Float>], indices: [UInt32])
}

/// Local-space planar face exposed for surface snapping (Pass 2 seam).
nonisolated struct DesignSnapFace: Equatable, Sendable {
    let origin: SIMD3<Float>
    let normal: SIMD3<Float>
    let outline: [SIMD3<Float>]
}

/// Local-space edge exposed for edge snapping (Pass 2 seam).
nonisolated struct DesignSnapEdge: Equatable, Sendable {
    let start: SIMD3<Float>
    let end: SIMD3<Float>
}

/// Snap features exposed by a Design Shape (stubbed as `.empty` in Pass 1).
nonisolated struct DesignSnapFeatures: Equatable, Sendable {
    static let empty = DesignSnapFeatures(faces: [], edges: [])

    let faces: [DesignSnapFace]
    let edges: [DesignSnapEdge]
}

/// Non-generic geometry contract implemented by each concrete Design Shape.
nonisolated protocol DesignShapeDefinition: Sendable {
    var parameterSchema: [DesignShapeParameterDescriptor] { get }
    var localBounds: DesignLocalBounds { get }
    var boundingDimensions: DesignDimensions { get }
    var meshDescriptor: DesignShapeMesh { get }
    var localEdgeSegments: [DesignEdgeSegment] { get }
    var localLabelSegments: [DesignEdgeSegment] { get }
    var localSupportPoints: [SIMD3<Float>] { get }
    var snapFeatures: DesignSnapFeatures { get }

    func footprint(at pose: DesignItemPose) -> DesignXZPolygon
    func supportFaces(at pose: DesignItemPose) -> [DesignSupportFace]
    func collisionVolume(at pose: DesignItemPose) -> DesignCollisionVolume
}

nonisolated extension DesignShapeDefinition {
    /// World-space bounding-box center (the rotation pivot) for this shape at `pose`.
    func worldCenter(at pose: DesignItemPose) -> SIMD3<Float> {
        pose.basePosition + localBounds.center
    }

    /// World-space origin of the shape's local geometry after rotating about `localBounds.center`.
    func renderOrigin(at pose: DesignItemPose) -> SIMD3<Float> {
        let orientation = DesignOrientation.sanitized(pose.orientation)
        return worldCenter(at: pose) - simd_act(orientation, localBounds.center)
    }

    /// Distance from the bounding-box center down to the lowest support point after rotating
    /// by `orientation` about `localBounds.center`.
    func verticalHalfExtent(rotatedBy orientation: simd_quatf) -> Float {
        let center = localBounds.center
        var lowestOffsetY: Float = 0
        for point in localSupportPoints {
            let rotated = simd_act(orientation, point - center)
            lowestOffsetY = min(lowestOffsetY, rotated.y)
        }
        return -lowestOffsetY
    }
}

/// Value-type geometric definition of a Design Item.
/// Future passes add cases (e.g. `.cylinder`, `.prism`, `.lShape`, `.model(DesignModelRef)`).
nonisolated enum DesignShape: Equatable, Hashable, Sendable {
    case box(DesignDimensions)

    var definition: any DesignShapeDefinition {
        switch self {
        case .box(let dimensions):
            return DesignBoxShape(dimensions: dimensions)
        }
    }

    var parameterSchema: [DesignShapeParameterDescriptor] { definition.parameterSchema }
    var localBounds: DesignLocalBounds { definition.localBounds }
    var boundingDimensions: DesignDimensions { definition.boundingDimensions }
    var meshDescriptor: DesignShapeMesh { definition.meshDescriptor }
    var localEdgeSegments: [DesignEdgeSegment] { definition.localEdgeSegments }
    var localLabelSegments: [DesignEdgeSegment] { definition.localLabelSegments }
    var localSupportPoints: [SIMD3<Float>] { definition.localSupportPoints }
    var snapFeatures: DesignSnapFeatures { definition.snapFeatures }

    func worldCenter(at pose: DesignItemPose) -> SIMD3<Float> {
        definition.worldCenter(at: pose)
    }

    func renderOrigin(at pose: DesignItemPose) -> SIMD3<Float> {
        definition.renderOrigin(at: pose)
    }

    func footprint(at pose: DesignItemPose) -> DesignXZPolygon {
        definition.footprint(at: pose)
    }

    func supportFaces(at pose: DesignItemPose) -> [DesignSupportFace] {
        definition.supportFaces(at: pose)
    }

    func collisionVolume(at pose: DesignItemPose) -> DesignCollisionVolume {
        definition.collisionVolume(at: pose)
    }

    func verticalHalfExtent(rotatedBy orientation: simd_quatf) -> Float {
        definition.verticalHalfExtent(rotatedBy: orientation)
    }
}
