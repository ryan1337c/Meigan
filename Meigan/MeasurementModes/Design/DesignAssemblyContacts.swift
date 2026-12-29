//
//  DesignAssemblyContacts.swift
//  Meigan
//
//  Which parts of a Design Assembly touch, and which hold up which. Worked out once on the
//  hold, like membership, so parts that meet during a resize don't become attached. Turning the
//  assembly over changes only which part holds up which.
//  Pure geometry with no RealityKit or ARKit dependency.
//

import Foundation
import simd

nonisolated struct DesignAssemblyContacts: Equatable, Sendable {
    /// Far enough to close a gap that still counts as touching, and then overlap.
    private static let liftMeters = DesignAssemblyConnections.connectionToleranceMeters + 0.001
    /// Overlap gained by a lift that is only two sides sliding along each other.
    private static let slidingOverlapMeters: Float = 0.0001

    /// For each part, the parts touching it.
    private var touching: [UUID: Set<UUID>] = [:]
    /// For each part, the parts resting directly on it.
    private var resting: [UUID: Set<UUID>] = [:]

    init(parts: [DesignItem]) {
        for (index, first) in parts.enumerated() {
            for second in parts.dropFirst(index + 1)
            where DesignAssemblyConnections.areWithin(DesignAssemblyConnections.connectionToleranceMeters, first, second) {
                touching[first.id, default: []].insert(second.id)
                touching[second.id, default: []].insert(first.id)
                if Self.rests(first, on: second) { resting[second.id, default: []].insert(first.id) }
                if Self.rests(second, on: first) { resting[first.id, default: []].insert(second.id) }
            }
        }
    }

    /// The same touching parts, with what rests on what worked out again for the way up they are now.
    func updatingSupport(for parts: [DesignItem]) -> DesignAssemblyContacts {
        var updated = self
        updated.resting = [:]
        for lower in parts {
            let resting = parts.filter { areTouching(lower.id, $0.id) && Self.rests($0, on: lower) }
            if !resting.isEmpty { updated.resting[lower.id] = Set(resting.map(\.id)) }
        }
        return updated
    }

    func areTouching(_ first: UUID, _ second: UUID) -> Bool {
        touching[first]?.contains(second) ?? false
    }

    /// Everything resting on `ids`, directly or through other parts, without `ids` themselves.
    func parts(restingOn ids: Set<UUID>) -> Set<UUID> {
        var found = ids
        var frontier = Array(ids)
        while let current = frontier.popLast() {
            let added = resting[current, default: []].subtracting(found)
            found.formUnion(added)
            frontier.append(contentsOf: added)
        }
        return found.subtracting(ids)
    }

    /// A part rests on another when lifting that one would push into it. This also holds for
    /// contacts that aren't flat, such as a ball sitting in a ring.
    private static func rests(_ upper: DesignItem, on lower: DesignItem) -> Bool {
        let lifted = lower.with(basePosition: lower.basePosition + SIMD3<Float>(0, liftMeters, 0))
        let before = DesignPlacedItemOverlap.penetrationDepth(DesignPlacementVolume(item: lower), upper)
        let after = DesignPlacedItemOverlap.penetrationDepth(DesignPlacementVolume(item: lifted), upper)
        return after > before + slidingOverlapMeters
    }
}
