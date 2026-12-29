//
//  DesignPointedTop.swift
//  Meigan
//
//  Which placed item's Design Support Face the finger points at directly. Dragging climbs onto
//  another item only through this, so items can also be dragged underneath one another.
//
//  "Directly" means the top is the first thing under the finger. A ray that only crosses the
//  top's plane outside its outline, or reaches the top behind another item or behind the
//  dragged item itself, does not count.
//

import Foundation
import simd

nonisolated enum DesignPointedTop {
    /// An item flush against the top is entered at almost the same distance; it does not hide it.
    private static let occlusionToleranceMeters: Float = 0.001
    /// How close the item must sit to its drag target to count as following the finger.
    private static let followToleranceMeters: Float = 0.001

    /// The top the finger ray hits with no other placed item in front of it.
    /// A fixed target has no ray, so it never points.
    static func hit(target: DesignDragTarget, draggedID: UUID, otherItems: [DesignItem]) -> DesignItemTopFaceHit? {
        guard let origin = target.rayOrigin, let direction = target.rayDirection,
              let hit = DesignManipulationSolver.raycastItemTopFaces(
                rayOrigin: origin,
                rayDirection: direction,
                items: otherItems,
                excludingID: draggedID
              )
        else { return nil }
        let isHidden = otherItems.contains { other in
            other.id != draggedID && other.id != hit.itemID && isInFront(other, of: hit, target: target)
        }
        return isHidden ? nil : hit
    }

    /// True when the finger is on `dragged` rather than on the top behind it.
    /// `dragged` is the item where it would sit if it stayed on its current support.
    static func isFingerOnDraggedItem(
        _ dragged: DesignItem,
        ratherThan hit: DesignItemTopFaceHit,
        target: DesignDragTarget,
        grabPlaneY: Float
    ) -> Bool {
        // While the item follows the finger, the ray passes through the grabbed point. The ray
        // descends, so a grabbed point above the top is reached first.
        let followed = target.xz(atY: grabPlaneY)
        let position = SIMD2<Float>(dragged.basePosition.x, dragged.basePosition.z)
        if grabPlaneY > hit.point.y, simd_distance(followed, position) <= followToleranceMeters { return true }
        return isInFront(dragged, of: hit, target: target)
    }

    private static func isInFront(_ item: DesignItem, of hit: DesignItemTopFaceHit, target: DesignDragTarget) -> Bool {
        guard let origin = target.rayOrigin, let direction = target.rayDirection else { return false }
        return item.shape.collisionVolume(at: item.pose).convexParts.contains { part in
            guard let distance = part.rayEntryDistance(origin: origin, direction: direction) else { return false }
            return distance < hit.distance - occlusionToleranceMeters
        }
    }
}

nonisolated extension DesignConvexHull {
    /// Distance along `direction` (in multiples of its length) to where the ray enters the hull;
    /// zero when it starts inside, nil when it misses.
    func rayEntryDistance(origin: SIMD3<Float>, direction: SIMD3<Float>) -> Float? {
        guard !isEmpty else { return nil }
        let localOrigin = simd_act(invOrientation, origin - effectiveOrigin) * invScale
        let localDirection = simd_act(invOrientation, direction) * invScale
        var entry: Float = 0
        var exit = Float.greatestFiniteMagnitude
        for (normal, interval) in zip(local.faceNormals, local.faceIntervals) {
            let start = simd_dot(localOrigin, normal)
            let speed = simd_dot(localDirection, normal)
            if abs(speed) < 1e-7 {
                if start < interval.x || start > interval.y { return nil }
                continue
            }
            let a = (interval.x - start) / speed
            let b = (interval.y - start) / speed
            entry = max(entry, min(a, b))
            exit = min(exit, max(a, b))
            if entry > exit { return nil }
        }
        return entry
    }
}
