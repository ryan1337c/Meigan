//
//  DesignShapeMeshBuilder.swift
//  Meigan
//
//  Indexed fill meshes for sphere, cone, torus, and flat-faced polyhedra. Every triangle
//  is checked against an interior reference point and flipped if needed, so winding is
//  CCW-outward regardless of how the strip was generated.
//

import Foundation
import simd

nonisolated enum DesignShapeMeshBuilder {
    /// UV sphere of `radius` resting on `y = 0`.
    static func sphere(radius r: Float, segments: Int = 48, rings: Int = 24) -> DesignShapeMesh {
        let center = SIMD3<Float>(0, r, 0)
        var positions: [SIMD3<Float>] = [center + SIMD3<Float>(0, r, 0)]
        for ring in 1..<rings {
            let lat = Float.pi * 0.5 - Float.pi * Float(ring) / Float(rings)
            positions += DesignShapeKit.ring(radius: r * cosf(lat), y: r + r * sinf(lat), count: segments)
        }
        positions.append(center - SIMD3<Float>(0, r, 0))
        let bottom = UInt32(positions.count - 1)

        func ringIndex(_ ring: Int, _ i: Int) -> UInt32 { UInt32(1 + (ring - 1) * segments + i % segments) }
        var indices: [UInt32] = []
        indices.reserveCapacity(segments * rings * 6)
        for i in 0..<segments {
            indices += [0, ringIndex(1, i), ringIndex(1, i + 1)]
            indices += [bottom, ringIndex(rings - 1, i + 1), ringIndex(rings - 1, i)]
        }
        if rings > 2 {
            for ring in 1..<(rings - 1) {
                for i in 0..<segments {
                    indices += quad(ringIndex(ring, i), ringIndex(ring, i + 1), ringIndex(ring + 1, i + 1), ringIndex(ring + 1, i))
                }
            }
        }
        return outward(positions: positions, indices: indices) { _ in center }
    }

    /// Right circular cone with base on `y = 0` and apex at `(0, height, 0)`.
    static func cone(radius r: Float, height h: Float, segments: Int = 48) -> DesignShapeMesh {
        var positions = DesignShapeKit.ring(radius: r, y: 0, count: segments)
        let apex = UInt32(positions.count)
        positions.append(SIMD3<Float>(0, h, 0))
        let baseCenter = UInt32(positions.count)
        positions.append(.zero)
        var indices: [UInt32] = []
        indices.reserveCapacity(segments * 6)
        for i in 0..<segments {
            let a = UInt32(i), b = UInt32((i + 1) % segments)
            indices += [a, apex, b, baseCenter, a, b]
        }
        let interior = SIMD3<Float>(0, h * 0.25, 0)
        return outward(positions: positions, indices: indices) { _ in interior }
    }

    /// Torus lying flat on `y = 0`: core circle radius `major`, tube radius `minor`.
    static func torus(major R: Float, minor r: Float, ringSegments: Int = 48, tubeSegments: Int = 16) -> DesignShapeMesh {
        var positions: [SIMD3<Float>] = []
        positions.reserveCapacity(ringSegments * tubeSegments)
        for i in 0..<ringSegments {
            let a = Float(i) / Float(ringSegments) * 2.0 * .pi
            positions += tubeSection(major: R, minor: r, angle: a, count: tubeSegments)
        }
        func index(_ i: Int, _ j: Int) -> UInt32 {
            UInt32((i % ringSegments) * tubeSegments + j % tubeSegments)
        }
        var indices: [UInt32] = []
        indices.reserveCapacity(ringSegments * tubeSegments * 6)
        for i in 0..<ringSegments {
            for j in 0..<tubeSegments {
                indices += quad(index(i, j), index(i + 1, j), index(i + 1, j + 1), index(i, j + 1))
            }
        }
        return outward(positions: positions, indices: indices) { p in
            let len = max(simd_length(SIMD2<Float>(p.x, p.z)), 1e-6)
            return SIMD3<Float>(R * p.x / len, r, R * p.z / len)
        }
    }

    /// Fan-triangulated convex polyhedron from planar face loops.
    static func convexPolyhedron(vertices: [SIMD3<Float>], faces: [[Int]]) -> DesignShapeMesh {
        var indices: [UInt32] = []
        for face in faces where face.count >= 3 {
            for k in 1..<(face.count - 1) {
                indices += [UInt32(face[0]), UInt32(face[k]), UInt32(face[k + 1])]
            }
        }
        let centroid = vertices.reduce(SIMD3<Float>.zero, +) / Float(max(vertices.count, 1))
        return outward(positions: vertices, indices: indices) { _ in centroid }
    }

    /// Cross-section ring of a torus tube at ring `angle`; index 0 is on the outer equator.
    static func tubeSection(major R: Float, minor r: Float, angle: Float, count: Int) -> [SIMD3<Float>] {
        let ca = cosf(angle), sa = sinf(angle)
        return (0..<count).map { j in
            let phi = Float(j) / Float(count) * 2.0 * .pi
            let radial = R + r * cosf(phi)
            return SIMD3<Float>(radial * ca, r + r * sinf(phi), radial * sa)
        }
    }

    private static func quad(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) -> [UInt32] {
        [a, b, c, a, c, d]
    }

    /// Flips triangles whose normal points toward `interior(triangleCentroid)`.
    private static func outward(
        positions: [SIMD3<Float>],
        indices: [UInt32],
        interior: (SIMD3<Float>) -> SIMD3<Float>
    ) -> DesignShapeMesh {
        var result = indices
        var t = 0
        while t + 2 < result.count {
            let a = positions[Int(result[t])]
            let b = positions[Int(result[t + 1])]
            let c = positions[Int(result[t + 2])]
            let normal = simd_cross(b - a, c - a)
            let centroid = (a + b + c) / 3
            if simd_dot(normal, centroid - interior(centroid)) < 0 {
                result.swapAt(t + 1, t + 2)
            }
            t += 3
        }
        return .indexedTriangles(positions: positions, indices: result)
    }
}
