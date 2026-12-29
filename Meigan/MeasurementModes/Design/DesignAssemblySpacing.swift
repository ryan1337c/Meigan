//
//  DesignAssemblySpacing.swift
//  Meigan
//
//  Keeps touching parts touching while a Design Assembly is scaled. Even scaling also scales the
//  tiny gaps and overlaps between parts, so a gap that counts as touching could grow into one
//  that doesn't. Parts are then moved by just enough to stay within the limits; sizes never change.
//  Pure geometry with no RealityKit or ARKit dependency.
//

import Foundation
import simd

nonisolated struct DesignAssemblySpacing {
    /// How far inside a limit parts are kept, so rounding can't carry them over it.
    private static let marginMeters: Float = 0.00005
    /// Distances are settled to within this.
    private static let resolutionMeters: Float = 0.000001
    /// Most assemblies settle within a few sweeps; if one hasn't by now, its parts pull against each other.
    private static let maxSweeps = 300
    /// How much more readily a part moves than the one it is attached to on the way to the support.
    /// Without this, a correction low in a tall stack takes thousands of sweeps to reach the top.
    private static let mobilityPerStep: Float = 4
    /// Below this, neither part can move along the contact.
    private static let smallestReach: Float = 0.0001
    /// Parts this close to the lowest point stand on the support and are only moved sideways.
    private static let standingToleranceMeters: Float = 0.0001

    /// One place where two parts touch.
    private struct Contact {
        let first: Int
        let second: Int
        /// Unit direction from the first part to the second.
        let direction: SIMD3<Float>
        /// Gap along `direction`; negative when the parts overlap.
        let gap: Float
        /// `nil` where another contact already holds the two parts together.
        let largestGap: Float?
        /// `nil` for parts that already overlapped too much, which simply scale.
        let smallestGap: Float?
    }

    private let contacts: [Contact]
    private let isStanding: [Bool]
    /// How readily each part moves, relative to the others.
    private let mobility: [Float]
    private let contactGuard: DesignAssemblyContactGuard

    /// - Parameter parts: The assembly before it is scaled.
    init(parts: [DesignItem]) {
        let touching = DesignAssemblyContacts(parts: parts)
        let lowestY = parts.map(\.lowestY).min() ?? 0
        isStanding = parts.map { $0.lowestY <= lowestY + Self.standingToleranceMeters }
        let unordered = parts.indices.flatMap { first in
            parts.indices.dropFirst(first + 1)
                .filter { touching.areTouching(parts[first].id, parts[$0].id) }
                .flatMap { Self.contacts(between: first, and: $0, in: parts) }
        }
        let steps = Self.stepsFromSupport(isStanding: isStanding, contacts: unordered)
        mobility = steps.map { powf(Self.mobilityPerStep, Float($0)) }
        // From the support outwards, so each part settles against one that already has.
        contacts = unordered.sorted {
            (steps[$0.first] + steps[$0.second], $0.first, $0.second) < (steps[$1.first] + steps[$1.second], $1.first, $1.second)
        }
        contactGuard = DesignAssemblyContactGuard(parts: parts, contacts: touching)
    }

    /// `scaled` with its parts moved to stay in touch, or `nil` if they can't all do so.
    /// - Parameter scaled: The parts given at the start, evenly scaled by `factor`.
    func settled(_ scaled: DesignRigidBody, factor: Float) -> DesignRigidBody? {
        guard let offsets = offsets(factor: factor, lowestYs: scaled.parts.map(\.lowestY)) else { return nil }
        guard offsets.contains(where: { $0 != .zero }) else { return scaled }
        let settled = scaled.moved(by: offsets)
        return contactGuard.allows(settled.parts) ? settled : nil
    }

    /// How far each part has to move. Goes round the contacts, putting each one right in turn,
    /// until all of them are.
    private func offsets(factor: Float, lowestYs: [Float]) -> [SIMD3<Float>]? {
        var offsets = [SIMD3<Float>](repeating: .zero, count: isStanding.count)
        let supportY = lowestYs.min() ?? 0
        for _ in 0..<Self.maxSweeps {
            var isSettled = true
            for contact in contacts {
                let gap = contact.gap * factor
                    + simd_dot(contact.direction, offsets[contact.second] - offsets[contact.first])
                let excess = contact.largestGap.map { max(0, gap - $0) } ?? 0
                let change = excess > 0 ? -excess : contact.smallestGap.map { max(0, $0 - gap) } ?? 0
                guard abs(change) > Self.resolutionMeters else { continue }
                isSettled = false

                let firstMove = movable(contact.direction, part: contact.first)
                let secondMove = movable(contact.direction, part: contact.second)
                let reach = simd_dot(firstMove, contact.direction) + simd_dot(secondMove, contact.direction)
                guard reach > Self.smallestReach else { return nil }
                offsets[contact.first] -= firstMove * (change / reach)
                offsets[contact.second] += secondMove * (change / reach)
                for part in [contact.first, contact.second] {
                    offsets[part].y = max(offsets[part].y, supportY - lowestYs[part])
                }
            }
            if isSettled { return offsets }
        }
        return nil
    }

    private func movable(_ direction: SIMD3<Float>, part: Int) -> SIMD3<Float> {
        (isStanding[part] ? SIMD3<Float>(direction.x, 0, direction.z) : direction) * mobility[part]
    }

    /// For each part, how many contacts lie between it and a part standing on the support.
    private static func stepsFromSupport(isStanding: [Bool], contacts: [Contact]) -> [Int] {
        var steps = isStanding.map { $0 ? 0 : nil }
        for step in 1...max(1, isStanding.count) {
            let reached = contacts.flatMap { contact -> [Int] in
                switch (steps[contact.first], steps[contact.second]) {
                case (step - 1, nil): return [contact.second]
                case (nil, step - 1): return [contact.first]
                default: return []
                }
            }
            guard !reached.isEmpty else { break }
            for part in reached { steps[part] = step }
        }
        return steps.map { $0 ?? 0 }
    }

    // MARK: - Finding contacts

    private static func contacts(between first: Int, and second: Int, in parts: [DesignItem]) -> [Contact] {
        let connection = DesignAssemblyConnections.connectionToleranceMeters
        let overlap = DesignPlacementVolume.placedItemOverlapToleranceMeters
        let hulls = [first, second].map { parts[$0].shape.collisionVolume(at: parts[$0].pose).convexParts }
        let separations = hulls[0].flatMap { a in
            hulls[1].compactMap { b in separation(from: a, to: b, within: connection) }
        }
        guard let nearest = separations.indices.min(by: { separations[$0].gap < separations[$1].gap }) else { return [] }
        return separations.enumerated().map { index, separation in
            // A gap too small to see stays that small.
            let limit = separation.gap <= overlap ? overlap : connection
            return Contact(
                first: first,
                second: second,
                direction: separation.direction,
                gap: separation.gap,
                largestGap: index == nearest ? max(limit - marginMeters, separation.gap) : nil,
                smallestGap: separation.gap >= -overlap - marginMeters ? min(marginMeters - overlap, separation.gap) : nil
            )
        }
    }

    private static func separation(
        from a: DesignConvexHull,
        to b: DesignConvexHull,
        within distance: Float
    ) -> (direction: SIMD3<Float>, gap: Float)? {
        let (boundsA, boundsB) = (a.worldAABB, b.worldAABB)
        guard DesignCollisionGeometry.aabbsOverlap(
            minA: boundsA.min - distance, maxA: boundsA.max + distance, minB: boundsB.min, maxB: boundsB.max
        ) else { return nil }

        // Between two corners or edges only the nearest points give the true gap; for parts that
        // meet or overlap there are none.
        let offset = DesignHullDistance.nearestOffset(from: a, to: b)
        let length = simd_length(offset)
        if length > smallestMeasurableGapMeters {
            return length <= distance ? (offset / length, length) : nil
        }
        var best: (direction: SIMD3<Float>, gap: Float)?
        for axis in DesignConvexSAT.candidateAxes(a, b) {
            let (intervalA, intervalB) = (a.projectedInterval(onto: axis), b.projectedInterval(onto: axis))
            for (direction, gap) in [(axis, intervalB.min - intervalA.max), (-axis, intervalA.min - intervalB.max)]
            where gap > best?.gap ?? -.greatestFiniteMagnitude {
                best = (direction, gap)
            }
        }
        return best
    }

    /// Nearest points closer than this don't give a reliable direction.
    private static let smallestMeasurableGapMeters: Float = 0.00001
}

private nonisolated extension DesignRigidBody {
    /// - Parameter offsets: One for each part, in order.
    func moved(by offsets: [SIMD3<Float>]) -> DesignRigidBody {
        var remaining = offsets[...]
        return replacingParts { $0.with(basePosition: $0.basePosition + (remaining.popFirst() ?? .zero)) } ?? self
    }
}
