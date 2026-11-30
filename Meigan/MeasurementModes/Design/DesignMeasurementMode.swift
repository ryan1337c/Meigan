//
//  DesignMeasurementMode.swift
//  Meigan
//
//  AR mode behavior for Design Mode. Pass 1 keeps the live reticle active and
//  defers Design Item ghosting and placement to Pass 2.
//

import CoreGraphics
import simd
import RealityKit

final class DesignMeasurementMode: MeasurementModeBehavior {
    weak var host: ARSceneView.Coordinator?

    init(host: ARSceneView.Coordinator) {
        self.host = host
    }

    func pinCandidates() -> [SIMD3<Float>] {
        []
    }

    func resetAutolockBookkeepingIfNeeded() {}

    func applyLineHoverAndMidDot(
        hoverPick: (index: Int, screenDist: CGFloat)?,
        threshold: CGFloat
    ) -> Int? {
        host?.lineMidHoverDotEntity?.isEnabled = false
        return nil
    }

    func updateAfterReticle(
        reticleWorld: SIMD3<Float>,
        camWorld: SIMD3<Float>,
        camUp: SIMD3<Float>
    ) {
        // Pass 2: render ghost Design Item preview aligned to surface reticle.
    }

    func placeMark(at reticleWorld: SIMD3<Float>) {
        // Pass 2: commit a DesignItem at `reticleWorld` using validated DesignDimensions.
    }
}
