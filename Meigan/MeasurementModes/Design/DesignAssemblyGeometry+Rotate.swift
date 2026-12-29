//
//  DesignAssemblyGeometry+Rotate.swift
//  Meigan
//
//  Rotates one Design Item, or a whole Design Assembly as a rigid body, keeping it on its support.
//

import Foundation
import simd

nonisolated extension DesignAssemblyGeometry {
    /// Point `body` rotates about: an item's own centre, or the centre of an assembly's overall box.
    static func rotationPivot(of body: DesignRigidBody) -> SIMD3<Float> {
        guard body.parts.count > 1,
              let bounds = DesignAssemblyBounds(items: body.parts, touchedItemID: body.lead.id)
        else { return body.lead.centerPosition }
        return bounds.baseCenter + SIMD3<Float>(0, bounds.extents.y / 2, 0)
    }

    /// `start` rotated about `pivot` until its lead has `leadOrientation`, then moved vertically so
    /// its lowest point is at `contactY`. Returns the parts in the same order, lead first.
    ///
    /// Call it with the pose from before the whole rotation rather than the previous step's result,
    /// so rounding can't build up and pull the parts of an assembly apart.
    static func rotate(
        _ start: DesignRigidBody,
        toLeadOrientation leadOrientation: simd_quatf,
        about pivot: SIMD3<Float>,
        contactY: Float
    ) -> [DesignItem] {
        guard start.parts.count > 1 else {
            return [start.lead.reoriented(to: leadOrientation, contactY: contactY)]
        }
        let rotation = simd_normalize(leadOrientation * start.lead.orientation.inverse)
        let turned = start.parts.map { part in
            let center = pivot + simd_act(rotation, part.centerPosition - pivot)
            return part.with(
                basePosition: part.basePosition + (center - part.centerPosition),
                orientation: rotation * part.orientation
            )
        }
        let lowestY = turned.reduce(Float.greatestFiniteMagnitude) { min($0, $1.lowestY) }
        let lift = SIMD3<Float>(0, contactY - lowestY, 0)
        return turned.map { $0.with(basePosition: $0.basePosition + lift) }
    }
}
