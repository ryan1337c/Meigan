//
//  DesignCollisionTypes.swift
//  Meigan
//
//  Pure value types and hysteresis state machine for Design Mode placement fit checks.
//

import Foundation
import simd

/// Oriented bounding volume for a candidate or placed Design Item, rotated about its center.
nonisolated struct DesignPlacementVolume: Equatable, Sendable {
    /// Clearance above the supporting surface ignored during scene collision checks (1.5 cm).
    static let supportingSurfaceMarginMeters: Float = 0.015
    /// Inward shrink per face when testing overlap against already-placed Design Items (0.5 mm).
    /// Small enough that a tilted corner cannot visibly sit inside a neighbor, but still
    /// allows flush side-by-side and stacked placement (touching faces count as clear).
    static let placedItemOverlapToleranceMeters: Float = 0.0005

    /// Center minus `localBounds.center.y` along world `+Y` (see `DesignItem.basePosition`).
    let basePosition: SIMD3<Float>
    let orientation: simd_quatf
    let shape: DesignShape

    var pose: DesignItemPose { DesignItemPose(self) }

    var axisX: SIMD3<Float> { simd_act(orientation, SIMD3<Float>(1, 0, 0)) }
    var axisY: SIMD3<Float> { simd_act(orientation, SIMD3<Float>(0, 1, 0)) }
    var axisZ: SIMD3<Float> { simd_act(orientation, SIMD3<Float>(0, 0, 1)) }

    var halfExtents: SIMD3<Float> { shape.localBounds.halfExtents }
    var halfWidth: Float { halfExtents.x }
    var halfHeight: Float { halfExtents.y }
    var halfDepth: Float { halfExtents.z }

    var center: SIMD3<Float> {
        shape.worldCenter(at: pose)
    }

    var renderOrigin: SIMD3<Float> {
        shape.renderOrigin(at: pose)
    }

    var yaw: Float { DesignOrientation.euler(of: orientation).yaw }
    var isUpright: Bool { DesignOrientation.isUpright(orientation) }

    /// Distance from the bounding-box center down to the lowest rotated support point (`halfHeight` when upright).
    var verticalHalfExtent: Float { shape.verticalHalfExtent(rotatedBy: orientation) }

    /// World height of the lowest rotated point.
    var lowestY: Float { center.y - verticalHalfExtent }

    /// Full-size oriented box for this volume.
    var obb: DesignOBB {
        DesignOBB(center: center, axisX: axisX, axisY: axisY, axisZ: axisZ, halfExtents: halfExtents)
    }

    init(basePosition: SIMD3<Float>, orientation: simd_quatf, shape: DesignShape) {
        self.basePosition = basePosition
        self.orientation = DesignOrientation.sanitized(orientation)
        self.shape = shape
    }

    /// Upright volume turned `yaw` radians around world `+Y`.
    init(basePosition: SIMD3<Float>, yaw: Float, shape: DesignShape) {
        self.init(basePosition: basePosition, orientation: DesignOrientation.upright(yaw: yaw), shape: shape)
    }

    init(basePosition: SIMD3<Float>, orientation: simd_quatf, dimensions: DesignDimensions) {
        self.init(basePosition: basePosition, orientation: orientation, shape: .box(dimensions))
    }

    /// Upright box volume turned `yaw` radians around world `+Y`.
    init(basePosition: SIMD3<Float>, yaw: Float, dimensions: DesignDimensions) {
        self.init(basePosition: basePosition, orientation: DesignOrientation.upright(yaw: yaw), shape: .box(dimensions))
    }

    init(item: DesignItem) {
        self.init(basePosition: item.basePosition, orientation: item.orientation, shape: item.shape)
    }

    /// World-space AABB enclosing this volume (for fast anchor-bounds culling).
    var worldAABB: (min: SIMD3<Float>, max: SIMD3<Float>) { obb.worldAABB }

    /// OBB that ignores the `margin` band just above the supporting surface so the floor/table
    /// never triggers a hit. Upright: trimmed from below. Tilted: raised by `margin`, so the
    /// lowest corner or edge clears the support. Returns `nil` if the item is shorter than `margin`.
    func trimmedForSceneCollision(margin: Float = supportingSurfaceMarginMeters) -> DesignOBB? {
        let h = shape.localBounds.extents.y
        let trimmedHeight = h - margin
        guard trimmedHeight > 1e-4 else { return nil }
        guard isUpright else {
            return obb.translated(by: SIMD3<Float>(0, margin, 0))
        }
        let trimmedCenter = basePosition + SIMD3<Float>(
            shape.localBounds.center.x,
            margin + trimmedHeight * 0.5,
            shape.localBounds.center.z
        )
        return DesignOBB(
            center: trimmedCenter,
            axisX: axisX,
            axisY: axisY,
            axisZ: axisZ,
            halfExtents: SIMD3<Float>(halfWidth, trimmedHeight * 0.5, halfDepth)
        )
    }

    /// Shape collision volume with the `margin` band above the supporting surface cleared.
    /// Oriented boxes keep their exact upright bottom-trim / tilted raise; compound boxes
    /// and convex hulls are raised by `margin` along world `+Y`.
    func trimmedCollisionVolume(margin: Float = supportingSurfaceMarginMeters) -> DesignCollisionVolume? {
        guard shape.localBounds.extents.y - margin > 1e-4 else { return nil }
        switch shape.collisionVolume(at: pose) {
        case .orientedBox:
            return trimmedForSceneCollision(margin: margin).map { .orientedBox($0) }
        case .compoundBoxes(let boxes):
            return .compoundBoxes(boxes.map { $0.translated(by: SIMD3<Float>(0, margin, 0)) })
        case .convexHull(let hull):
            return .convexHull(hull.translated(by: SIMD3<Float>(0, margin, 0)))
        case .compoundHulls(let hulls):
            return .compoundHulls(hulls.map { $0.translated(by: SIMD3<Float>(0, margin, 0)) })
        }
    }

    /// Slightly shrunk OBB for placed-item overlap checks so flush side-by-side placement is permitted.
    func shrunkForItemOverlap(tolerance: Float = placedItemOverlapToleranceMeters) -> DesignOBB {
        obb.inset(by: tolerance)
    }
}

/// 3D oriented bounding box with orthonormal world axes.
nonisolated struct DesignOBB: Equatable, Sendable {
    let center: SIMD3<Float>
    let axisX: SIMD3<Float>
    let axisY: SIMD3<Float>
    let axisZ: SIMD3<Float>
    let halfExtents: SIMD3<Float>

    init(
        center: SIMD3<Float>,
        axisX: SIMD3<Float>,
        axisY: SIMD3<Float> = SIMD3<Float>(0, 1, 0),
        axisZ: SIMD3<Float>,
        halfExtents: SIMD3<Float>
    ) {
        self.center = center
        self.axisX = axisX
        self.axisY = axisY
        self.axisZ = axisZ
        self.halfExtents = halfExtents
    }

    func toLocal(_ worldPoint: SIMD3<Float>) -> SIMD3<Float> {
        let d = worldPoint - center
        return SIMD3<Float>(simd_dot(d, axisX), simd_dot(d, axisY), simd_dot(d, axisZ))
    }

    /// Radius of the box projected onto `direction` (unit or not; scales with its length).
    func projectedRadius(onto direction: SIMD3<Float>) -> Float {
        abs(simd_dot(axisX, direction)) * halfExtents.x
            + abs(simd_dot(axisY, direction)) * halfExtents.y
            + abs(simd_dot(axisZ, direction)) * halfExtents.z
    }

    /// Half-size of the world AABB along world X, Y, Z.
    var worldHalfExtents: SIMD3<Float> {
        SIMD3<Float>(
            projectedRadius(onto: SIMD3<Float>(1, 0, 0)),
            projectedRadius(onto: SIMD3<Float>(0, 1, 0)),
            projectedRadius(onto: SIMD3<Float>(0, 0, 1))
        )
    }

    var worldAABB: (min: SIMD3<Float>, max: SIMD3<Float>) {
        let ext = worldHalfExtents
        return (min: center - ext, max: center + ext)
    }

    /// The eight corners in world space.
    var corners: [SIMD3<Float>] {
        var result: [SIMD3<Float>] = []
        result.reserveCapacity(8)
        for sx: Float in [-1, 1] {
            for sy: Float in [-1, 1] {
                for sz: Float in [-1, 1] {
                    result.append(center
                        + axisX * (sx * halfExtents.x)
                        + axisY * (sy * halfExtents.y)
                        + axisZ * (sz * halfExtents.z))
                }
            }
        }
        return result
    }
}

/// A bounded vertical plane extracted from an ARKit vertical `ARPlaneAnchor`.
/// `normal` is unit-length in XZ and oriented toward the camera (clear) side.
nonisolated struct DesignWallPlane: Equatable, Sendable {
    /// Thickness of the collision slab extruded along the wall normal (2.5 cm).
    static let slabThicknessMeters: Float = 0.025
    /// Extra downward reach below an item's base so a wall meets the floor or baseboard.
    static let downwardMarginMeters: Float = 0.02

    let center: SIMD3<Float>
    /// Unit normal pointing toward the camera / clear side.
    let normal: SIMD3<Float>
    /// Unit tangent along the plane's width axis.
    let tangentU: SIMD3<Float>
    /// Unit tangent along the plane's height axis.
    let tangentV: SIMD3<Float>
    let halfWidth: Float
    let halfHeight: Float

    /// Signed distance from `point` to this wall plane (`> 0` is clear/camera side, `< 0` is past wall).
    func signedDistance(to point: SIMD3<Float>) -> Float {
        simd_dot(point - center, normal)
    }

    /// Four world-space corners of the bounded vertical rectangle in CCW order.
    var corners: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>) {
        let u = tangentU * halfWidth
        let v = tangentV * halfHeight
        return (
            center - u - v,
            center + u - v,
            center + u + v,
            center - u + v
        )
    }
}

/// Result of a Design Mode placement fit check.
nonisolated enum DesignFitResult: Equatable, Sendable {
    case valid
    case blockedWhole
    case blockedByWalls([DesignWallPlane])

    var isValid: Bool {
        if case .valid = self { return true }
        return false
    }
}

/// Throttles fit checks (~18 Hz) and enforces a 150 ms hold before flipping valid ↔ blocked.
nonisolated struct DesignFitHysteresis: Equatable, Sendable {
    let checkInterval: TimeInterval
    let flipHoldDuration: TimeInterval

    private(set) var hasInitialSample = false
    private(set) var committedResult: DesignFitResult = .valid
    private var lastCheckTime: TimeInterval?
    private var pendingFlipStart: TimeInterval?

    init(checkInterval: TimeInterval = 0.055, flipHoldDuration: TimeInterval = 0.15) {
        self.checkInterval = checkInterval
        self.flipHoldDuration = flipHoldDuration
    }

    mutating func reset() {
        hasInitialSample = false
        committedResult = .valid
        lastCheckTime = nil
        pendingFlipStart = nil
    }

    func shouldEvaluate(at now: TimeInterval) -> Bool {
        guard hasInitialSample, let lastCheckTime else { return true }
        return (now - lastCheckTime) >= checkInterval
    }

    /// Records a raw fit result at `now` and returns the debounced `DesignFitResult`.
    @discardableResult
    mutating func record(_ rawResult: DesignFitResult, at now: TimeInterval) -> DesignFitResult {
        lastCheckTime = now

        guard hasInitialSample else {
            hasInitialSample = true
            committedResult = rawResult
            pendingFlipStart = nil
            return committedResult
        }

        if rawResult.isValid == committedResult.isValid {
            pendingFlipStart = nil
            // Keep wall-split geometry live while staying in the blocked state.
            committedResult = rawResult
            return committedResult
        }

        if let flipStart = pendingFlipStart {
            if (now - flipStart) >= flipHoldDuration {
                committedResult = rawResult
                pendingFlipStart = nil
            }
        } else {
            pendingFlipStart = now
        }

        return committedResult
    }
}
