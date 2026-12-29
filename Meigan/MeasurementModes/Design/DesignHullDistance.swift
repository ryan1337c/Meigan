//
//  DesignHullDistance.swift
//  Meigan
//
//  Distance between two convex hulls, and whether it is within a limit (GJK). SAT is not enough here:
//  its axis gaps underestimate the distance between two corners or two edges.
//

import Foundation
import simd

nonisolated enum DesignHullDistance {
    private typealias Point = SIMD3<Double>

    private static let maxIterations = 64
    /// Relative gain below which the search has converged.
    private static let convergenceTolerance = 1e-10
    /// Squared length below which an edge or triangle normal is treated as degenerate.
    private static let degenerateLengthSquared = 1e-20

    /// True if the hulls overlap, touch, or their nearest points are at most `distance` apart.
    static func isWithin(_ distance: Float, _ a: DesignConvexHull, _ b: DesignConvexHull) -> Bool {
        search(a, b, stoppingWithin: Double(distance)).isWithin
    }

    /// Vector between the hulls' nearest points, or zero if they overlap or touch.
    static func nearestOffset(from a: DesignConvexHull, to b: DesignConvexHull) -> SIMD3<Float> {
        SIMD3<Float>(-search(a, b, stoppingWithin: nil).closest)
    }

    /// Finds the point of the difference shape `a - b` closest to zero. With a limit, stops as soon
    /// as the answer to "is it within the limit?" is known.
    private static func search(
        _ a: DesignConvexHull,
        _ b: DesignConvexHull,
        stoppingWithin limit: Double?
    ) -> (isWithin: Bool, closest: Point) {
        // Double precision, measured from one hull, keeps sub-millimetre gaps exact far from the world origin.
        let origin = Point(a.centroid)
        let verticesA = a.vertices.map { Point($0) - origin }
        let verticesB = b.vertices.map { Point($0) - origin }
        guard let firstA = verticesA.first, let firstB = verticesB.first else { return (false, .zero) }

        let limitSquared = limit.map { $0 * $0 } ?? 0
        var closest = firstA - firstB
        var simplex = [closest]

        for _ in 0..<maxIterations {
            let lengthSquared = simd_length_squared(closest)
            if lengthSquared <= limitSquared { return (true, closest) }

            let next = farthest(verticesA, along: -closest) - farthest(verticesB, along: closest)
            let progress = simd_dot(closest, next)
            // `progress / length` is a lower bound on the true distance.
            if let limit, progress > limit * lengthSquared.squareRoot() { return (false, closest) }
            let hasConverged = lengthSquared - progress <= convergenceTolerance * lengthSquared
            if hasConverged || simplex.contains(next) { return (false, closest) }

            simplex.append(next)
            (closest, simplex) = nearestToZero(simplex)
        }
        return (false, closest)
    }

    private static func farthest(_ vertices: [Point], along direction: Point) -> Point {
        var best = vertices[0]
        var bestProjection = simd_dot(best, direction)
        for vertex in vertices.dropFirst() {
            let projection = simd_dot(vertex, direction)
            if projection > bestProjection {
                best = vertex
                bestProjection = projection
            }
        }
        return best
    }

    // MARK: - Nearest point on a simplex

    private typealias Nearest = (point: Point, simplex: [Point])

    /// Nearest point to zero on a simplex of 1–4 points, and the smallest part of it holding that point.
    private static func nearestToZero(_ simplex: [Point]) -> Nearest {
        switch simplex.count {
        case 1: return (simplex[0], simplex)
        case 2: return nearestOnSegment(simplex[0], simplex[1])
        case 3: return nearestOnTriangle(simplex[0], simplex[1], simplex[2])
        default: return nearestOnTetrahedron(simplex)
        }
    }

    private static func nearestOnSegment(_ a: Point, _ b: Point) -> Nearest {
        let edge = b - a
        let lengthSquared = simd_length_squared(edge)
        guard lengthSquared > degenerateLengthSquared else { return (a, [a]) }
        let t = -simd_dot(a, edge) / lengthSquared
        if t <= 0 { return (a, [a]) }
        if t >= 1 { return (b, [b]) }
        return (a + edge * t, [a, b])
    }

    private static func nearestOnTriangle(_ a: Point, _ b: Point, _ c: Point) -> Nearest {
        let normal = simd_cross(b - a, c - a)
        let normalSquared = simd_length_squared(normal)
        if normalSquared > degenerateLengthSquared {
            let projected = normal * (simd_dot(a, normal) / normalSquared)
            let isInside = [(a, b), (b, c), (c, a)].allSatisfy { start, end in
                simd_dot(simd_cross(end - start, projected - start), normal) >= 0
            }
            if isInside { return (projected, [a, b, c]) }
        }
        return closer(closer(nearestOnSegment(a, b), nearestOnSegment(b, c)), nearestOnSegment(c, a))
    }

    private static func nearestOnTetrahedron(_ points: [Point]) -> Nearest {
        let (a, b, c, d) = (points[0], points[1], points[2], points[3])
        let faces = [(a, b, c, d), (a, b, d, c), (a, c, d, b), (b, c, d, a)]
        let containsZero = faces.allSatisfy { p, q, r, opposite in
            let normal = simd_cross(q - p, r - p)
            return simd_dot(normal, opposite - p) * simd_dot(normal, -p) > 0
        }
        if containsZero { return (.zero, points) }
        return faces.dropFirst().reduce(nearestOnTriangle(a, b, c)) { best, face in
            closer(best, nearestOnTriangle(face.0, face.1, face.2))
        }
    }

    private static func closer(_ lhs: Nearest, _ rhs: Nearest) -> Nearest {
        simd_length_squared(rhs.point) < simd_length_squared(lhs.point) ? rhs : lhs
    }
}
