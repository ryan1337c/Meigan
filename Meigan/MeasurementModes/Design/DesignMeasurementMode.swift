//
//  DesignMeasurementMode.swift
//  Meigan
//
//  AR mode behavior for Design Mode: live ghost preview on horizontal upward surfaces
//  and placing sized Design Items with billboarded W/D/H edge labels.
//

import CoreGraphics
import RealityKit
import simd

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
        guard let host else { return }
        let state = host.designCoordinatorState
        let isHorizontal = host.hasHorizontalDesignSurface
        host.publishDesignSceneStatus(hasValidSurface: isHorizontal)

        guard isHorizontal,
              let dimensions = state.appliedDimensions,
              state.session.canPlace,
              let renderer = state.renderer
        else {
            state.renderer?.hidePreview()
            return
        }

        let yaw = DesignItem.previewYawFacingCamera(
            cameraPosition: camWorld,
            targetPosition: reticleWorld
        )
        state.lastPreviewYaw = yaw
        renderer.updatePreview(
            dimensions: dimensions,
            basePosition: reticleWorld,
            yaw: yaw,
            visualState: .normal,
            cameraWorld: camWorld,
            cameraUp: camUp
        )
    }

    func placeMark(at reticleWorld: SIMD3<Float>) {
        guard let host else { return }
        let state = host.designCoordinatorState
        guard let dimensions = state.appliedDimensions,
              state.session.canPlace,
              let normal = host.latestReticleSurfaceNormal,
              DesignItem.isHorizontalUpwardSurface(normal: normal)
        else { return }

        guard let item = state.session.place(
            kind: .box,
            dimensions: dimensions,
            basePosition: reticleWorld,
            yaw: state.lastPreviewYaw,
            planeNormal: normal
        ) else { return }

        let unit = MeasurementUnit.from(storage: host.measurementUnitRaw)
        state.renderer?.addPlacedItem(item, unit: unit, visualState: .normal)
        if state.session.isAtLimit {
            state.renderer?.hidePreview()
        }
        host.publishDesignSceneStatus(hasValidSurface: true)
    }
}
