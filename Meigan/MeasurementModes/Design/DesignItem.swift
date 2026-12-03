//
//  DesignItem.swift
//  Meigan
//
//  Pure value types and placement geometry helpers for Design Items.
//  Independent of RealityKit meshes so Pass 2b / Pass 3 can manipulate items cleanly.
//

import Foundation
import simd

/// A local- or world-space edge segment used for shape wireframes and billboarded dimension labels.
nonisolated struct DesignEdgeSegment: Equatable, Sendable {
    let start: SIMD3<Float>
    let end: SIMD3<Float>
    let lengthMeters: Double

    init(start: SIMD3<Float>, end: SIMD3<Float>, lengthMeters: Double) {
        self.start = start
        self.end = end
        self.lengthMeters = lengthMeters
    }

    init(start: SIMD3<Float>, end: SIMD3<Float>) {
        self.init(start: start, end: end, lengthMeters: Double(simd_distance(start, end)))
    }
}

/// A virtual object placed in the AR scene during Design Mode.
nonisolated struct DesignItem: Identifiable, Equatable, Sendable {
    /// Minimum `+Y` component of a unit surface normal to qualify as an upward horizontal surface (~32° tolerance).
    static let minHorizontalNormalY: Float = 0.85

    let id: UUID
    let shape: DesignShape
    /// The item's center minus `height / 2` along world `+Y`. For an upright item this is
    /// the base centre resting on the support; rotation always pivots about the center.
    let basePosition: SIMD3<Float>
    /// Full 3D orientation (pitch / yaw / roll). Upright items rotate only about world `+Y`.
    let orientation: simd_quatf
    /// Unit surface normal recorded from the placement raycast hit.
    let planeNormal: SIMD3<Float>

    init(
        id: UUID = UUID(),
        shape: DesignShape,
        basePosition: SIMD3<Float>,
        orientation: simd_quatf,
        planeNormal: SIMD3<Float>
    ) {
        self.id = id
        self.shape = shape
        self.basePosition = basePosition
        self.orientation = DesignOrientation.sanitized(orientation)
        let len = simd_length(planeNormal)
        self.planeNormal = (len > 1e-6 && planeNormal.x.isFinite && planeNormal.y.isFinite && planeNormal.z.isFinite)
            ? planeNormal / len
            : SIMD3<Float>(0, 1, 0)
    }

    /// Upright item turned `yaw` radians around world `+Y` (`yaw = 0` faces local `+Z` toward world `+Z`).
    init(
        id: UUID = UUID(),
        shape: DesignShape,
        basePosition: SIMD3<Float>,
        yaw: Float,
        planeNormal: SIMD3<Float>
    ) {
        self.init(
            id: id,
            shape: shape,
            basePosition: basePosition,
            orientation: DesignOrientation.upright(yaw: yaw),
            planeNormal: planeNormal
        )
    }

    /// Convenience initializer for a box item from validated W×D×H dimensions.
    init(
        id: UUID = UUID(),
        dimensions: DesignDimensions,
        basePosition: SIMD3<Float>,
        orientation: simd_quatf,
        planeNormal: SIMD3<Float>
    ) {
        self.init(
            id: id,
            shape: .box(dimensions),
            basePosition: basePosition,
            orientation: orientation,
            planeNormal: planeNormal
        )
    }

    /// Convenience initializer for an upright box item from validated W×D×H dimensions.
    init(
        id: UUID = UUID(),
        dimensions: DesignDimensions,
        basePosition: SIMD3<Float>,
        yaw: Float,
        planeNormal: SIMD3<Float>
    ) {
        self.init(
            id: id,
            shape: .box(dimensions),
            basePosition: basePosition,
            yaw: yaw,
            planeNormal: planeNormal
        )
    }

    /// Heading around world `+Y` (the yaw of the pitch / yaw / roll decomposition).
    var yaw: Float { DesignOrientation.euler(of: orientation).yaw }

    var worldOrientation: simd_quatf { orientation }

    /// Center of the item's bounding box in world space: the rotation pivot.
    var centerPosition: SIMD3<Float> {
        shape.worldCenter(at: pose)
    }

    /// Where the visual root sits: the local base centre after rotating about the center.
    var renderOrigin: SIMD3<Float> {
        shape.renderOrigin(at: pose)
    }

    /// World-space dimension label segments derived from `shape.localLabelSegments`.
    var worldLabelSegments: [DesignEdgeSegment] {
        let rot = worldOrientation
        let origin = renderOrigin
        return shape.localLabelSegments.map { segment in
            DesignEdgeSegment(
                start: origin + simd_act(rot, segment.start),
                end: origin + simd_act(rot, segment.end),
                lengthMeters: segment.lengthMeters
            )
        }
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
