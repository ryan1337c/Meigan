//
//  DesignDragTarget.swift
//  Meigan
//
//  Where the finger points at a given surface height. A support decision compares each
//  candidate surface with the item placed under the finger *at that surface's height*, so
//  the target for a surface does not change when the item itself climbs or drops (no
//  parallax feedback between the floor and the top of another item).
//

import Foundation
import simd

nonisolated struct DesignDragTarget: Sendable {
    private let rayOrigin: SIMD3<Float>?
    private let rayDirection: SIMD3<Float>?
    private let grabOffsetXZ: SIMD2<Float>
    /// Used when the ray misses a height (or for a fixed target).
    private let fallbackXZ: SIMD2<Float>

    /// Finger ray plus grab offset; `fallbackXZ` is the target at the item's current height.
    init(
        rayOrigin: SIMD3<Float>,
        rayDirection: SIMD3<Float>,
        grabOffsetXZ: SIMD2<Float>,
        fallbackXZ: SIMD2<Float>
    ) {
        self.rayOrigin = rayOrigin
        self.rayDirection = rayDirection
        self.grabOffsetXZ = grabOffsetXZ
        self.fallbackXZ = fallbackXZ
    }

    /// The same XZ at every height.
    init(fixedXZ: SIMD2<Float>) {
        rayOrigin = nil
        rayDirection = nil
        grabOffsetXZ = .zero
        fallbackXZ = fixedXZ
    }

    /// Raw finger-ray intersection with the horizontal plane at `heightY` (without `grabOffsetXZ`).
    /// Returns `nil` for fixed-XZ targets or when the ray does not hit `heightY`.
    func rawXZ(atY heightY: Float) -> SIMD2<Float>? {
        guard let rayOrigin, let rayDirection,
              let hit = DesignManipulationSolver.rayPlaneIntersection(
                rayOrigin: rayOrigin,
                rayDirection: rayDirection,
                planeY: heightY
              )
        else { return nil }
        return SIMD2<Float>(hit.x, hit.z)
    }

    /// Item base XZ under the finger on a horizontal plane at `heightY`.
    func xz(atY heightY: Float) -> SIMD2<Float> {
        guard let raw = rawXZ(atY: heightY) else { return fallbackXZ }
        return raw + grabOffsetXZ
    }

    /// Copy of this target using a different `grabOffsetXZ` (e.g. after re-anchoring on climb).
    func with(grabOffsetXZ newOffset: SIMD2<Float>) -> DesignDragTarget {
        guard let rayOrigin, let rayDirection else { return self }
        return DesignDragTarget(
            rayOrigin: rayOrigin,
            rayDirection: rayDirection,
            grabOffsetXZ: newOffset,
            fallbackXZ: fallbackXZ - grabOffsetXZ + newOffset
        )
    }
}

/// Short lock after a support change: the drag cannot switch straight back to the support it
/// just left until the finger travels ~2 cm (measured at the change height) or ~150 ms pass.
nonisolated struct DesignSupportChangeLock: Sendable {
    static let travelMeters: Float = 0.02
    static let duration: TimeInterval = 0.15

    let previous: DesignSupportID
    let referenceY: Float
    let fingerXZ: SIMD2<Float>
    let time: TimeInterval

    func blocksReturn(to id: DesignSupportID, target: DesignDragTarget, now: TimeInterval) -> Bool {
        guard id == previous else { return false }
        if now - time >= Self.duration { return false }
        return simd_distance(target.xz(atY: referenceY), fingerXZ) < Self.travelMeters
    }
}
