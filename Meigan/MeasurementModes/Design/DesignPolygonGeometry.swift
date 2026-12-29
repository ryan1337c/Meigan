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
    /// Several moving outlines count as one footprint with their combined area.
    static func coverage(
        moving: some DesignMovingFootprint,
        over support: DesignXZPolygon,
        supportOutset: Float = 0
    ) -> Float {
        let outlines = moving.outlines.map(\.vertices).filter { $0.count >= 3 }
        let supportVerts = support.vertices
        guard supportVerts.count >= 3 else { return 0 }

        // Fast 2D AABB broad phase (zero allocations when separated).
        let supportBounds = aabb(of: supportVerts)
        let pad = max(supportOutset, 0) * 1.1
        let near = outlines.filter { outline in
            let bounds = aabb(of: outline)
            return bounds.max.x >= supportBounds.min.x - pad
                && bounds.min.x <= supportBounds.max.x + pad
                && bounds.max.y >= supportBounds.min.y - pad
                && bounds.min.y <= supportBounds.max.y + pad
        }
        guard !near.isEmpty else { return 0 }

        let movingArea = outlines.reduce(Float(0)) { $0 + area($1) }
        guard movingArea > 1e-8 else { return 0 }
        let supportPoly = supportOutset > 0 ? outset(supportVerts, by: supportOutset) : supportVerts
        let supportArea = area(supportPoly)
        let denom = min(movingArea, supportArea)
        guard denom > 1e-8 else { return 0 }
        return near.reduce(Float(0)) { $0 + intersectionArea(convexA: $1, convexB: supportPoly) } / denom
    }

    /// Sutherland–Hodgman clip of `polygon` to the interior of convex `clipper`,
    /// reusing two scratch buffers across all clipper edges to avoid per-edge allocations.
    static func clip(_ polygon: [SIMD2<Float>], toConvex clipper: [SIMD2<Float>]) -> [SIMD2<Float>] {
        let clipCount = clipper.count
        guard polygon.count >= 3, clipCount >= 3 else { return [] }

        var current = polygon
        var next: [SIMD2<Float>] = []
        next.reserveCapacity(polygon.count + clipCount)
        let inward = signedArea(clipper) >= 0
        let eps: Float = 1e-6

        for i in 0..<clipCount {
            let edgeA = clipper[i]
            let edgeB = clipper[(i + 1) % clipCount]
            let edge = edgeB - edgeA
            // Left normal (-y, x) is inward for a counter-clockwise clipper.
            var normal = SIMD2<Float>(-edge.y, edge.x)
            if !inward { normal = -normal }
            let length = simd_length(normal)
            guard length > 1e-8 else { continue }
            normal /= length
            let offset = -simd_dot(normal, edgeA)

            next.removeAll(keepingCapacity: true)
            let count = current.count
            for j in 0..<count {
                let a = current[j]
                let b = current[(j + 1) % count]
                let da = simd_dot(normal, a) + offset
                let db = simd_dot(normal, b) + offset
                let aInside = da >= -eps
                let bInside = db >= -eps

                if aInside {
                    appendUnique(a, to: &next)
                    if !bInside {
                        let denom = da - db
                        if abs(denom) > 1e-7 {
                            let t = min(max(da / denom, 0), 1)
                            appendUnique(a + (b - a) * t, to: &next)
                        }
                    }
                } else if bInside {
                    let denom = da - db
                    if abs(denom) > 1e-7 {
                        let t = min(max(da / denom, 0), 1)
                        appendUnique(a + (b - a) * t, to: &next)
                    }
                }
            }
            if next.count >= 2, simd_distance_squared(next[0], next[next.count - 1]) < 1e-10 {
                next.removeLast()
            }
            if next.count < 3 { return [] }
            swap(&current, &next)
        }
        return current
    }

    /// Pushes each edge of a convex polygon outward by `meters` in O(N) by intersecting
    /// adjacent offset edge lines.
    static func outset(_ vertices: [SIMD2<Float>], by meters: Float) -> [SIMD2<Float>] {
        let count = vertices.count
        guard count >= 3, meters != 0 else { return vertices }
        let ccw = signedArea(vertices) >= 0

        var normals: [SIMD2<Float>] = []
        var offsets: [Float] = []
        normals.reserveCapacity(count)
        offsets.reserveCapacity(count)

        for i in 0..<count {
            let a = vertices[i]
            let b = vertices[(i + 1) % count]
            let edge = b - a
            var outward = SIMD2<Float>(edge.y, -edge.x) // right of the edge; outward for CCW
            if !ccw { outward = -outward }
            let length = simd_length(outward)
            guard length > 1e-8 else { return vertices }
            outward /= length
            normals.append(outward)
            offsets.append(simd_dot(outward, a) + meters)
        }

        var result: [SIMD2<Float>] = []
        result.reserveCapacity(count)
        for i in 0..<count {
            let prev = (i + count - 1) % count
            let n0 = normals[prev]
            let n1 = normals[i]
            let d0 = offsets[prev]
            let d1 = offsets[i]
            let det = n0.x * n1.y - n0.y * n1.x
            if abs(det) > 1e-6 {
                let x = (d0 * n1.y - n0.y * d1) / det
                let y = (n0.x * d1 - d0 * n1.x) / det
                result.append(SIMD2<Float>(x, y))
            } else {
                result.append(vertices[i] + n1 * meters)
            }
        }
        return result
    }

    /// Monotone-chain convex hull in XZ. Returns an empty array for fewer than 3 unique points.
    static func convexHull(_ points: [SIMD2<Float>]) -> [SIMD2<Float>] {
        let unique = uniqued(points)
        guard unique.count >= 3 else { return [] }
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

    private static func aabb(of vertices: [SIMD2<Float>]) -> (min: SIMD2<Float>, max: SIMD2<Float>) {
        var lo = vertices[0]
        var hi = vertices[0]
        for i in 1..<vertices.count {
            lo = simd_min(lo, vertices[i])
            hi = simd_max(hi, vertices[i])
        }
        return (lo, hi)
    }

    private static func appendUnique(_ p: SIMD2<Float>, to output: inout [SIMD2<Float>]) {
        if let last = output.last, simd_distance_squared(last, p) < 1e-10 { return }
        output.append(p)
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
