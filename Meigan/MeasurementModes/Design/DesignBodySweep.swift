//
//  DesignBodySweep.swift
//  Meigan
//
//  Moves a dragged body in a straight line until the first of its parts meets an obstacle.
//  Each part is swept in strides that suit its own size, so a thin leg cannot skip through a
//  wall and a wide tabletop is not checked more often than it needs.
//

import Foundation
import simd

/// Offsets are measured from the pose of `body`, which is assumed to be clear.
nonisolated struct DesignBodySweep {
    /// Rounds allowed for parts to agree on one stopping point before giving up on the move.
    private static let maxSettleRounds = 8

    let body: DesignDragBody
    private let origins: [DesignPlacementVolume]
    private let walls: [DesignWallPlane]
    private let isRoughlyValidVolume: (DesignPlacementVolume) -> Bool
    private let isFullyValidVolume: (DesignPlacementVolume) -> Bool

    /// `isRoughlyValid` is the cheap walls-and-items test; `isFullyValid` adds the scene mesh.
    init(
        body: DesignDragBody,
        walls: [DesignWallPlane],
        isRoughlyValid: @escaping (DesignPlacementVolume) -> Bool,
        isFullyValid: @escaping (DesignPlacementVolume) -> Bool
    ) {
        self.body = body
        self.origins = body.volumes
        self.walls = walls
        self.isRoughlyValidVolume = isRoughlyValid
        self.isFullyValidVolume = isFullyValid
    }

    /// True when `moved` (the same parts, in the same order) is clear and no part has crossed a
    /// wall it started in front of.
    func isFullyValid(_ moved: DesignDragBody) -> Bool {
        zip(origins, moved.volumes).allSatisfy { origin, volume in
            !DesignWallCollision.crossesStartSide(from: origin, to: volume, walls: walls)
                && isFullyValidVolume(volume)
        }
    }

    /// Furthest offset along `travel` that every part can reach, and the index of the part that
    /// stopped it (`nil` when the whole distance is clear).
    func furthestValid(
        from start: SIMD3<Float>,
        by travel: SIMD3<Float>
    ) -> (offset: SIMD3<Float>, blockedPart: Int?) {
        var reach = travel
        var blockedPart: Int?
        for part in origins.indices {
            guard let shorter = blockedTravel(of: part, from: start, by: reach) else { continue }
            reach = shorter
            blockedPart = part
        }

        // Parts swept before the last stop were sampled at other points, so check them there too.
        if blockedPart != nil, origins.count > 1 {
            var rounds = 0
            while let part = origins.indices.first(where: { !isFullyValid(part: $0, at: start + reach) }) {
                rounds += 1
                guard rounds <= Self.maxSettleRounds,
                      let shorter = blockedTravel(of: part, from: start, by: reach)
                else { return (start, part) }
                reach = shorter
                blockedPart = part
            }
        }
        return (start + reach, blockedPart)
    }

    // MARK: - Private

    /// How far along `travel` one part gets before it is blocked, or `nil` if it never is.
    /// Samples every stride with the full test, then searches only the first blocked stride.
    private func blockedTravel(
        of part: Int,
        from start: SIMD3<Float>,
        by travel: SIMD3<Float>
    ) -> SIMD3<Float>? {
        let distance = simd_length(travel)
        guard distance > 1e-6 else {
            return isFullyValid(part: part, at: start) ? nil : .zero
        }

        let item = body.parts[part]
        let stride = DesignManipulationSolver.maxDragSubstep(for: item.shape, isUpright: item.isUpright)
        let steps = max(1, Int(ceil(distance / max(stride, 1e-4))))
        var reached: Float = 0
        for step in 1...steps {
            let next = Float(step) / Float(steps)
            let isRough = isRoughlyValid(part: part, at: start + travel * next)
            if isRough, isFullyValid(part: part, at: start + travel * next) {
                reached = next
                continue
            }
            let roughContact = isRough ? next : furthestFraction(from: reached, to: next) {
                isRoughlyValid(part: part, at: start + travel * $0)
            }
            if isFullyValid(part: part, at: start + travel * roughContact) {
                return travel * roughContact
            }
            return travel * furthestFraction(from: reached, to: roughContact) {
                isFullyValid(part: part, at: start + travel * $0)
            }
        }
        return nil
    }

    /// Largest fraction found valid between a valid one and a blocked one.
    private func furthestFraction(from valid: Float, to blocked: Float, isValid: (Float) -> Bool) -> Float {
        var valid = valid
        var blocked = blocked
        for _ in 0..<DesignManipulationSolver.binarySearchSteps {
            let middle = (valid + blocked) * 0.5
            if isValid(middle) { valid = middle } else { blocked = middle }
        }
        return valid
    }

    private func isRoughlyValid(part: Int, at offset: SIMD3<Float>) -> Bool {
        isValid(part: part, at: offset, isRoughlyValidVolume)
    }

    private func isFullyValid(part: Int, at offset: SIMD3<Float>) -> Bool {
        isValid(part: part, at: offset, isFullyValidVolume)
    }

    private func isValid(
        part: Int,
        at offset: SIMD3<Float>,
        _ test: (DesignPlacementVolume) -> Bool
    ) -> Bool {
        let origin = origins[part]
        let volume = DesignPlacementVolume(
            basePosition: origin.basePosition + offset,
            orientation: origin.orientation,
            shape: origin.shape
        )
        return !DesignWallCollision.crossesStartSide(from: origin, to: volume, walls: walls) && test(volume)
    }
}
