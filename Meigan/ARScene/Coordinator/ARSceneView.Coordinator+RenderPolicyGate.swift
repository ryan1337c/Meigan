//
//  ARSceneView.Coordinator+RenderPolicyGate.swift
//  Meigan
//
//  Session-delegate hooks: one-shot render-policy re-apply on a session's first frame and first
//  mesh anchor, plus a throttled haptics prepare so the first tap has no engine start-up cost.
//

import ARKit
import OSLog
import RealityKit

private let renderPolicyLog = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Meigan", category: "RenderPolicy")

extension ARSceneView.Coordinator {
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        if renderPolicyGate.consumeFirstFrame() {
            reapplyRenderPolicy(reason: "first frame")
        }
        if hapticFeedbackEnabled {
            MeasurementHaptics.prepareIfIdle()
        }
    }

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        reapplyRenderPolicyForMeshAnchors(anchors)
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        reapplyRenderPolicyForMeshAnchors(anchors)
    }

    private func reapplyRenderPolicyForMeshAnchors(_ anchors: [ARAnchor]) {
        guard renderPolicyGate.consumeFirstMesh(containsMeshAnchor: anchors.contains(where: { $0 is ARMeshAnchor })) else {
            return
        }
        reapplyRenderPolicy(reason: "first mesh anchor")
    }

    /// Compare-before-write: only touches RealityKit when it changed the options behind our back.
    private func reapplyRenderPolicy(reason: String) {
        guard let arView else { return }
        if ARSceneRenderPolicy.apply(to: arView, modeRaw: appliedMeasurementModeRaw) {
            renderPolicyLog.notice("RealityKit changed render options by \(reason, privacy: .public); policy re-applied")
        }
    }
}
