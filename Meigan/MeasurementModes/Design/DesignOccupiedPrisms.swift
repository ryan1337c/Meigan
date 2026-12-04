//
//  DesignOccupiedPrisms.swift
//  Meigan
//
//  Vertical prisms (footprint × [base, top]) of placed obstacle items. LiDAR triangles whose
//  centroid lies inside one are leftover scan noise under or inside a virtual item; the
//  item-vs-item test already blocks that space, so the mesh test skips them. This is what
//  lets an item drop off the item it is leaving without catching on floor noise beneath it.
//

import Foundation
import simd

nonisolated struct DesignOccupiedPrisms: Sendable {
    private struct Prism: Sendable {
        let footprint: [SIMD2<Float>]
        let minY: Float
        let maxY: Float
    }

    /// Triangles up to this far below an item's base still count as "under" it (mesh noise).
    static let belowBaseToleranceMeters: Float = 0.03

    private let prisms: [Prism]

    init(items: [DesignItem]) {
        prisms = items.compactMap { item in
            guard item.isUpright else { return nil }
            let volume = DesignPlacementVolume(item: item)
            let footprint = item.shape.footprint(at: item.pose).vertices
            guard footprint.count >= 3 else { return nil }
            return Prism(
                footprint: footprint,
                minY: volume.lowestY - Self.belowBaseToleranceMeters,
                maxY: volume.center.y + volume.verticalHalfExtent
            )
        }
    }

    var isEmpty: Bool { prisms.isEmpty }

    func contains(_ point: SIMD3<Float>) -> Bool {
        let xz = SIMD2<Float>(point.x, point.z)
        return prisms.contains { prism in
            point.y >= prism.minY && point.y <= prism.maxY && Self.convex(prism.footprint, contains: xz)
        }
    }

    private static func convex(_ polygon: [SIMD2<Float>], contains p: SIMD2<Float>) -> Bool {
        var sign: Float = 0
        for i in polygon.indices {
            let a = polygon[i]
            let b = polygon[(i + 1) % polygon.count]
            let edge = b - a
            let rel = p - a
            let cross = edge.x * rel.y - edge.y * rel.x
            if abs(cross) < 1e-9 { continue }
            if sign == 0 {
                sign = cross
            } else if (cross > 0) != (sign > 0) {
                return false
            }
        }
        return true
    }
}
