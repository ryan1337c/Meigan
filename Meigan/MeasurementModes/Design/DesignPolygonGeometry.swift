//
//  DesignPolygonGeometry.swift
//  Meigan
//
//  Pure 2D convex-polygon helpers: area, Sutherland–Hodgman intersection, coverage,
//  and a modest outward outset used by support overlap tests.
//

import Foundation
import simd

nonisolated enum DesignPolygonGeometry {
    /// Absolute area of a simple polygon in XZ, stored as `(x, z)` vertices.
    static func area(_ polygon: [SIMD2<Float>]) -> Float {
        DesignCollisionGeometry.polygonArea(polygon)
    }

    /// Intersection area of two convex polygons. Returns 0 if either is degenerate.
    static func intersectionArea(convexA: [SIMD2<Float>], convexB: [SIMD2<Float>]) -> Float {
        let clipped = clip(convexA, toConvex: convexB)
        return area(clipped)
    }

    /// Intersection area divided by the smaller of the two footprints, so a wide item can
    /// rest on a smaller top. `support` is outset by `supportOutset` first. When the support
    /// is at least as large as the moving item, this matches dividing by `moving.area`.
    static func coverage(
        moving: DesignXZPolygon,
        over support: DesignXZPolygon,
        supportOutset: Float = 0
    ) -> Float {
        let movingArea = moving.area
        guard movingArea > 1e-8 else { return 0 }
        let supportPoly = supportOutset > 0 ? outset(support.vertices, by: supportOutset) : support.vertices
        let supportArea = area(supportPoly)
        let denom = min(movingArea, supportArea)
        guard denom > 1e-8 else { return 0 }
        return intersectionArea(convexA: moving.vertices, convexB: supportPoly) / denom
    }

    /// Sutherland–Hodgman clip of `polygon` to the interior of convex `clipper`.
    static func clip(_ polygon: [SIMD2<Float>], toConvex clipper: [SIMD2<Float>]) -> [SIMD2<Float>] {
        guard polygon.count >= 3, clipper.count >= 3 else { return [] }
        var output = polygon
        let clipCount = clipper.count
        let inward = signedArea(clipper) >= 0
        for i in 0..<clipCount {
            let a = clipper[i]
            let b = clipper[(i + 1) % clipCount]
            let edge = b - a
            // Left normal (-y, x) is inward for a counter-clockwise clipper.
            var normal = SIMD2<Float>(-edge.y, edge.x)
            if !inward { normal = -normal }
            let length = simd_length(normal)
            guard length > 1e-8 else { continue }
            normal /= length
            output = DesignCollisionGeometry.clipPolygon(output, normal: normal, offset: -simd_dot(normal, a))
            if output.isEmpty { return [] }
        }
        return output
    }

    /// Pushes each edge of a convex polygon outward by `meters`.
    static func outset(_ vertices: [SIMD2<Float>], by meters: Float) -> [SIMD2<Float>] {
        guard vertices.count >= 3, meters != 0 else { return vertices }
        let count = vertices.count
        let ccw = signedArea(vertices) >= 0
        var offsetLines: [(normal: SIMD2<Float>, offset: Float)] = []
        offsetLines.reserveCapacity(count)
        for i in 0..<count {
            let a = vertices[i]
            let b = vertices[(i + 1) % count]
            let edge = b - a
            var outward = SIMD2<Float>(edge.y, -edge.x) // right of the edge; outward for CCW
            if !ccw { outward = -outward }
            let length = simd_length(outward)
            guard length > 1e-8 else { continue }
            outward /= length
            // Keep points with dot(outward, p) <= dot(outward, a) + meters
            offsetLines.append((-outward, simd_dot(outward, a) + meters))
        }
        guard offsetLines.count >= 3 else { return vertices }

        var output = vertices
        for line in offsetLines {
            output = DesignCollisionGeometry.clipPolygon(output, normal: line.normal, offset: line.offset)
            if output.isEmpty { return vertices }
        }
        return output
    }

    /// Monotone-chain convex hull in XZ. Returns an empty array for fewer than 3 unique points.
    static func convexHull(_ points: [SIMD2<Float>]) -> [SIMD2<Float>] {
        let unique = uniqued(points)
        guard unique.count >= 3 else { return unique.count >= 3 ? unique : [] }
        let sorted = unique.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }

        func cross(_ o: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }

        var lower: [SIMD2<Float>] = []
        for p in sorted {
            while lower.count >= 2, cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 {
                lower.removeLast()
            }
            lower.append(p)
        }
        var upper: [SIMD2<Float>] = []
        for p in sorted.reversed() {
            while upper.count >= 2, cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 {
                upper.removeLast()
            }
            upper.append(p)
        }
        lower.removeLast()
        upper.removeLast()
        let hull = lower + upper
        return hull.count >= 3 ? hull : []
    }

    private static func signedArea(_ polygon: [SIMD2<Float>]) -> Float {
        guard polygon.count >= 3 else { return 0 }
        var sum: Float = 0
        for i in 0..<polygon.count {
            let a = polygon[i]
            let b = polygon[(i + 1) % polygon.count]
            sum += a.x * b.y - b.x * a.y
        }
        return sum * 0.5
    }

    private static func uniqued(_ points: [SIMD2<Float>]) -> [SIMD2<Float>] {
        var result: [SIMD2<Float>] = []
        result.reserveCapacity(points.count)
        for p in points {
            if result.contains(where: { simd_distance($0, p) < 1e-5 }) { continue }
            result.append(p)
        }
        return result
    }
}
