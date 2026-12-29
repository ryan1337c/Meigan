//
//  DesignDragScene.swift
//  Meigan
//
//  What a dragged body can run into during one drag step, and how to check it.
//

import Foundation

nonisolated struct DesignDragScene {
    let walls: [DesignWallPlane]
    let otherItems: [DesignItem]
    /// The cheap test: walls and the given items.
    let isRoughlyValid: (DesignPlacementVolume, [DesignItem]) -> Bool
    /// Adds the scanned mesh.
    let isFullyValid: (DesignPlacementVolume, [DesignItem]) -> Bool

    /// The scene without the item a body is resting on, which it may touch.
    func excluding(_ supportID: DesignSupportID) -> DesignDragScene {
        guard case .item(let itemID, _) = supportID else { return self }
        return DesignDragScene(
            walls: walls,
            otherItems: otherItems.filter { $0.id != itemID },
            isRoughlyValid: isRoughlyValid,
            isFullyValid: isFullyValid
        )
    }

    func isClear(_ body: DesignRigidBody) -> Bool {
        body.isClear { isFullyValid($0, otherItems) }
    }
}
