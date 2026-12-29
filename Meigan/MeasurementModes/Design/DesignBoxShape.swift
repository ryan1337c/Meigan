//
//  DesignBoxShape.swift
//  Meigan
//
//  Axis-aligned box implementation of `DesignShapeDefinition` in base-center local space
//  (Width = X, Depth = Z, Height = Y in [0, height]).
//

import Foundation
import simd

nonisolated struct DesignBoxShape: DesignShapeDefinition, Equatable, Hashable, Sendable {
    let dimensions: DesignDimensions

    var kind: DesignShapeKind { .box }
    var collidesAsOrientedBox: Bool { true }

    var parameterSchema: [DesignShapeParameterDescriptor] {
        [
            DesignShapeParameterDescriptor(
                id: .width,
                label: DesignShapeParameterID.width.label,
                unit: .length,
                min: DesignDimensions.minMeters,
                max: DesignDimensions.maxMeters
            ),
            DesignShapeParameterDescriptor(
                id: .depth,
                label: DesignShapeParameterID.depth.label,
                unit: .length,
                min: DesignDimensions.minMeters,
                max: DesignDimensions.maxMeters
            ),
            DesignShapeParameterDescriptor(
                id: .height,
                label: DesignShapeParameterID.height.label,
                unit: .length,
                min: DesignDimensions.minMeters,
                max: DesignDimensions.maxMeters
            )
        ]
    }

    func parameterValue(for id: DesignShapeParameterID) -> Double? {
        switch id {
        case .width:  return dimensions.widthMeters
        case .depth:  return dimensions.depthMeters
        case .height: return dimensions.heightMeters
        default:      return nil
        }
    }

    func updatingParameter(id: DesignShapeParameterID, value: Double) -> DesignShape? {
        switch id {
        case .width:
            return DesignDimensions(
                widthMeters: value,
                depthMeters: dimensions.depthMeters,
                heightMeters: dimensions.heightMeters
            ).map { .box($0) }
        case .depth:
            return DesignDimensions(
                widthMeters: dimensions.widthMeters,
                depthMeters: value,
                heightMeters: dimensions.heightMeters
            ).map { .box($0) }
        case .height:
            return DesignDimensions(
                widthMeters: dimensions.widthMeters,
                depthMeters: dimensions.depthMeters,
                heightMeters: value
            ).map { .box($0) }
        default:
            return nil
        }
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
        let d = unit.formatForInput(meters: dimensions.depthMeters, locale: locale)
        let h = unit.formatForInput(meters: dimensions.heightMeters, locale: locale)
        return "\(w) × \(d) × \(h) \(unit.symbol)"
    }

    func accessibilityLabel(formatDistance: (Double) -> String) -> String {
        let w = formatDistance(dimensions.widthMeters)
        let d = formatDistance(dimensions.depthMeters)
        let h = formatDistance(dimensions.heightMeters)
        return "Design item, \(w) by \(d) by \(h)"
    }

    private var halfW: Float { Float(dimensions.widthMeters) * 0.5 }
    private var halfD: Float { Float(dimensions.depthMeters) * 0.5 }
    private var height: Float { Float(dimensions.heightMeters) }

    var localBounds: DesignLocalBounds {
        DesignLocalBounds(
            min: SIMD3<Float>(-halfW, 0, -halfD),
            max: SIMD3<Float>(halfW, height, halfD)
        )
    }

    var boundingDimensions: DesignDimensions { dimensions }

    var meshDescriptor: DesignShapeMesh { .unitBox }

    var localEdgeSegments: [DesignEdgeSegment] {
        let hw = halfW
        let hd = halfD
        let h = height
        return [
            // Bottom rectangle
            DesignEdgeSegment(start: SIMD3<Float>(-hw, 0, -hd), end: SIMD3<Float>( hw, 0, -hd)),
            DesignEdgeSegment(start: SIMD3<Float>( hw, 0, -hd), end: SIMD3<Float>( hw, 0,  hd)),
            DesignEdgeSegment(start: SIMD3<Float>( hw, 0,  hd), end: SIMD3<Float>(-hw, 0,  hd)),
            DesignEdgeSegment(start: SIMD3<Float>(-hw, 0,  hd), end: SIMD3<Float>(-hw, 0, -hd)),
            // Top rectangle
            DesignEdgeSegment(start: SIMD3<Float>(-hw, h, -hd), end: SIMD3<Float>( hw, h, -hd)),
            DesignEdgeSegment(start: SIMD3<Float>( hw, h, -hd), end: SIMD3<Float>( hw, h,  hd)),
            DesignEdgeSegment(start: SIMD3<Float>( hw, h,  hd), end: SIMD3<Float>(-hw, h,  hd)),
            DesignEdgeSegment(start: SIMD3<Float>(-hw, h,  hd), end: SIMD3<Float>(-hw, h, -hd)),
            // Vertical edges
            DesignEdgeSegment(start: SIMD3<Float>(-hw, 0, -hd), end: SIMD3<Float>(-hw, h, -hd)),
            DesignEdgeSegment(start: SIMD3<Float>( hw, 0, -hd), end: SIMD3<Float>( hw, h, -hd)),
            DesignEdgeSegment(start: SIMD3<Float>( hw, 0,  hd), end: SIMD3<Float>( hw, h,  hd)),
            DesignEdgeSegment(start: SIMD3<Float>(-hw, 0,  hd), end: SIMD3<Float>(-hw, h,  hd))
        ]
    }

    var localLabelSegments: [DesignEdgeSegment] {
        [
            DesignEdgeSegment(
                start: SIMD3<Float>(-halfW, 0, halfD),
                end: SIMD3<Float>(halfW, 0, halfD),
                lengthMeters: dimensions.widthMeters
            ),
            DesignEdgeSegment(
                start: SIMD3<Float>(halfW, 0, halfD),
                end: SIMD3<Float>(halfW, 0, -halfD),
                lengthMeters: dimensions.depthMeters
            ),
            DesignEdgeSegment(
                start: SIMD3<Float>(halfW, 0, halfD),
                end: SIMD3<Float>(halfW, height, halfD),
                lengthMeters: dimensions.heightMeters
            )
        ]
    }

    var localSupportPoints: [SIMD3<Float>] {
        let hw = halfW
        let hd = halfD
        let h = height
        return [
            SIMD3<Float>(-hw, 0, -hd),
            SIMD3<Float>( hw, 0, -hd),
            SIMD3<Float>( hw, 0,  hd),
            SIMD3<Float>(-hw, 0,  hd),
            SIMD3<Float>(-hw, h, -hd),
            SIMD3<Float>( hw, h, -hd),
            SIMD3<Float>( hw, h,  hd),
            SIMD3<Float>(-hw, h,  hd)
        ]
    }

    var snapFeatures: DesignSnapFeatures { .empty }

    /// Upright: the base rectangle. Tilted: the convex hull of the box's shadow on XZ.
    func footprint(at pose: DesignItemPose) -> DesignXZPolygon {
        guard pose.isUpright else {
            let corners = obb(at: pose).corners.map { SIMD2<Float>($0.x, $0.z) }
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
        .orientedBox(obb(at: pose))
    }

    private func obb(at pose: DesignItemPose) -> DesignOBB {
        let orientation = DesignOrientation.sanitized(pose.orientation)
        let halfExtents = localBounds.halfExtents
        let center = worldCenter(at: pose)
        return DesignOBB(
            center: center,
            axisX: simd_act(orientation, SIMD3<Float>(1, 0, 0)),
            axisY: simd_act(orientation, SIMD3<Float>(0, 1, 0)),
            axisZ: simd_act(orientation, SIMD3<Float>(0, 0, 1)),
            halfExtents: halfExtents
        )
    }
}
