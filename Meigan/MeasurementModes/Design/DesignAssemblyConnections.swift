//
//  DesignAssemblyConnections.swift
//  Meigan
//
//  Finds the Design Assembly around a Design Item: everything reachable through items whose
//  Design Collision Volumes touch. Pure geometry with no RealityKit or ARKit dependency.
//

import Foundation
import simd

nonisolated enum DesignAssemblyConnections {
    /// Items this close count as touching, so a barely visible gap doesn't split a table.
    static let connectionToleranceMeters: Float = 0.002

    /// IDs of every item reachable from `id`, including `id` itself. Empty if `id` isn't in `items`.
    static func assembly(containing id: UUID, in items: [DesignItem]) -> Set<UUID> {
        guard let start = items.first(where: { $0.id == id }) else { return [] }
        var remaining = items.filter { $0.id != id }.map(Candidate.init)
        var frontier = [Candidate(start)]
        var connected: Set<UUID> = [id]

        while let current = frontier.popLast() {
            let touching = remaining.filter { areWithin(connectionToleranceMeters, current, $0) }
            connected.formUnion(touching.map(\.id))
            remaining.removeAll { connected.contains($0.id) }
            frontier.append(contentsOf: touching)
        }
        return connected
    }

    /// True if the items' collision volumes overlap, touch, or are at most `distance` apart.
    static func areWithin(_ distance: Float, _ a: DesignItem, _ b: DesignItem) -> Bool {
        areWithin(distance, Candidate(a), Candidate(b))
    }

    // MARK: - Private

    private struct Candidate {
        let id: UUID
        let volume: DesignCollisionVolume

        init(_ item: DesignItem) {
            id = item.id
            volume = item.shape.collisionVolume(at: item.pose)
        }
    }

    private typealias Bounds = (min: SIMD3<Float>, max: SIMD3<Float>)

    private static func areWithin(_ distance: Float, _ a: Candidate, _ b: Candidate) -> Bool {
        guard boundsAreClose(a.volume.worldAABB, b.volume.worldAABB, within: distance) else { return false }
        let partsB = b.volume.convexParts
        return a.volume.convexParts.contains { partA in
            partsB.contains { partB in
                boundsAreClose(partA.worldAABB, partB.worldAABB, within: distance)
                    && DesignHullDistance.isWithin(distance, partA, partB)
            }
        }
    }

    /// Cheap early rejection only; it never decides that two items are connected.
    private static func boundsAreClose(_ a: Bounds, _ b: Bounds, within distance: Float) -> Bool {
        DesignCollisionGeometry.aabbsOverlap(
            minA: a.min - distance,
            maxA: a.max + distance,
            minB: b.min,
            maxB: b.max
        )
    }
}
