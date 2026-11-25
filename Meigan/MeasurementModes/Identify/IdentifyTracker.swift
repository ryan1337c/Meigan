import CoreGraphics
import Foundation

/// Associates per-frame detections with persistent tracks so boxes and labels stay stable.
///
/// Each track owns a box filter (Kalman by default) that smooths jitter and predicts the box
/// while the detector misses it, plus a presence model that decays confidence on misses and
/// fades the box out instead of dropping it abruptly.
///
/// When camera poses are supplied, boxes are moved with the camera through each track's world
/// anchor, so the filter's velocity only has to model the object's own motion.
final class IdentifyTracker {
    typealias BoxFilterFactory = (CGRect) -> any IdentifyBoxFiltering

    // MARK: - Properties

    private var tracks: [IdentifyTrack] = []
    private var lastFrameTimestamp: TimeInterval?
    /// Camera pose of the last inference frame; track states are expressed in its view.
    private var lastCamera: (any IdentifyViewProjecting)?
    private let config: IdentifyTrackingConfig
    private let makeFilter: BoxFilterFactory

    init(config: IdentifyTrackingConfig = .standard, makeFilter: BoxFilterFactory? = nil) {
        self.config = config
        let kalman = config.kalman
        let steadiness = config.sizeSteadiness
        self.makeFilter = makeFilter ?? {
            IdentifyKalmanBoxFilter(rect: $0, config: kalman, steadiness: steadiness)
        }
    }

    // MARK: - Actions

    func reset() {
        tracks = []
        lastFrameTimestamp = nil
        lastCamera = nil
    }

    /// Keeps only the most confident detection among heavily overlapping ones, regardless of label.
    func suppressOverlaps(_ detections: [IdentifyDetection]) -> [IdentifyDetection] {
        var kept: [IdentifyDetection] = []
        for det in detections.sorted(by: { $0.confidence > $1.confidence }) {
            let isDuplicate = kept.contains {
                IdentifyBoxGeometry.iou($0.viewRect, det.viewRect) > config.association.duplicateIoUThreshold
            }
            if !isDuplicate { kept.append(det) }
        }
        return kept
    }

    /// Updates tracks with one inference frame's detections and returns the confirmed tracks.
    /// - Parameters:
    ///   - frameTimestamp: capture time of the frame the detections came from.
    ///   - displayTimestamp: now, on the same clock; boxes are projected forward by the gap.
    ///   - visibleRect: the drawable area; coasting boxes that leave it are dropped.
    ///   - frameCamera: camera pose of the frame the detections came from.
    ///   - displayCamera: camera pose now; boxes are shifted by the camera motion since the frame.
    ///   - visionTrackedIDs: tracks Vision is following. Their boxes come from Vision's fresher
    ///     measurements (Vision is re-seeded from this frame), so the detection only updates
    ///     label and presence, and a miss doesn't slow the box down.
    func update(
        with detections: [IdentifyDetection],
        frameTimestamp: TimeInterval,
        displayTimestamp: TimeInterval,
        visibleRect: CGRect,
        frameCamera: (any IdentifyViewProjecting)? = nil,
        displayCamera: (any IdentifyViewProjecting)? = nil,
        visionTrackedIDs: Set<UUID> = []
    ) -> [IdentifyDetection] {
        let shownBefore = shownRects(at: displayTimestamp, camera: displayCamera)
        followCamera(to: frameCamera)
        predictTracks(to: frameTimestamp)

        let matches = matchTracks(to: detections)
        var matchedDetectionIndices = Set<Int>()
        var updatedTracks: [IdentifyTrack] = []
        var coastingTracks: [IdentifyTrack] = []

        for (trackIndex, var track) in tracks.enumerated() {
            if let detectionIndex = matches[trackIndex] {
                apply(detections[detectionIndex], to: &track,
                      correctsBox: !visionTrackedIDs.contains(track.id))
                matchedDetectionIndices.insert(detectionIndex)
                updatedTracks.append(track)
            } else {
                coast(&track, dampsVelocity: !visionTrackedIDs.contains(track.id))
                if shouldKeepCoasting(track, visibleRect: visibleRect) {
                    updatedTracks.append(track)
                    coastingTracks.append(track)
                }
            }
        }

        for (detectionIndex, det) in detections.enumerated()
        where !matchedDetectionIndices.contains(detectionIndex) {
            guard det.confidence >= config.association.spawnConfidenceThreshold else { continue }
            let isPlausiblyExisting = coastingTracks.contains { couldBeSameObject($0.viewRect, det.viewRect) }
            guard !isPlausiblyExisting else { continue }
            updatedTracks.append(makeTrack(from: det))
        }

        tracks = updatedTracks
        easeCorrections(from: shownBefore, at: displayTimestamp, camera: displayCamera)
        return predictedDetections(at: displayTimestamp, camera: displayCamera)
    }

    /// Confirmed tracks projected from the last inference frame to `displayTimestamp`, and moved
    /// with the camera to `camera` when given. Cheap and state-free, so it can run every display
    /// frame between detections.
    func predictedDetections(
        at displayTimestamp: TimeInterval,
        camera: (any IdentifyViewProjecting)? = nil
    ) -> [IdentifyDetection] {
        guard let lead = lead(at: displayTimestamp) else { return [] }
        return confirmedTracks.map { track in
            let target = targetRect(of: track, lead: lead, camera: camera)
            let shown = track.correctionBlend?.apply(to: target, at: displayTimestamp) ?? target
            return output(for: track, rect: shown)
        }
    }

    /// Folds Vision tracker boxes measured on `frameTimestamp`'s frame into their tracks and
    /// returns the confirmed tracks, like `update`. Tracks without a measurement are only advanced
    /// in time: misses and presence are judged by the detector alone.
    func applyVisionMeasurements(
        _ measurements: [UUID: CGRect],
        frameTimestamp: TimeInterval,
        displayTimestamp: TimeInterval,
        frameCamera: (any IdentifyViewProjecting)? = nil,
        displayCamera: (any IdentifyViewProjecting)? = nil
    ) -> [IdentifyDetection] {
        let shownBefore = shownRects(at: displayTimestamp, camera: displayCamera)
        followCamera(to: frameCamera)
        predictTracks(to: frameTimestamp)
        for index in tracks.indices {
            if let rect = measurements[tracks[index].id] {
                tracks[index].filter.correct(with: rect)
            }
        }
        easeCorrections(from: shownBefore, at: displayTimestamp, camera: displayCamera)
        return predictedDetections(at: displayTimestamp, camera: displayCamera)
    }

    /// Confirmed tracks with what Vision-tracker selection needs: box, speed, score, and the
    /// latest detector box (nil when the last detection frame missed the track).
    func visionCandidates(speedSampleInterval: TimeInterval) -> [IdentifyVisionCandidate] {
        confirmedTracks.map { track in
            let rect = track.viewRect
            let ahead = track.filter.projected(by: speedSampleInterval)
            let speed = speedSampleInterval > 0
                ? hypot(ahead.midX - rect.midX, ahead.midY - rect.midY) / CGFloat(speedSampleInterval)
                : 0
            return IdentifyVisionCandidate(id: track.id, viewRect: rect, speed: speed,
                                           score: track.score, detectedRect: track.rawRect)
        }
    }

    // MARK: - Display

    private var confirmedTracks: [IdentifyTrack] {
        tracks.filter { $0.hitCount >= config.association.minHitsToDisplay }
    }

    private func lead(at displayTimestamp: TimeInterval) -> TimeInterval? {
        guard let lastFrameTimestamp else { return nil }
        return min(max(0, displayTimestamp - lastFrameTimestamp), config.coasting.maxLatencyLead)
    }

    /// Where the filter puts the track now, before any easing.
    private func targetRect(of track: IdentifyTrack, lead: TimeInterval,
                            camera: (any IdentifyViewProjecting)?) -> CGRect {
        let shift = cameraShift(of: track, to: camera) ?? .zero
        return track.filter.projected(by: lead).offsetBy(dx: shift.dx, dy: shift.dy)
    }

    private func shownRects(at displayTimestamp: TimeInterval,
                            camera: (any IdentifyViewProjecting)?) -> [UUID: CGRect] {
        Dictionary(uniqueKeysWithValues: predictedDetections(at: displayTimestamp, camera: camera)
            .map { ($0.id, $0.viewRect) })
    }

    /// Starts easing every already-shown track from its old on-screen box to its updated one.
    private func easeCorrections(from shownBefore: [UUID: CGRect], at displayTimestamp: TimeInterval,
                                 camera: (any IdentifyViewProjecting)?) {
        guard let lead = lead(at: displayTimestamp) else { return }
        for index in tracks.indices {
            guard let before = shownBefore[tracks[index].id] else { continue }
            let target = targetRect(of: tracks[index], lead: lead, camera: camera)
            tracks[index].correctionBlend = IdentifyCorrectionBlend(
                from: before, to: target, start: displayTimestamp,
                duration: config.display.correctionBlendDuration)
        }
    }

    // MARK: - Camera motion

    /// Re-expresses every track in `camera`'s view before new detections are matched.
    private func followCamera(to camera: (any IdentifyViewProjecting)?) {
        defer { lastCamera = camera }
        for index in tracks.indices {
            if let shift = cameraShift(of: tracks[index], to: camera) {
                tracks[index].filter.translate(by: shift)
            }
        }
    }

    private func cameraShift(of track: IdentifyTrack, to camera: (any IdentifyViewProjecting)?) -> CGVector? {
        guard let anchor = track.anchorWorld, let lastCamera, let camera else { return nil }
        return IdentifyCameraMotion.screenShift(of: anchor, from: lastCamera, to: camera)
    }

    // MARK: - Lifecycle

    /// Advances every track to `frameTimestamp`. A frame older than the current state (a detection
    /// landing after a newer Vision step) is not predicted backwards.
    private func predictTracks(to frameTimestamp: TimeInterval) {
        guard let last = lastFrameTimestamp else {
            lastFrameTimestamp = frameTimestamp
            return
        }
        guard frameTimestamp >= last else { return }
        lastFrameTimestamp = frameTimestamp
        let dt = min(max(frameTimestamp - last, config.coasting.minFrameInterval),
                     config.coasting.maxFrameInterval)
        for index in tracks.indices {
            tracks[index].filter.predict(dt: dt)
        }
    }

    private func makeTrack(from det: IdentifyDetection) -> IdentifyTrack {
        IdentifyTrack(
            id: UUID(),
            label: det.label,
            filter: makeFilter(det.viewRect),
            presence: IdentifyTrackPresence(confidence: det.confidence, config: config.presence),
            labelScores: [det.label: det.confidence],
            centralityNormalized: det.centralityNormalized,
            proximityNormalized: det.proximityNormalized,
            score: det.score,
            anchorWorld: det.anchorWorld,
            rawRect: det.viewRect
        )
    }

    private func apply(_ det: IdentifyDetection, to track: inout IdentifyTrack, correctsBox: Bool = true) {
        let previousLabel = track.label
        updateLabel(of: &track, with: det)

        if track.label != previousLabel {
            track.presence.resetDisplayConfidence(to: det.confidence)
        }
        track.presence.registerHit(
            confidence: det.confidence,
            labelConfidence: det.label == track.label ? det.confidence : nil
        )
        if correctsBox { track.filter.correct(with: det.viewRect) }
        track.missFrames = 0
        track.hitCount += 1
        track.centralityNormalized = det.centralityNormalized
        track.proximityNormalized = det.proximityNormalized
        track.score = det.score
        if let anchor = det.anchorWorld { track.anchorWorld = anchor }
        track.rawRect = det.viewRect
    }

    private func coast(_ track: inout IdentifyTrack, dampsVelocity: Bool = true) {
        track.missFrames += 1
        track.rawRect = nil
        track.presence.registerMiss()
        if dampsVelocity { track.filter.dampVelocity(by: config.coasting.velocityDamping) }
    }

    private func shouldKeepCoasting(_ track: IdentifyTrack, visibleRect: CGRect) -> Bool {
        track.presence.isAlive
            && track.missFrames <= config.coasting.maxMissFrames
            && IdentifyBoxGeometry.visibleFraction(of: track.viewRect, in: visibleRect)
                >= config.coasting.minimumVisibleFraction
    }

    private func output(for track: IdentifyTrack, rect: CGRect) -> IdentifyDetection {
        let opacity = track.isCoasting ? track.presence.opacity : 1
        return IdentifyDetection(
            id: track.id,
            label: track.label,
            confidence: track.presence.displayConfidence,
            viewRect: rect,
            centralityNormalized: track.centralityNormalized,
            proximityNormalized: track.proximityNormalized,
            // Coasting tracks rank lower as they fade so live objects win display slots.
            score: track.score * opacity,
            opacity: opacity,
            anchorWorld: track.anchorWorld,
            rawViewRect: track.rawRect
        )
    }

    // MARK: - Labels

    private func updateLabel(of track: inout IdentifyTrack, with det: IdentifyDetection) {
        let labels = config.labels
        track.labelScores = track.labelScores
            .mapValues { $0 * labels.scoreDecay }
            .filter { $0.value >= labels.minimumScore }
        track.labelScores[det.label, default: 0] += det.confidence

        if let leader = track.labelScores.max(by: { $0.value < $1.value }),
           leader.key != track.label,
           leader.value > (track.labelScores[track.label] ?? 0) * labels.switchMargin {
            track.label = leader.key
        }
    }

    // MARK: - Association

    /// Greedy one-to-one assignment by descending IoU against each track's predicted box.
    /// Labels are ignored so a track keeps following its object when the label changes.
    private func matchTracks(to detections: [IdentifyDetection]) -> [Int: Int] {
        let association = config.association
        var candidates: [(track: Int, detection: Int, overlap: CGFloat)] = []
        for (trackIndex, track) in tracks.enumerated() {
            let threshold = track.isCoasting
                ? association.coastingMatchIoUThreshold
                : association.matchIoUThreshold
            for (detectionIndex, det) in detections.enumerated() {
                let overlap = IdentifyBoxGeometry.iou(track.viewRect, det.viewRect)
                if overlap > threshold {
                    candidates.append((trackIndex, detectionIndex, overlap))
                }
            }
        }

        var matches: [Int: Int] = [:]
        var usedDetectionIndices = Set<Int>()
        for candidate in candidates.sorted(by: { $0.overlap > $1.overlap }) {
            guard matches[candidate.track] == nil,
                  !usedDetectionIndices.contains(candidate.detection) else { continue }
            matches[candidate.track] = candidate.detection
            usedDetectionIndices.insert(candidate.detection)
        }
        return matches
    }

    /// Looser-than-IoU sameness test used only to suppress duplicate new tracks against a
    /// coasting track: any overlap, or centers within `coastingCenterDistanceFactor` of the
    /// larger box dimension.
    private func couldBeSameObject(_ a: CGRect, _ b: CGRect) -> Bool {
        if IdentifyBoxGeometry.iou(a, b) > 0 { return true }
        let distance = hypot(a.midX - b.midX, a.midY - b.midY)
        let reference = max(a.width, a.height, b.width, b.height)
        guard reference > 0 else { return false }
        return distance < reference * config.association.coastingCenterDistanceFactor
    }
}

/// Pure rectangle math shared by the tracker.
enum IdentifyBoxGeometry {
    static func iou(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let intersection = a.intersection(b)
        guard !intersection.isNull else { return 0 }
        let interArea = intersection.width * intersection.height
        let unionArea = a.width * a.height + b.width * b.height - interArea
        guard unionArea > 0 else { return 0 }
        return interArea / unionArea
    }

    /// Fraction of `rect`'s area that lies inside `container`.
    static func visibleFraction(of rect: CGRect, in container: CGRect) -> CGFloat {
        let area = rect.width * rect.height
        guard area > 0 else { return 0 }
        let intersection = rect.intersection(container)
        guard !intersection.isNull else { return 0 }
        return (intersection.width * intersection.height) / area
    }
}
