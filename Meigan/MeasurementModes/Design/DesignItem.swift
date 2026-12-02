//
//  DesignItem.swift
//  Meigan
//
//  Pure value types and placement geometry helpers for Design Items.
//  Independent of RealityKit meshes so Pass 2b / Pass 3 can manipulate items cleanly.
//

import Foundation
import simd

/// Geometry source for a placed Design Item (`.box` in Pass 2; `.catalog` in later passes).
nonisolated enum DesignItemKind: Equatable, Hashable, Sendable {
    case box
}

/// A world-space edge segment used to position and billboard a dimension readout label.
nonisolated struct DesignEdgeSegment: Equatable, Sendable {
    let start: SIMD3<Float>
    let end: SIMD3<Float>
    let lengthMeters: Double
}

/// The three canonical edge segments (Width, Depth, Height) of a placed Design Item.
nonisolated struct DesignItemEdgeSegments: Equatable, Sendable {
    let width: DesignEdgeSegment
    let depth: DesignEdgeSegment
    let height: DesignEdgeSegment

    var all: [DesignEdgeSegment] { [width, depth, height] }
}

/// A virtual object placed in the AR scene during Design Mode.
nonisolated struct DesignItem: Identifiable, Equatable, Sendable {
    /// Minimum `+Y` component of a unit surface normal to qualify as an upward horizontal surface (~32° tolerance).
    static let minHorizontalNormalY: Float = 0.85

    let id: UUID
    let kind: DesignItemKind
    let dimensions: DesignDimensions
    /// World-space center of the item's base resting on the supporting surface.
    let basePosition: SIMD3<Float>
    /// Rotation around world `+Y` (radians), where `yaw = 0` faces local `+Z` toward world `+Z`.
    let yaw: Float
    /// Unit surface normal recorded from the placement raycast hit.
    let planeNormal: SIMD3<Float>

    init(
        id: UUID = UUID(),
        kind: DesignItemKind = .box,
        dimensions: DesignDimensions,
        basePosition: SIMD3<Float>,
        yaw: Float,
        planeNormal: SIMD3<Float>
    ) {
        self.id = id
        self.kind = kind
        self.dimensions = dimensions
        self.basePosition = basePosition
        self.yaw = yaw
        let len = simd_length(planeNormal)
        self.planeNormal = (len > 1e-6 && planeNormal.x.isFinite && planeNormal.y.isFinite && planeNormal.z.isFinite)
            ? planeNormal / len
            : SIMD3<Float>(0, 1, 0)
    }

    /// Upright orientation around world `+Y`.
    var worldOrientation: simd_quatf {
        simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
    }

    /// Center of the item's bounding box in world space (base offset by `height / 2` along `+Y`).
    var centerPosition: SIMD3<Float> {
        basePosition + SIMD3<Float>(0, Float(dimensions.heightMeters) * 0.5, 0)
    }

    /// Canonical W/D/H label edges in item-local space (origin at the base center, +Y up).
    /// Midpoints of these segments are the rest poses of the billboard labels.
    var localEdgeLabelSegments: DesignItemEdgeSegments {
        let halfW = Float(dimensions.widthMeters) * 0.5
        let halfD = Float(dimensions.depthMeters) * 0.5
        let h = Float(dimensions.heightMeters)
        return DesignItemEdgeSegments(
            width: DesignEdgeSegment(
                start: SIMD3<Float>(-halfW, 0, halfD),
                end: SIMD3<Float>(halfW, 0, halfD),
                lengthMeters: dimensions.widthMeters
            ),
            depth: DesignEdgeSegment(
                start: SIMD3<Float>(halfW, 0, halfD),
                end: SIMD3<Float>(halfW, 0, -halfD),
                lengthMeters: dimensions.depthMeters
            ),
            height: DesignEdgeSegment(
                start: SIMD3<Float>(halfW, 0, halfD),
                end: SIMD3<Float>(halfW, h, halfD),
                lengthMeters: dimensions.heightMeters
            )
        )
    }

    /// World-space canonical edges for the Width (front-bottom), Depth (right-bottom),
    /// and Height (front-right vertical) billboard labels.
    var edgeLabelSegments: DesignItemEdgeSegments {
        let rot = worldOrientation
        func toWorld(_ local: SIMD3<Float>) -> SIMD3<Float> {
            basePosition + simd_act(rot, local)
        }
        func mapped(_ segment: DesignEdgeSegment) -> DesignEdgeSegment {
            DesignEdgeSegment(start: toWorld(segment.start), end: toWorld(segment.end), lengthMeters: segment.lengthMeters)
        }
        let local = localEdgeLabelSegments
        return DesignItemEdgeSegments(width: mapped(local.width), depth: mapped(local.depth), height: mapped(local.height))
    }

    /// Returns `true` when `normal` points upward within `minHorizontalNormalY` of world `+Y`.
    static func isHorizontalUpwardSurface(normal: SIMD3<Float>) -> Bool {
        guard normal.x.isFinite, normal.y.isFinite, normal.z.isFinite else { return false }
        let len = simd_length(normal)
        guard len > 1e-6 else { return false }
        return (normal.y / len) >= minHorizontalNormalY
    }

    /// Yaw around world `+Y` that aligns the item's top/bottom (front/back) edges parallel to the
    /// device screen's top and bottom edges, using the screen's world-space right (`+X`) axis
    /// (from `ARCamera.viewMatrix(for: interfaceOrientation)`).
    /// Stays non-degenerate across all pitch angles from horizon (0°) to straight down (-90°)
    /// in both portrait and landscape; holds `fallbackYaw` only if screen-right is nearly vertical.
    static func previewYawAlignedToScreen(
        screenRightWorld: SIMD3<Float>,
        fallbackYaw: Float = 0
    ) -> Float {
        let rx = screenRightWorld.x
        let rz = screenRightWorld.z
        let horizLen = hypotf(rx, rz)
        guard horizLen.isFinite, horizLen >= 0.08 else { return fallbackYaw }
        // Local +X = (cos(yaw), 0, -sin(yaw)) => cos(yaw) = rx/len, sin(yaw) = -rz/len
        return atan2f(-rz, rx)
    }

    /// Fallback yaw from camera and target world positions when no camera transform is available.
    static func previewYawFacingCamera(
        cameraPosition: SIMD3<Float>,
        targetPosition: SIMD3<Float>
    ) -> Float {
        let dx = cameraPosition.x - targetPosition.x
        let dz = cameraPosition.z - targetPosition.z
        let horizSq = dx * dx + dz * dz
        guard horizSq.isFinite, horizSq > 1e-6 else { return 0 }
        return atan2f(dx, dz)
    }
}
