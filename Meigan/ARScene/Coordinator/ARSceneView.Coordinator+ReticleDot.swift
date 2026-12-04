//
//  ARSceneView.Coordinator+ReticleDot.swift
//  Meigan
//
//  Crosshair hide/reset, ray-locked ring pose, and the 2D dot bound to the ring.
//

import ARKit
import RealityKit
import simd
import UIKit

extension ARSceneView.Coordinator {
    /// Hide the ring and dot and clear lerp state so the next aim snaps into place.
    /// Does not clear measurements, Design preview, or `hasValidTarget`.
    func hideReticleVisuals() {
        ringEntity?.isEnabled = false
        reticleDot?.hide()
        resetReticleSmoothingState()
    }

    func resetReticleSmoothingState() {
        smoothPosition = nil
        smoothRotation = nil
        smoothNormal = nil
        lastUpdateTime = 0
        lastRawTargetPos = nil
        lastRawReticleDepthMeters = nil
        smoothedTargetSpeed = 0
        lastReticleDepthMeters = nil
    }

    func setupReticleDot(in arView: ARView) {
        if reticleDot == nil {
            reticleDot = ReticleCenterDotController()
        }
        reticleDot?.attach(to: arView)
        reticleDot?.hide()
    }

    func teardownReticleDot() {
        reticleDot?.detach()
        reticleDot = nil
    }

    /// `true` when the AR view has a real size that has stayed put for a couple of frames.
    func reticleViewIsSettled(_ arView: ARView) -> Bool {
        reticleDot?.noteViewSize(arView.bounds.size) ?? ReticleRayLock.isSettledViewSize(arView.bounds.size)
    }

    /// Depth-smoothed pose on the live screen-center ray, or snapped to `targetPos`
    /// when `snapToWorldTarget` is set (line pinpoint autolock).
    func rayLockedReticlePose(
        targetPos: SIMD3<Float>,
        targetRot: simd_quatf,
        arView: ARView,
        screenCenter: CGPoint,
        snapToWorldTarget: Bool,
        now: CFTimeInterval
    ) -> (pos: SIMD3<Float>, rot: simd_quatf) {
        let dt: Float = lastUpdateTime > 0 ? Float(now - lastUpdateTime) : 0
        let rot = blendedReticleRotation(toward: targetRot, dt: dt)

        let pos: SIMD3<Float>
        if snapToWorldTarget {
            pos = targetPos
            lastReticleDepthMeters = simd_length(targetPos - (arView.ray(through: screenCenter)?.origin ?? targetPos))
            lastRawReticleDepthMeters = lastReticleDepthMeters
        } else if let ray = arView.ray(through: screenCenter) {
            let rawDepth = ReticleRayLock.depthAlongRay(
                origin: ray.origin,
                direction: ray.direction,
                point: targetPos
            )
            let blended = ReticleRayLock.blendDepth(
                previous: lastReticleDepthMeters,
                target: rawDepth,
                dt: dt,
                previousRaw: lastRawReticleDepthMeters,
                smoothedSpeed: smoothedTargetSpeed
            )
            smoothedTargetSpeed = blended.smoothedSpeed
            lastRawReticleDepthMeters = rawDepth
            lastReticleDepthMeters = blended.depth
            pos = ReticleRayLock.worldPosition(
                rayOrigin: ray.origin,
                rayDirection: ray.direction,
                depth: blended.depth
            )
        } else {
            pos = targetPos
        }

        lastUpdateTime = now
        lastRawTargetPos = targetPos
        return (pos, rot)
    }

    func publishReticleDot(ringWorld: SIMD3<Float>, in arView: ARView, visible: Bool) {
        let projected = visible ? arView.project(ringWorld) : nil
        reticleDot?.update(projectedPoint: projected, in: arView, visible: visible)
    }

    private func blendedReticleRotation(toward targetRot: simd_quatf, dt: Float) -> simd_quatf {
        guard let prevRot = smoothRotation, lastUpdateTime > 0 else {
            return targetRot
        }
        let clampedDt = min(max(dt, 0.001), 0.1)
        let velocityFactor = min(smoothedTargetSpeed / ReticleRayLock.speedReferenceMetersPerSecond, 1)
        let rotAlpha: Float = 0.035 + velocityFactor * 0.22
        let rotT = 1 - pow(1 - rotAlpha, clampedDt * 60)
        return simd_slerp(prevRot, targetRot, rotT)
    }
}
