import CoreGraphics
import Foundation

/// A confirmed track as seen by Vision-tracker selection.
struct IdentifyVisionCandidate: Equatable {
    let id: UUID
    let viewRect: CGRect
    /// On-screen speed of the box center that the filter predicts, in points per second.
    let speed: CGFloat
    /// Track ranking score (confidence, centrality, proximity).
    let score: CGFloat
    /// Detector box from the latest detection frame; nil when the detector missed the track.
    let detectedRect: CGRect?
}

/// Picks which tracks get a Vision tracker. Vision costs more per box than the Kalman filter,
/// so only the few boxes that gain the most from it (moving, large, confident) are followed.
enum IdentifyVisionTrackSelection {
    static func select(
        _ candidates: [IdentifyVisionCandidate],
        active: Set<UUID>,
        referenceArea: CGFloat,
        config: IdentifyTrackingConfig.VisionTracking
    ) -> [IdentifyVisionCandidate] {
        guard config.maxTrackedBoxes > 0 else { return [] }
        let ranked = candidates.map { candidate in
            (candidate: candidate,
             priority: priority(of: candidate, isActive: active.contains(candidate.id),
                                referenceArea: referenceArea, config: config))
        }
        return ranked
            .sorted {
                if $0.priority != $1.priority { return $0.priority > $1.priority }
                return $0.candidate.id.uuidString < $1.candidate.id.uuidString // stable tie breaking
            }
            .prefix(config.maxTrackedBoxes)
            .map { $0.candidate }
    }

    /// Track score plus bonuses for motion, size, and already having a tracker (avoids churn).
    static func priority(
        of candidate: IdentifyVisionCandidate,
        isActive: Bool,
        referenceArea: CGFloat,
        config: IdentifyTrackingConfig.VisionTracking
    ) -> CGFloat {
        let motion = config.speedNormalization > 0 ? min(candidate.speed / config.speedNormalization, 1) : 0
        let area = candidate.viewRect.width * candidate.viewRect.height
        let size = referenceArea > 0 ? min(area / referenceArea, 1) : 0
        return candidate.score
            + config.speedWeight * motion
            + config.areaWeight * size
            + (isActive ? config.incumbentBonus : 0)
    }
}

/// What to change in the running Vision trackers after a detection frame.
struct IdentifyVisionSyncPlan: Equatable {
    /// Tracks to (re)start a tracker for, with the seed box.
    var seeds: [UUID: CGRect]
    /// Tracks whose tracker should stop.
    var drops: Set<UUID>
}

/// Start/stop rules for Vision trackers.
enum IdentifyVisionTrackingRules {
    private static let unitRect = CGRect(x: 0, y: 0, width: 1, height: 1)

    /// Selected tracks the detector just saw are re-seeded from the detector box; trackers whose
    /// track is no longer selected stop; selected tracks the detector missed keep their tracker,
    /// which is what holds a box in place through detector misses.
    static func plan(selected: Set<UUID>, seeds: [UUID: CGRect], active: Set<UUID>) -> IdentifyVisionSyncPlan {
        IdentifyVisionSyncPlan(seeds: seeds.filter { selected.contains($0.key) },
                               drops: active.subtracting(selected))
    }

    /// Whether a tracker's latest observation (Vision normalized space) is still trustworthy.
    static func shouldKeep(confidence: Float, visionRect: CGRect,
                           config: IdentifyTrackingConfig.VisionTracking) -> Bool {
        guard confidence >= config.minimumObservationConfidence, !visionRect.isEmpty else { return false }
        return IdentifyBoxGeometry.visibleFraction(of: visionRect, in: unitRect) >= config.minimumVisibleFraction
    }
}
