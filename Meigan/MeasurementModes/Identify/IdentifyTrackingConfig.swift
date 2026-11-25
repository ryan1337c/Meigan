import CoreGraphics
import Foundation

/// Tunables for Identify's tracking pipeline, grouped by the component that owns them.
/// Units: view points and seconds.
struct IdentifyTrackingConfig {
    struct Kalman {
        /// Process noise (acceleration variance) for box center x/y. Higher = follows motion
        /// faster but smooths less.
        var positionProcessNoise: CGFloat = 30_000
        /// Measurement noise (variance) for box center x/y: roughly YOLO's per-frame jitter².
        var positionMeasurementNoise: CGFloat = 36
        /// Width and height are filtered as logarithms, so their noise is relative to the box size
        /// (in ln units², 0.03² ≈ 3% detector size jitter). Process noise is far lower than for
        /// position so size barely drifts; the maneuver gate still passes a genuine change of
        /// more than ~10% (object approaching) at once.
        var logSizeProcessNoise: CGFloat = 0.02
        var logSizeMeasurementNoise: CGFloat = 0.0009
        var logSizeInitialRateVariance: CGFloat = 1
        /// Fraction of the estimated size growth rate kept after one second. Near zero, so a
        /// size change stops right after the measurements stop asking for it.
        var sizeRateRetentionPerSecond: CGFloat = 0.3
        /// Whether latency lead also extrapolates size. Off: only position is projected ahead.
        var extrapolatesSize = false
        /// Initial uncertainty of a new track's velocity (variance).
        var initialRateVariance: CGFloat = 10_000
        /// Smallest box side the filter will output.
        var minimumSide: CGFloat = 4
        /// A measurement this many standard deviations from the prediction counts as a maneuver
        /// (sudden start, stop or turn); the filter then trusts it almost fully instead of easing in.
        /// 0 disables maneuver handling.
        var maneuverGateSigmas: CGFloat = 3
        /// How much of a maneuver's surprise is added back as uncertainty. 1 ≈ snap in one frame.
        var maneuverInflation: CGFloat = 1
        /// Normalized squared innovation (surprise in σ², ~1 is normal jitter) at which latency
        /// lead is fully withdrawn. Lower = less overshoot on stops, more lag on steady motion.
        var leadConfidenceThreshold: CGFloat = 6
        /// Weight on the previous lead confidence while it recovers (it drops instantly).
        var leadConfidenceSmoothing: CGFloat = 0.5
    }

    struct Presence {
        /// Existence EMA weight on the previous value. A miss feeds 0, so it decays by this factor.
        var existenceDecay: Float = 0.8
        /// Tracks whose existence falls below this are dropped.
        var dropThreshold: Float = 0.2
        /// Displayed-confidence EMA weight on the previous value.
        var confidenceSmoothing: Float = 0.6
        /// Floor for a coasting box's opacity so it stays readable while fading.
        var minimumOpacity: CGFloat = 0.35
    }

    struct Coasting {
        /// Hard cap on consecutive misses, independent of existence.
        var maxMissFrames = 8
        /// Velocity multiplier applied per missed frame so a lost box slows instead of flying off.
        var velocityDamping: CGFloat = 0.8
        /// A coasting box is dropped once less than this fraction of it is inside the visible area.
        var minimumVisibleFraction: CGFloat = 0.5
        /// Cap on how far ahead boxes are projected to cover detection latency.
        var maxLatencyLead: TimeInterval = 0.25
        /// Clamp for the time step between inference frames.
        var minFrameInterval: TimeInterval = 0.01
        var maxFrameInterval: TimeInterval = 0.5
    }

    struct Display {
        /// Jumps in a shown box after a new detection are eased over this long instead of
        /// snapping. 0 disables easing.
        var correctionBlendDuration: TimeInterval = 0.08
    }

    struct Association {
        var matchIoUThreshold: CGFloat = 0.3
        /// Looser IoU for coasting tracks so a re-detected object re-attaches to its track.
        var coastingMatchIoUThreshold: CGFloat = 0.1
        /// Centers within this fraction of the larger box side count as the same object
        /// (duplicate suppression against coasting tracks).
        var coastingCenterDistanceFactor: CGFloat = 0.75
        /// Same-frame detections overlapping a more confident one above this IoU are duplicates.
        var duplicateIoUThreshold: CGFloat = 0.6
        /// Confidence needed to start a new track.
        var spawnConfidenceThreshold: Float = 0.55
        /// Matched frames required before a track is shown.
        var minHitsToDisplay = 2
    }

    struct Labels {
        /// Per-frame decay of each label's accumulated confidence on a track.
        var scoreDecay: Float = 0.7
        /// A competing label must beat the shown label's score by this factor to replace it.
        var switchMargin: Float = 1.25
        var minimumScore: Float = 0.01
    }

    struct VisionTracking {
        /// Follow the top tracks with Vision's object tracker between detections.
        /// false = detector + Kalman only (for A/B comparisons).
        var isEnabled = true
        /// Seconds between Vision tracking steps (30 Hz). Boxes still redraw every display frame
        /// from the filter's prediction. Profiled on iPad Air 5: ~2.75 ms CPU per perform call, about
        /// two thirds of it converting the camera frame, so this rate is the main cost lever.
        var trackingInterval: TimeInterval = 1.0 / 30
        /// Most tracks followed by Vision at once; the rest use detector + Kalman only. Extra boxes
        /// share each frame conversion, so each one adds only ~0.2-0.5 ms per perform call.
        var maxTrackedBoxes = 6
        /// A tracker whose observation confidence falls below this is stopped.
        var minimumObservationConfidence: Float = 0.3
        /// A tracker is stopped once less than this fraction of its box is inside the image.
        var minimumVisibleFraction: CGFloat = 0.5
        // Selection priority = track score + speedWeight·motion + areaWeight·size (+ incumbentBonus).
        /// Priority added for a box moving at `speedNormalization` points/s or faster.
        var speedWeight: CGFloat = 0.5
        var speedNormalization: CGFloat = 300
        /// Priority added for a box covering the whole visible area, scaled by its area fraction.
        var areaWeight: CGFloat = 0.3
        /// Bonus for tracks Vision already follows, so the selection doesn't churn trackers.
        var incumbentBonus: CGFloat = 0.1
        /// Look-ahead used to read each track's speed from its filter.
        var speedSampleInterval: TimeInterval = 0.1
    }

    struct SizeSteadiness {
        /// Hold a still object's size against small detector size jitter (filter updates and
        /// Vision re-seeds). false = previous behaviour, for A/B comparisons.
        var isEnabled = true
        /// Center speed (points/s) below which a track counts as stationary.
        var stationarySpeed: CGFloat = 20
        /// Per-side relative size difference treated as jitter while stationary (0.04 = 4%).
        var relativeDeadband: CGFloat = 0.04
    }

    var kalman = Kalman()
    var presence = Presence()
    var coasting = Coasting()
    var display = Display()
    var association = Association()
    var labels = Labels()
    var sizeSteadiness = SizeSteadiness()
    var visionTracking = VisionTracking()

    static let standard = IdentifyTrackingConfig()
}
