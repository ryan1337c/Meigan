//
//  ARSceneView.Coordinator+UpdateLoop.swift
//  Meigan
//
//  Per-frame RealityKit scene update: reticle smoothing, validity debounce, mode previews.
//

import ARKit
import Combine
import RealityKit
import SwiftUI
import UIKit

extension ARSceneView.Coordinator {
    // MARK: - Per-frame update loop

    private func publishFlattenScanCornersReady(_ arView: ARView) {
        let ready: Bool
        if isFlattenMode,
           flattenAdjustingPointIndex == nil,
           committedSegments.count == 3,
           draftSegmentStart == nil {
            ready = flattenMode.scanCornersVisible(in: arView)
        } else {
            ready = false
        }
        guard ready != lastFlattenScanCornersReady else { return }
        lastFlattenScanCornersReady = ready
        DispatchQueue.main.async {
            self.flattenScanCornersReady = ready
        }
    }

    func startUpdateLoop() {
        guard let arView else { return }
        // Re-apply after `session.run`, which can restore LiDAR mesh lighting shadows.
        ARSceneRenderPolicy.apply(to: arView, modeRaw: appliedMeasurementModeRaw)

        updateSubscription = arView.scene.subscribe(to: SceneEvents.Update.self) {
            [weak self] _ in
            guard let self = self, let arView = self.arView else { return }
            self.publishFlattenScanCornersReady(arView)
            let now = CACurrentMediaTime()

            guard let currentFrame = arView.session.currentFrame else {
                self.consecutiveBadTrackingFrames += 1
                if self.consecutiveBadTrackingFrames >= self.badTrackingThreshold {
                    self.hideRing()
                }
                return
            }

            self.updateLidarSweepGuide(from: currentFrame, now: now)

            // Update lighting guidance
            self.updateSmoothedAmbientIntensity(currentFrame.lightEstimate)
            self.updateTooDarkLightingDebounced()

            // Custom motion detection (replaces ARKit's excessive motion)
            let currentTransform = currentFrame.camera.transform
            let currentPos = SIMD3<Float>(
                currentTransform.columns.3.x,
                currentTransform.columns.3.y,
                currentTransform.columns.3.z
            )
            self.updateOverlaySceneMeshClearance(cameraWorld: currentPos)

            if let lastTransform = self.lastCameraTransform {
                let lastPos = SIMD3<Float>(
                    lastTransform.columns.3.x,
                    lastTransform.columns.3.y,
                    lastTransform.columns.3.z
                )
                let displacement = simd_distance(currentPos, lastPos)
                let rotationDelta = Self.rotationDeltaRadians(from: lastTransform, to: currentTransform)
                let motionScore = self.customExcessiveMotionDisplacementWeight * displacement
                    + self.customExcessiveMotionRotationWeight * rotationDelta

                if motionScore > self.customExcessiveMotionThreshold {
                    self.customExcessiveMotionFrameCount += 1
                    if self.customExcessiveMotionFrameCount >= self.customExcessiveMotionShowThreshold {
                        if !self.customExcessiveMotionActive {
                            self.customExcessiveMotionActive = true
                            self.publishCustomExcessiveMotion(true)
                        }
                    }
                } else {
                    // Decay counter
                    if self.customExcessiveMotionFrameCount > 0 {
                        self.customExcessiveMotionFrameCount -= 1
                    }
                    if self.customExcessiveMotionFrameCount == 0 && self.customExcessiveMotionActive {
                        self.customExcessiveMotionActive = false
                        self.publishCustomExcessiveMotion(false)
                    }
                }
            }
            self.lastCameraTransform = currentTransform

            switch currentFrame.camera.trackingState {
                case .normal:
                    updateARKitTrackingGuide(nil)
                    consecutiveBadTrackingFrames = 0

                case .limited(let reason):
                    consecutiveBadTrackingFrames += 1
                    updateARKitTrackingGuide(reason == .insufficientFeatures ? reason : nil)
                    updatePlacementGuide(.none)
                    if consecutiveBadTrackingFrames >= badTrackingThreshold {
                        hideRing()
                    } else {
                        holdReticleOnCenterRay(arView: arView, cameraWorld: currentPos)
                    }
                    return

                case .notAvailable:
                    consecutiveBadTrackingFrames += 1
                    updateARKitTrackingGuide(nil)
                    updatePlacementGuide(.none)
                    if consecutiveBadTrackingFrames >= badTrackingThreshold {
                        hideRing()
                    } else {
                        holdReticleOnCenterRay(arView: arView, cameraWorld: currentPos)
                    }
                    return
            }
            // if currentFrame.camera.trackingState != .normal {
            //     self.consecutiveBadTrackingFrames += 1
            //     if self.consecutiveBadTrackingFrames >= self.badTrackingThreshold {
            //         self.hideRing()
            //     }
            //     return
            // }
            // self.consecutiveBadTrackingFrames = 0

            // Hide the ring if coaching is active
            if self.isCoachingActive {
                self.updatePlacementGuide(.none)
                self.hideRing()
                return
            }

            if self.isFlattenScanSnapshotCaptureActive || self.isFlattenScanActive {
                self.hideReticleVisuals()
                self.updatePlacementGuide(.none)
                self.updatePinAutolockHaptics(pinWorld: nil)
                self.latestPinAutolockWorld = nil
                self.lineMidHoverDotEntity?.isEnabled = false
                DispatchQueue.main.async { self.hasValidTarget = false }
                return
            }

            if self.displayedTrackingGuideIssue != .none {
                self.updatePlacementGuide(.none)
                self.updatePinAutolockHaptics(pinWorld: nil)
                self.latestPinAutolockWorld = nil
                self.lineMidHoverDotEntity?.isEnabled = false
                self.hideRing()
                return
            }

            let center = CGPoint(x: arView.bounds.midX, y: arView.bounds.midY)
            let ct = currentFrame.camera.transform
            let camForLabel = SIMD3<Float>(ct.columns.3.x, ct.columns.3.y, ct.columns.3.z)
            let camUp = simd_normalize(SIMD3<Float>(ct.columns.1.x, ct.columns.1.y, ct.columns.1.z))

            if self.isIdentifyMode {
                self.hideReticleVisuals()
                self.updatePlacementGuide(.none)
                self.updatePinAutolockHaptics(pinWorld: nil)
                self.latestPinAutolockWorld = nil
                self.lineMidHoverDotEntity?.isEnabled = false
                self.currentMode.updateAfterReticle(
                    reticleWorld: .zero,
                    camWorld: camForLabel,
                    camUp: camUp
                )
                DispatchQueue.main.async { self.hasValidTarget = false }
                return
            }

            if !self.reticleViewIsSettled(arView) {
                self.hideReticleVisuals()
                DispatchQueue.main.async { self.hasValidTarget = false }
                return
            }

            self.currentMode.resetAutolockBookkeepingIfNeeded()
            if !self.committedSegments.isEmpty {
                self.updateCommittedSegmentLabelsHoverAndMidDot(
                    arView: arView,
                    screenCenter: center,
                    camForLabel: camForLabel,
                    camUp: camUp
                )
            } else {
                self.lineMidHoverDotEntity?.isEnabled = false
            }

            if self.isDesignMode {
                self.updateDesignPlacedBillboards(camWorld: camForLabel, camUp: camUp)
            }

            let camPos = SIMD3<Float>(
                currentFrame.camera.transform.columns.3.x,
                currentFrame.camera.transform.columns.3.y,
                currentFrame.camera.transform.columns.3.z
            )
            let centerRay = arView.ray(through: center)

            // Nearest visible surface across LiDAR mesh + existing planes + estimated planes.
            let hit = self.raycastReticle(
                from: center,
                centerRay: centerRay,
                cameraPosition: camPos,
                in: arView
            )

            func registerMiss() {
                self.consecutiveHits = 0
                self.consecutiveMisses += 1
                if self.consecutiveMisses >= self.missThreshold {
                    self.hideRing()
                }
            }

            let pinCandidates = self.currentMode.pinCandidates()
            let pinLockWorld = Self.linePinpointScreenAutolockWorld(
                candidates: pinCandidates,
                arView: arView,
                screenCenter: center
            )

            enum AimClassification {
                case tooClose
                case noSurface
                case valid(targetPos: SIMD3<Float>, useCameraFacingNormal: Bool)
            }

            let aimClassification: AimClassification
            if let pin = pinLockWorld {
                let distance = simd_distance(pin, camPos)
                if distance < self.minReticlePlacementDistanceMeters {
                    aimClassification = .tooClose
                } else if distance > 3.0 {
                    aimClassification = .noSurface
                } else {
                    // When snapping to an endpoint/mid off the current raycast plane, orient the ring toward the camera.
                    aimClassification = .valid(targetPos: pin, useCameraFacingNormal: true)
                }
            } else if let h = hit {
                let distance = simd_distance(h.position, camPos)
                if distance < self.minReticlePlacementDistanceMeters {
                    aimClassification = .tooClose
                } else if distance > 3.0 {
                    aimClassification = .noSurface
                } else {
                    aimClassification = .valid(targetPos: h.position, useCameraFacingNormal: false)
                }
            } else {
                aimClassification = .noSurface
            }

            let targetPos: SIMD3<Float>
            let useCameraFacingNormal: Bool
            /// True when this frame is a raycast miss inside the debounce window and the ring is
            /// being held on the center ray at the last depth (cosmetic + placement coherence).
            var isHeldMiss = false
            switch aimClassification {
            case .tooClose:
                self.updatePlacementGuide(.tooClose)
                self.updatePinAutolockHaptics(pinWorld: nil)
                self.latestPinAutolockWorld = nil
                // Too-close is promoted guidance: hide immediately so crosshair/+ reflect invalid aim
                // without waiting for missThreshold debounce.
                self.hideRing()
                return
            case .noSurface:
                self.updatePlacementGuide(.findNearbySurface)
                self.updatePinAutolockHaptics(pinWorld: nil)
                self.latestPinAutolockWorld = nil
                registerMiss()
                // Inside the miss debounce window the ring is still shown. Rather than leaving it
                // parked at a stale world position (which drifts off the dot as the camera moves),
                // hold it on the current center ray at the last known depth. Once the threshold
                // trips, registerMiss() has hidden the ring and we fall out here.
                guard self.ringEntity?.isEnabled == true,
                      let held = self.heldReticleTarget(ray: centerRay) else {
                    return
                }
                targetPos = held
                useCameraFacingNormal = false
                isHeldMiss = true
            case .valid(let classifiedPos, let classifiedUseCameraFacingNormal):
                self.updatePlacementGuide(.none)
                targetPos = classifiedPos
                useCameraFacingNormal = classifiedUseCameraFacingNormal
            }

            if !isHeldMiss {
                self.updatePinAutolockHaptics(pinWorld: pinLockWorld)
                self.latestPinAutolockWorld = pinLockWorld

                // Valid aim (surface raycast and/or line pinpoint autolock)
                self.consecutiveMisses = 0
                let ringWasVisible = self.ringEntity?.isEnabled == true
                if !ringWasVisible {
                    self.consecutiveHits += 1
                    guard self.consecutiveHits >= self.showThreshold else { return }
                }
            }

            // Stable rotation: low-pass the normal before building basis (reduces visible spin on 3-arc ring).
            var rawNormal: SIMD3<Float>
            if isHeldMiss, let heldNormal = self.smoothNormal {
                // Keep the last surface orientation; don't tilt toward the camera for a few frames.
                rawNormal = heldNormal
            } else if useCameraFacingNormal {
                rawNormal = simd_normalize(camPos - targetPos)
            } else if let h = hit {
                rawNormal = h.normal
            } else {
                rawNormal = simd_normalize(camPos - targetPos)
            }
            // The ring mesh is single-sided (+Y front). ARKit plane normals can point away from the
            // viewer (vertical planes with flipped Y, ceilings/undersides), which would back-face
            // cull the whole ring while the dot stays visible. Always face the camera hemisphere.
            if simd_dot(rawNormal, camPos - targetPos) < 0 {
                rawNormal = -rawNormal
            }
            if !isHeldMiss {
                self.latestReticleSurfaceNormal = rawNormal
            }
            let normal: SIMD3<Float>
            if let prevN = self.smoothNormal {
                normal = simd_normalize(simd_mix(prevN, rawNormal, SIMD3<Float>(repeating: self.normalSmoothAlpha)))
            } else {
                normal = rawNormal
            }
            self.smoothNormal = normal

            let camFwd = -SIMD3<Float>(
                currentFrame.camera.transform.columns.2.x,
                currentFrame.camera.transform.columns.2.y,
                currentFrame.camera.transform.columns.2.z
            )
            let projected = camFwd - simd_dot(camFwd, normal) * normal
            let ref: SIMD3<Float>
            if simd_length(projected) > 0.001 {
                ref = simd_normalize(projected)
            } else {
                ref = abs(simd_dot(normal, SIMD3<Float>(0, 1, 0))) < 0.99
                    ? SIMD3<Float>(0, 1, 0)
                    : SIMD3<Float>(0, 0, 1)
            }
            let tangentX = simd_normalize(simd_cross(ref, normal))
            let tangentZ = simd_cross(tangentX, normal)
            let targetRot = simd_quatf(simd_float3x3(columns: (tangentX, normal, tangentZ)))

            // Depth and tilt are smoothed; the ring stays on the live screen-center
            // ray (pin autolock snaps to the pin). Placement uses this same pose so
            // the preview, ring, and child dot agree.
            let pose = self.rayLockedReticlePose(
                targetPos: targetPos,
                targetRot: targetRot,
                centerRay: centerRay,
                snapToWorldTarget: useCameraFacingNormal,
                now: now
            )
            let pos = pose.pos
            let rot = pose.rot

            self.smoothPosition = pos
            self.smoothRotation = rot

            let displayPos = OverlaySceneMeshClearance.displayPosition(
                of: pos,
                cameraWorld: camForLabel,
                meshClearance: self.isMeshClearanceEnabled
            )
            self.ringEntity?.position = displayPos
            self.ringEntity?.orientation = rot
            self.updateReticleDotScale(ringDisplayPosition: displayPos, cameraWorld: camForLabel)
            self.ringEntity?.isEnabled = true
            self.latestReticleWorldPosition = pos

            self.currentMode.updateAfterReticle(
                reticleWorld: pos,
                camWorld: camForLabel,
                camUp: camUp
            )

            // A valid aim still enables placing even if Design hid the ring (blocked / selected).
            DispatchQueue.main.async { self.hasValidTarget = true }
        }
    }
}
