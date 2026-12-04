//
//  ARSceneView.Coordinator+LidarSweep.swift
//  Meigan
//
//  Feeds the LiDAR room-sweep guide from each AR frame and publishes banner
//  visibility through `DesignSceneStatus`. Kept out of `ARSceneView.swift`.
//

import ARKit
import Foundation

extension ARSceneView.Coordinator {
    func updateLidarSweepGuide(from frame: ARFrame, now: TimeInterval) {
        let state = designCoordinatorState
        let meshCount = frame.anchors.reduce(into: 0) { count, anchor in
            if anchor is ARMeshAnchor { count += 1 }
        }
        let wasShowing = state.lastPublishedStatus.showsLidarSweepBanner
        state.lidarSweepGuide.ingest(
            cameraTransform: frame.camera.transform,
            meshAnchorCount: meshCount,
            now: now,
            coachingActive: isCoachingActive
        )
        guard state.lidarSweepGuide.shouldShow != wasShowing else { return }
        publishDesignSceneStatus(
            hasValidSurface: state.lastPublishedStatus.hasValidSurface,
            isValidPlacement: state.lastPublishedStatus.isValidPlacement
        )
    }

    /// New world-tracking session (existing anchors removed). The banner may be shown once more.
    func resetLidarSweepGuide() {
        let state = designCoordinatorState
        state.lidarSweepGuide.reset()
        guard state.lastPublishedStatus.showsLidarSweepBanner else { return }
        publishDesignSceneStatus(
            hasValidSurface: state.lastPublishedStatus.hasValidSurface,
            isValidPlacement: state.lastPublishedStatus.isValidPlacement
        )
    }
}
