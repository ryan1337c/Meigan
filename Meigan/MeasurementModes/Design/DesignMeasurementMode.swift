//
//  DesignMeasurementMode.swift
//  Meigan
//
//  AR mode behavior for Design Mode: live ghost preview on horizontal upward surfaces,
//  throttled scene/item fit checks with 150 ms hysteresis, and placing sized Design Items.
//

import ARKit
import CoreGraphics
import QuartzCore
import RealityKit
import UIKit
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

        // Selection mode hides both the reticle ring and the live ghost preview.
        if state.selectionController.isSelected {
            host.ringEntity?.isEnabled = false
            state.renderer?.hidePreview()
            host.publishDesignSceneStatus(hasValidSurface: isHorizontal, isValidPlacement: true)
            return
        }

        // View mode: with the preview hidden the reticle ring is hidden too; fit state keeps updating
        // below so everything is correct the moment the preview is shown again.
        if state.renderer?.isPreviewHidden == true {
            host.ringEntity?.isEnabled = false
        }

        guard isHorizontal,
              let dimensions = state.appliedDimensions,
              state.session.canPlace,
              let renderer = state.renderer
        else {
            state.renderer?.hidePreview()
            state.resetFitState()
            host.publishDesignSceneStatus(hasValidSurface: isHorizontal, isValidPlacement: true)
            return
        }

        let frame = host.arView?.session.currentFrame
        let yaw: Float
        if let frame, let arView = host.arView {
            let orientation = Self.interfaceOrientation(in: arView)
            let vm = frame.camera.viewMatrix(for: orientation)
            // Row 0 of the orthonormal view matrix is screen-right (+X) in world space.
            let screenRightWorld = SIMD3<Float>(vm.columns.0.x, vm.columns.1.x, vm.columns.2.x)
            yaw = DesignItem.previewYawAlignedToScreen(
                screenRightWorld: screenRightWorld,
                fallbackYaw: state.lastPreviewYaw
            )
        } else {
            yaw = DesignItem.previewYawFacingCamera(
                cameraPosition: camWorld,
                targetPosition: reticleWorld
            )
        }
        state.lastPreviewYaw = yaw

        let basePosition = Self.snappedDesignBase(from: reticleWorld, in: frame)
        if let suppression = state.previewSuppression,
           DesignPreviewPolicy.shouldReshowPreview(reticleWorld: basePosition, suppression: suppression) {
            state.previewSuppression = nil
        }
        let volume = DesignPlacementVolume(
            basePosition: basePosition,
            yaw: yaw,
            dimensions: dimensions
        )

        let now = CACurrentMediaTime()
        if state.fitHysteresis.shouldEvaluate(at: now),
           let frame {
            let rawFit = state.collisionChecker.checkFit(
                volume: volume,
                in: frame,
                cameraPosition: camWorld,
                placedItems: state.session.items
            )
            state.fitHysteresis.record(rawFit, at: now)
            state.lastEvaluatedVolume = volume
        }

        let fitResult = state.fitHysteresis.committedResult
        // Hide the 3-arc reticle ring whenever the preview is blocked so the prohibition icon stays unobstructed.
        if !fitResult.isValid {
            host.ringEntity?.isEnabled = false
        }
        if state.previewSuppression != nil {
            // Keep fit state current, but do not stack the ghost on the just-placed box.
            renderer.hidePreview()
        } else {
            renderer.updatePreview(
                volume: volume,
                fitResult: fitResult,
                cameraWorld: camWorld,
                cameraUp: camUp
            )
        }
        host.publishDesignSceneStatus(hasValidSurface: true, isValidPlacement: fitResult.isValid)
    }

    func placeMark(at reticleWorld: SIMD3<Float>) {
        guard let host else { return }
        let state = host.designCoordinatorState
        guard !state.selectionController.isSelected else { return }
        guard let dimensions = state.appliedDimensions,
              state.session.canPlace,
              let normal = host.latestReticleSurfaceNormal,
              DesignItem.isHorizontalUpwardSurface(normal: normal),
              state.fitHysteresis.committedResult.isValid
        else { return }

        let frame = host.arView?.session.currentFrame
        let basePosition = Self.snappedDesignBase(from: reticleWorld, in: frame)
        let volume = DesignPlacementVolume(
            basePosition: basePosition,
            yaw: state.lastPreviewYaw,
            dimensions: dimensions
        )

        // If pose or dimensions moved since the last throttled check, verify synchronously before committing.
        if state.lastEvaluatedVolume != volume, let frame {
            let ct = frame.camera.transform
            let camPos = SIMD3<Float>(ct.columns.3.x, ct.columns.3.y, ct.columns.3.z)
            let freshFit = state.collisionChecker.checkFit(
                volume: volume,
                in: frame,
                cameraPosition: camPos,
                placedItems: state.session.items
            )
            if !freshFit.isValid {
                state.fitHysteresis.reset()
                state.fitHysteresis.record(freshFit, at: CACurrentMediaTime())
                state.lastEvaluatedVolume = volume
                state.previewSuppression = nil
                if let renderer = state.renderer {
                    let camUp = SIMD3<Float>(ct.columns.1.x, ct.columns.1.y, ct.columns.1.z)
                    renderer.updatePreview(
                        volume: volume,
                        fitResult: freshFit,
                        cameraWorld: camPos,
                        cameraUp: camUp
                    )
                }
                host.publishDesignSceneStatus(hasValidSurface: true, isValidPlacement: false)
                return
            }
        }

        guard let item = state.session.place(
            kind: .box,
            dimensions: dimensions,
            basePosition: basePosition,
            yaw: state.lastPreviewYaw,
            planeNormal: normal
        ) else { return }

        let unit = MeasurementUnit.from(storage: host.measurementUnitRaw)
        state.renderer?.addPlacedItem(item, unit: unit)
        state.resetFitState()
        state.previewSuppression = DesignPreviewSuppression(
            basePosition: basePosition,
            yaw: item.yaw,
            dimensions: dimensions
        )
        state.renderer?.hidePreview()
        host.publishDesignSceneStatus(hasValidSurface: true, isValidPlacement: !state.session.isAtLimit)
    }

    /// Design-mode only: sit the box on a tracked plane when the hit is inflated mesh on the same surface.
    private static func snappedDesignBase(from hit: SIMD3<Float>, in frame: ARFrame?) -> SIMD3<Float> {
        DesignManipulationRaycaster.snappedBasePosition(hit: hit, anchors: frame?.anchors ?? [])
    }

    private static func interfaceOrientation(in arView: ARView) -> UIInterfaceOrientation {
        if let orientation = arView.window?.windowScene?.interfaceOrientation {
            return orientation
        }
        return UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.interfaceOrientation }
            .first ?? .portrait
    }
}
