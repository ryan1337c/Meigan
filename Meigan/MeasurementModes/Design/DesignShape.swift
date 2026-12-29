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

/// Typed identifier for an editable parameter on a Design Shape.
nonisolated enum DesignShapeParameterID: String, CaseIterable, Equatable, Hashable, Identifiable, Sendable {
    case width
    case depth
    case height
    case diameter
    case outerDiameter
    case tubeDiameter

    var id: String { rawValue }

    var label: String {
        switch self {
        case .width:    return "Width"
        case .depth:    return "Depth"
        case .height:   return "Height"
        case .diameter: return "Diameter"
        case .outerDiameter: return "Outer Diameter"
        case .tubeDiameter:  return "Tube Diameter"
        }
    }
}

/// Discriminator for the available Design Shape families in `DesignShapeCatalog`.
nonisolated enum DesignShapeKind: String, CaseIterable, Equatable, Hashable, Identifiable, Sendable {
    /// Rectangular cuboid (shown as "Cuboid"; the case name is kept for compatibility).
    case box
    case cylinder
    case sphere
    case cone
    case squarePyramid
    case triangularPyramid
    case triangularPrism
    case torus

    var id: String { rawValue }
}

/// Unit family for a Design Shape Parameter.
nonisolated enum DesignParameterUnit: Equatable, Hashable, Sendable {
    case length
}

/// Read-only metadata describing a single editable parameter on a Design Shape.
nonisolated struct DesignShapeParameterDescriptor: Equatable, Hashable, Sendable, Identifiable {
    let id: DesignShapeParameterID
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

/// One of a Design Shape's own axes, before the item is turned or tilted.
nonisolated enum DesignLocalAxis: CaseIterable, Sendable {
    case x
    case y
    case z

    var direction: SIMD3<Float> {
        switch self {
        case .x: return SIMD3<Float>(1, 0, 0)
        case .y: return SIMD3<Float>(0, 1, 0)
        case .z: return SIMD3<Float>(0, 0, 1)
        }
    }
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
    var kind: DesignShapeKind { get }
    var parameterSchema: [DesignShapeParameterDescriptor] { get }
    var localBounds: DesignLocalBounds { get }
    var boundingDimensions: DesignDimensions { get }
    var meshDescriptor: DesignShapeMesh { get }
    var localEdgeSegments: [DesignEdgeSegment] { get }
    var localLabelSegments: [DesignEdgeSegment] { get }
    var localSupportPoints: [SIMD3<Float>] { get }
    var snapFeatures: DesignSnapFeatures { get }
    /// True when the extruded side wall is curved (e.g. cylinder), so split previews omit vertical seam lines.
    var hasCurvedWall: Bool { get }
    /// True when `collisionVolume(at:)` is always a single `.orientedBox`, so overlap checks
    /// can use the exact 15-axis OBB test.
    var collidesAsOrientedBox: Bool { get }
    /// True when, standing upright on the same spot, a larger size always covers every smaller one,
    /// so a size that is blocked rules out all larger ones. False for shapes with a hole.
    var containsItsSmallerSizes: Bool { get }
    /// Factors by which every parameter can be multiplied at once and still give a valid shape.
    var evenScaleLimits: ClosedRange<Double> { get }
    /// Parameter that makes the shape longer along one of its own axes and changes nothing else,
    /// or `nil` if none does.
    func parameterStretching(_ axis: DesignLocalAxis) -> DesignShapeParameterID?

    func parameterValue(for id: DesignShapeParameterID) -> Double?
    func updatingParameter(id: DesignShapeParameterID, value: Double) -> DesignShape?
    func compactSummary(unit: DesignInputUnit, locale: Locale) -> String
    func accessibilityLabel(formatDistance: (Double) -> String) -> String

    func footprint(at pose: DesignItemPose) -> DesignXZPolygon
    func supportFaces(at pose: DesignItemPose) -> [DesignSupportFace]
    func collisionVolume(at pose: DesignItemPose) -> DesignCollisionVolume
}

nonisolated extension DesignShapeDefinition {
    var hasCurvedWall: Bool { false }
    var collidesAsOrientedBox: Bool { false }
    var containsItsSmallerSizes: Bool { true }
    var evenScaleLimits: ClosedRange<Double> { parameterScaleLimits }
    func parameterStretching(_ axis: DesignLocalAxis) -> DesignShapeParameterID? {
        axis == .y && parameterSchema.contains { $0.id == .height } ? .height : nil
    }

    /// Even scaling limits set by the range of each parameter on its own.
    var parameterScaleLimits: ClosedRange<Double> {
        var smallest = 0.0
        var largest = Double.infinity
        for parameter in parameterSchema {
            guard let value = parameterValue(for: parameter.id) else { continue }
            smallest = max(smallest, parameter.min / value)
            largest = min(largest, parameter.max / value)
        }
        // The current size is valid, so 1 is always inside.
        return min(smallest, 1)...max(largest, 1)
    }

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
        if DesignOrientation.isUpright(orientation) {
            return localBounds.center.y - localBounds.min.y
        }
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
/// Future passes add cases (e.g. `.lShape`, `.model(DesignModelRef)`).
nonisolated enum DesignShape: Equatable, Hashable, Sendable {
    case box(DesignDimensions)
    case cylinder(DesignCylinderDimensions)
    case sphere(DesignSphereDimensions)
    case cone(DesignConeDimensions)
    /// Square or triangular pyramid; `kind` follows `baseSides`.
    case pyramid(DesignPyramidDimensions)
    case triangularPrism(DesignTriangularPrismDimensions)
    case torus(DesignTorusDimensions)

    var definition: any DesignShapeDefinition {
        switch self {
        case .box(let dimensions):
            return DesignBoxShape(dimensions: dimensions)
        case .cylinder(let dimensions):
            return DesignCylinderShape(dimensions: dimensions)
        case .sphere(let dimensions):
            return DesignSphereShape(dimensions: dimensions)
        case .cone(let dimensions):
            return DesignConeShape(dimensions: dimensions)
        case .pyramid(let dimensions):
            return DesignPyramidShape(dimensions: dimensions)
        case .triangularPrism(let dimensions):
            return DesignTriangularPrismShape(dimensions: dimensions)
        case .torus(let dimensions):
            return DesignTorusShape(dimensions: dimensions)
        }
    }

    var kind: DesignShapeKind { definition.kind }
    var parameterSchema: [DesignShapeParameterDescriptor] { definition.parameterSchema }
    var localBounds: DesignLocalBounds { definition.localBounds }
    var boundingDimensions: DesignDimensions { definition.boundingDimensions }
    var meshDescriptor: DesignShapeMesh { definition.meshDescriptor }
    var localEdgeSegments: [DesignEdgeSegment] { definition.localEdgeSegments }
    var localLabelSegments: [DesignEdgeSegment] { definition.localLabelSegments }
    var localSupportPoints: [SIMD3<Float>] { definition.localSupportPoints }
    var snapFeatures: DesignSnapFeatures { definition.snapFeatures }
    var hasCurvedWall: Bool { definition.hasCurvedWall }
    var collidesAsOrientedBox: Bool { definition.collidesAsOrientedBox }
    var containsItsSmallerSizes: Bool { definition.containsItsSmallerSizes }
    var evenScaleLimits: ClosedRange<Double> { definition.evenScaleLimits }
    func parameterStretching(_ axis: DesignLocalAxis) -> DesignShapeParameterID? { definition.parameterStretching(axis) }

    func parameterValue(for id: DesignShapeParameterID) -> Double? {
        definition.parameterValue(for: id)
    }

    /// Returns a new `DesignShape` with `id` updated to `value` (in metres), or `nil` if invalid.
    func updatingParameter(id: DesignShapeParameterID, value: Double) -> DesignShape? {
        definition.updatingParameter(id: id, value: value)
    }

    /// Multiplies every parameter by `factor`, which must be within `evenScaleLimits`.
    func evenlyScaled(by factor: Double) -> DesignShape? {
        parameterSchema.reduce(self as DesignShape?) { shape, parameter in
            guard let value = parameterValue(for: parameter.id) else { return nil }
            // At a limit, rounding could land just outside the range.
            let scaled = min(parameter.max, max(parameter.min, value * factor))
            return shape?.updatingParameter(id: parameter.id, value: scaled)
        }
    }

    func compactSummary(unit: DesignInputUnit, locale: Locale = .current) -> String {
        definition.compactSummary(unit: unit, locale: locale)
    }

    func accessibilityLabel(formatDistance: (Double) -> String) -> String {
        definition.accessibilityLabel(formatDistance: formatDistance)
    }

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
