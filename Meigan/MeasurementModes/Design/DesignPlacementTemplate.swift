//
//  DesignPlacementTemplate.swift
//  Meigan
//
//  What the live preview shows and + places next: a list of parts around one base point. A new
//  item is a list of one. Heading and position come from where the camera is aiming.
//

import Foundation
import simd

/// One shape of a placement, posed relative to the base point with the heading taken out.
nonisolated struct DesignPlacementPart: Equatable, Sendable {
    let shape: DesignShape
    let tilt: simd_quatf
    /// From the base point to the centre of the part's bounding box.
    let centerOffset: SIMD3<Float>
}

nonisolated struct DesignPlacementTemplate: Equatable, Sendable {
    static let uprightTilt = DesignOrientation.upright(yaw: 0)

    /// Never empty.
    let parts: [DesignPlacementPart]

    private init(parts: [DesignPlacementPart]) {
        self.parts = parts
    }

    /// One item with its lowest point level with the base point.
    init(shape: DesignShape, tilt: simd_quatf = uprightTilt) {
        let center = shape.localBounds.center
        let centerHeight = shape.verticalHalfExtent(rotatedBy: DesignOrientation.sanitized(tilt))
        self.init(parts: [DesignPlacementPart(
            shape: shape,
            tilt: tilt,
            centerOffset: SIMD3<Float>(center.x, centerHeight, center.z)
        )])
    }

    init(copying item: DesignItem) {
        self.init(shape: item.shape, tilt: DesignOrientation.upright(yaw: -item.yaw) * item.orientation)
    }

    /// A Design Assembly turning about the middle of its base, level with its lowest part. Its
    /// heading is the touched item's. `nil` if `touchedItemID` isn't one of `items`.
    init?(copying items: [DesignItem], touchedItemID: UUID) {
        if items.count == 1, let item = items.first, item.id == touchedItemID {
            self.init(copying: item)
            return
        }
        guard let bounds = DesignAssemblyBounds(items: items, touchedItemID: touchedItemID),
              let lowestY = items.map(\.lowestY).min()
        else { return nil }
        let basePoint = SIMD3<Float>(bounds.baseCenter.x, lowestY, bounds.baseCenter.z)
        let turnBack = DesignOrientation.upright(yaw: -bounds.yaw)
        self.init(parts: items.map { item in
            DesignPlacementPart(
                shape: item.shape,
                tilt: turnBack * item.orientation,
                centerOffset: simd_act(turnBack, item.centerPosition - basePoint)
            )
        })
    }

    /// New items with the base point on `surfacePoint`, all turned about it to `heading`
    /// (radians about world `+Y`).
    func items(on surfacePoint: SIMD3<Float>, heading: Float, planeNormal: SIMD3<Float>) -> [DesignItem] {
        let turn = DesignOrientation.upright(yaw: heading)
        return parts.map { part in
            let center = surfacePoint + simd_act(turn, part.centerOffset)
            return DesignItem(
                shape: part.shape,
                basePosition: center - part.shape.localBounds.center,
                orientation: turn * part.tilt,
                planeNormal: planeNormal
            )
        }
    }
}
