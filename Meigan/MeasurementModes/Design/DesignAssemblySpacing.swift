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

    /// Contacts whose direction has at least this vertical share are sloped or level. Closing a gap
    /// there by moving a standing part sideways takes a much longer move than the gap itself.
    private static let slopedVerticalShare: Float = 0.5
    /// Furthest that parts may slide sideways along such a contact, at their starting size.
    private static let maxSlideMeters = DesignAssemblyConnections.connectionToleranceMeters

    private let contacts: [DesignSpacingContact]
    private let isStanding: [Bool]
    /// How readily each part moves, relative to the others.
    private let mobility: [Float]
    private let contactGuard: DesignAssemblyContactGuard

    /// - Parameter parts: The assembly before it is scaled.
    init(parts: [DesignItem]) {
        let touching = DesignAssemblyContacts(parts: parts)
        let lowestY = parts.map(\.lowestY).min() ?? 0
        isStanding = parts.map { $0.lowestY <= lowestY + Self.standingToleranceMeters }
        // By ID, so the result doesn't depend on which part is held and so comes first.
        let order = parts.indices.sorted { parts[$0].id.uuidString < parts[$1].id.uuidString }
        let hulls = parts.map(DesignPartHulls.init)
        let unordered = order.indices.flatMap { position in
            order[(position + 1)...]
                .filter { touching.areTouching(parts[order[position]].id, parts[$0].id) }
                .flatMap { DesignSpacingContact.all(between: order[position], and: $0, in: hulls) }
        }
        let steps = Self.stepsFromSupport(isStanding: isStanding, contacts: unordered)
        mobility = steps.map { powf(Self.mobilityPerStep, Float($0)) }
        // From the support outwards, so each part settles against one that already has.
        contacts = unordered.enumerated().sorted { a, b in
            (steps[a.element.first] + steps[a.element.second], a.offset) < (steps[b.element.first] + steps[b.element.second], b.offset)
        }.map(\.element)
        contactGuard = DesignAssemblyContactGuard(parts: parts, contacts: touching)
    }

    /// `scaled` with its parts moved to stay in touch, or `nil` if they can't all do so.
    /// - Parameter scaled: The parts given at the start, evenly scaled by `factor`.
    func settled(_ scaled: DesignRigidBody, factor: Float) -> DesignRigidBody? {
        // The parts as they were given, exactly.
        guard factor != 1 else { return scaled }
        guard let offsets = offsets(factor: factor, lowestYs: scaled.parts.map(\.lowestY)) else { return nil }
        guard slidesAreShort(offsets, factor: factor) else { return nil }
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
                let change = excess > 0 ? -excess : max(0, contact.smallestGap - gap)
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

    /// False if closing a small gap made a leaning part slide visibly along what it leans on.
    private func slidesAreShort(_ offsets: [SIMD3<Float>], factor: Float) -> Bool {
        contacts.allSatisfy { contact in
            guard abs(contact.direction.y) >= Self.slopedVerticalShare else { return true }
            let move = offsets[contact.second] - offsets[contact.first]
            return simd_length(SIMD2(move.x, move.z)) <= Self.maxSlideMeters * factor
        }
    }

    private func movable(_ direction: SIMD3<Float>, part: Int) -> SIMD3<Float> {
        (isStanding[part] ? SIMD3<Float>(direction.x, 0, direction.z) : direction) * mobility[part]
    }

    /// For each part, how many contacts lie between it and a part standing on the support.
    private static func stepsFromSupport(isStanding: [Bool], contacts: [DesignSpacingContact]) -> [Int] {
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
}

private nonisolated extension DesignRigidBody {
    /// - Parameter offsets: One for each part, in order.
    func moved(by offsets: [SIMD3<Float>]) -> DesignRigidBody {
        var remaining = offsets[...]
        return replacingParts { $0.with(basePosition: $0.basePosition + (remaining.popFirst() ?? .zero)) } ?? self
    }
}
