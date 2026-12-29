//
//  DesignCollisionChecker+Parts.swift
//  Meigan
//
//  Fit check for everything + would place at once. Parts are checked against the scene and the
//  placed items, never against each other, because parts of one placement may touch.
//

import ARKit
import simd

extension DesignCollisionChecker {
    /// One blocked part blocks everything. Only a single item reports the walls that split it.
    func checkFit(
        volumes: [DesignPlacementVolume],
        in frame: ARFrame,
        cameraPosition: SIMD3<Float>,
        placedItems: [DesignItem]
    ) -> DesignFitResult {
        checkFit(
            volumes: volumes,
            walls: PlaneDesignCollisionChecker.extractVerticalWalls(from: frame.anchors, cameraPosition: cameraPosition),
            placedItems: placedItems,
            meshFrame: frame,
            cameraPosition: cameraPosition
        )
    }

    func checkFit(
        volumes: [DesignPlacementVolume],
        walls: [DesignWallPlane],
        placedItems: [DesignItem],
        meshFrame: ARFrame?,
        cameraPosition: SIMD3<Float>
    ) -> DesignFitResult {
        for volume in volumes {
            let result = checkFit(
                volume: volume,
                walls: walls,
                placedItems: placedItems,
                meshFrame: meshFrame,
                cameraPosition: cameraPosition
            )
            guard result.isValid else { return volumes.count == 1 ? result : .blockedWhole }
        }
        return .valid
    }
}
