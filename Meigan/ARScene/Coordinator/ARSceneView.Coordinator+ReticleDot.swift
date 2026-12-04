//
//  ARSceneView.Coordinator+ReticleDot.swift
//  Meigan
//
//  Crosshair hide/reset, ray-locked ring pose, tracking-flicker hold, and 3D center dot scaling.
//

import ARKit
import RealityKit
import simd
import UIKit

extension ARSceneView.Coordinator {
    /// Hide the ring (and its child center dot) and clear lerp state so the next aim snaps into place.
    /// Does not clear measurements, Design preview, or `hasValidTarget`.
    func hideReticleVisuals() {
        ringEntity?.isEnabled = false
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

    /// `true` when the AR view has a real size that has stayed put for a couple of frames.
    func reticleViewIsSettled(_ arView: ARView) -> Bool {
        reticleViewSettler.noteViewSize(arView.bounds.size)
    }

    /// Depth-smoothed pose on the live screen-center ray, or snapped to `targetPos`
    /// when `snapToWorldTarget` is set (line pinpoint autolock).
    func rayLockedReticlePose(
        targetPos: SIMD3<Float>,
        targetRot: simd_quatf,
        centerRay: (origin: SIMD3<Float>, direction: SIMD3<Float>)?,
        snapToWorldTarget: Bool,
        now: CFTimeInterval
    ) -> (pos: SIMD3<Float>, rot: simd_quatf) {
        let dt: Float = lastUpdateTime > 0 ? Float(now - lastUpdateTime) : 0
        let rot = blendedReticleRotation(toward: targetRot, dt: dt)

        let pos: SIMD3<Float>
        if snapToWorldTarget {
            pos = targetPos
            lastReticleDepthMeters = simd_length(targetPos - (centerRay?.origin ?? targetPos))
            lastRawReticleDepthMeters = lastReticleDepthMeters
        } else if let ray = centerRay {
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

    /// Keeps the 3D center dot at a crisp constant angular size (~6 pt) without affecting the ring.
    func updateReticleDotScale(ringDisplayPosition: SIMD3<Float>, cameraWorld: SIMD3<Float>) {
        guard let dot = reticleDotEntity else { return }
        let distance = simd_distance(cameraWorld, ringDisplayPosition)
        let radius = ReticleRayLock.dotWorldRadius(distanceMeters: distance)
        dot.scale = SIMD3<Float>(repeating: radius)
    }

    /// During brief `.limited`/`.notAvailable` tracking debounce frames, keep a visible reticle
    /// locked onto the live screen-center ray instead of letting it freeze in world space.
    func holdReticleOnCenterRay(arView: ARView, cameraWorld: SIMD3<Float>) {
        guard ringEntity?.isEnabled == true else { return }
        let center = CGPoint(x: arView.bounds.midX, y: arView.bounds.midY)
        guard let held = heldReticleTarget(ray: arView.ray(through: center)) else {
            hideRing()
            return
        }
        let displayPos = OverlaySceneMeshClearance.displayPosition(
            of: held,
            cameraWorld: cameraWorld,
            meshClearance: isMeshClearanceEnabled
        )
        ringEntity?.position = displayPos
        updateReticleDotScale(ringDisplayPosition: displayPos, cameraWorld: cameraWorld)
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
