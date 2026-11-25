import Foundation
import RealityKit
import ARKit
import simd
import UIKit
import ImageIO
import OSLog

final class IdentifyMeasurementMode: MeasurementModeBehavior {
    weak var host: ARSceneView.Coordinator?

    private let detector = IdentifyDetector()
    private var lastRunTime: TimeInterval = 0
    /// ~15 Hz. Profiled on iPad Air 5: ~4.5 ms Neural Engine + ~5 ms CPU per inference; the
    /// detector drops frames while busy, so slower devices fall back to a lower rate on their own.
    private let minInterval: TimeInterval = 1.0 / 15
    private var pipelineDebugFrameID = 0

    private let tracker = IdentifyTracker()
    private let visionConfig = IdentifyTrackingConfig.standard.visionTracking
    /// Follows the top few tracks between detections; nil when disabled in the config.
    private let visionTracker: (any IdentifyVisionTracking)? =
        IdentifyTrackingConfig.standard.visionTracking.isEnabled ? IdentifyVisionTracker() : nil
    private var lastVisionTickTime: TimeInterval = 0
    /// Whether the last published list was non-empty; if the overlay is then cleared externally
    /// (e.g. Clear button), tracks are reset. Tentative tracks alone never count as published.
    private var hasPublishedDetections = false
    /// Extra inset (points) added to the system safe-area insets when defining the drawable
    /// region (status bar / notch / home-indicator chrome).
    private let safeZoneExtraInset: CGFloat = 0
    private var detectionGeneration = 0

    /// Candidates fed to the tracker per frame; larger than the display limit so lower-ranked
    /// objects can still sustain their tracks.
    private let maxTrackedDetections = 15
    private let maxDisplayedDetections = 10
    /// Per-frame box updates smaller than this (points) aren't published.
    private static let minPublishMovement: CGFloat = 0.5
    /// Depth assumed for a box's world anchor when the raycast finds no surface (metres).
    private static let fallbackAnchorDistance: Float = 1

    init(host: ARSceneView.Coordinator) {
        self.host = host
        detector.prepare()
    }

    func pinCandidates() -> [SIMD3<Float>] { [] }
    func resetAutolockBookkeepingIfNeeded() {}

    func applyLineHoverAndMidDot(hoverPick: (index: Int, screenDist: CGFloat)?,
                                 threshold: CGFloat) -> Int? {
        host?.lineMidHoverDotEntity?.isEnabled = false
        return nil
    }

    func placeMark(at reticleWorld: SIMD3<Float>) {}   // Identify places nothing

    func updateAfterReticle(reticleWorld: SIMD3<Float>,
                            camWorld: SIMD3<Float>,
                            camUp: SIMD3<Float>) {
        guard let host, let arView = host.arView,
              let frame = arView.session.currentFrame else { return }

        // Reset tracks if detections were published but have since been cleared elsewhere
        if hasPublishedDetections, host.identifyDetections.isEmpty {
            resetTracks()
        }

        let now = CACurrentMediaTime()
        publishPredictedDetections(at: now, camera: Self.cameraSnapshot(of: frame, in: arView), host: host)
        runVisionTick(frame: frame, arView: arView, now: now)
        guard now - lastRunTime >= minInterval else { return }
        lastRunTime = now

        let uiOrientation = Self.interfaceOrientation(in: arView)
        let cgOrientation = Self.cgOrientation(for: uiOrientation)
        let viewport = arView.bounds.size
        // Read on the main/scene-update thread; passed into the background mapping closure.
        let safeAreaInsets = arView.safeAreaInsets
        let pixelBuffer = frame.capturedImage
        // Same clock as CACurrentMediaTime(); lets the tracker project boxes past detection latency.
        let frameTimestamp = frame.timestamp
        pipelineDebugFrameID += 1
        let debugFrameID = pipelineDebugFrameID

        let generation = detectionGeneration
        let camWorldForScoring = camWorld
        let frameCamera = IdentifyCameraSnapshot(
            camera: frame.camera, orientation: uiOrientation, viewportSize: viewport
        )
        // Vision trackers are seeded on the same frame the detector saw.
        let visionFrame = visionTracker == nil ? nil : IdentifyImageViewMapping(
            pixelBuffer: pixelBuffer, orientation: uiOrientation, viewport: viewport
        ).map { IdentifyVisionFrame(pixelBuffer: pixelBuffer, orientation: cgOrientation, mapping: $0) }
        detector.detect(
            pixelBuffer: pixelBuffer,
            orientation: cgOrientation,
            debugFrameID: debugFrameID
        ) { [weak self] raw in
            guard let self, let host = self.host else { return }
            let mapped = self.mapToView(
                raw,
                frame: frame,
                orientation: uiOrientation,
                viewport: viewport,
                safeAreaInsets: safeAreaInsets,
                debugFrameID: debugFrameID
            )
            DispatchQueue.main.async {
                guard generation == self.detectionGeneration else { return }
                guard host.currentMode === self, !host.isCoachingActive else { return }   // still in Identify

                let drawableRect = Self.drawableRect(
                    viewport: viewport,
                    safeAreaInsets: safeAreaInsets,
                    extraInset: self.safeZoneExtraInset
                )

                // Dedupe before scoring so suppressed boxes don't cost a raycast.
                let scored = self.applyScores(
                    to: self.tracker.suppressOverlaps(mapped),
                    drawableRect: drawableRect,
                    camWorld: camWorldForScoring,
                    frameCamera: frameCamera,
                    arView: arView
                )

                let topScored = self.topDetections(scored, limit: self.maxTrackedDetections)

                let displayed = self.topDetections(
                    self.tracker.update(
                        with: topScored,
                        frameTimestamp: frameTimestamp,
                        displayTimestamp: CACurrentMediaTime(),
                        visibleRect: drawableRect,
                        frameCamera: frameCamera,
                        displayCamera: Self.cameraSnapshot(of: arView.session.currentFrame, in: arView),
                        visionTrackedIDs: self.visionTracker?.activeTrackIDs ?? []
                    ),
                    limit: self.maxDisplayedDetections
                )
                host.identifyDetections = displayed
                self.hasPublishedDetections = !displayed.isEmpty
                self.syncVisionTracker(on: visionFrame, visibleRect: drawableRect)
            }
        }
    }

    /// Moves published boxes along their tracked velocity every AR frame, so they glide
    /// between ~10 Hz detections instead of jumping when each one lands.
    private func publishPredictedDetections(
        at now: TimeInterval,
        camera: IdentifyCameraSnapshot?,
        host: ARSceneView.Coordinator
    ) {
        guard hasPublishedDetections, host.currentMode === self, !host.isCoachingActive else { return }
        let predicted = topDetections(
            tracker.predictedDetections(at: now, camera: camera),
            limit: maxDisplayedDetections
        )
        guard !predicted.isEmpty,
              Self.hasVisiblyMoved(predicted, from: host.identifyDetections) else { return }
        host.identifyDetections = predicted
    }

    // MARK: - Vision tracking

    /// Runs one Vision tracking step (at most every `trackingInterval`, never overlapping) and
    /// folds its boxes into the tracker, so followed boxes get fresh measurements between detections.
    private func runVisionTick(frame: ARFrame, arView: ARView, now: TimeInterval) {
        guard let visionTracker, hasPublishedDetections, !visionTracker.isTickInFlight,
              now - lastVisionTickTime >= visionConfig.trackingInterval else { return }
        let orientation = Self.interfaceOrientation(in: arView)
        let viewport = arView.bounds.size
        guard let mapping = IdentifyImageViewMapping(
            pixelBuffer: frame.capturedImage, orientation: orientation, viewport: viewport
        ) else { return }
        lastVisionTickTime = now

        let visionFrame = IdentifyVisionFrame(pixelBuffer: frame.capturedImage,
                                              orientation: Self.cgOrientation(for: orientation),
                                              mapping: mapping)
        let frameCamera = IdentifyCameraSnapshot(camera: frame.camera, orientation: orientation,
                                                 viewportSize: viewport)
        let frameTimestamp = frame.timestamp
        let generation = detectionGeneration
        visionTracker.track(visionFrame) { [weak self] measurements in
            guard let self, !measurements.isEmpty, generation == self.detectionGeneration,
                  let host = self.host, let arView = host.arView,
                  host.currentMode === self, !host.isCoachingActive else { return }
            let updated = self.tracker.applyVisionMeasurements(
                measurements,
                frameTimestamp: frameTimestamp,
                displayTimestamp: CACurrentMediaTime(),
                frameCamera: frameCamera,
                displayCamera: Self.cameraSnapshot(of: arView.session.currentFrame, in: arView)
            )
            let displayed = self.topDetections(updated, limit: self.maxDisplayedDetections)
            if !displayed.isEmpty { host.identifyDetections = displayed }
        }
    }

    /// After a detection frame: picks which tracks Vision follows and re-seeds the ones the
    /// detector just saw.
    private func syncVisionTracker(on frame: IdentifyVisionFrame?, visibleRect: CGRect) {
        guard let visionTracker, let frame else { return }
        let selected = IdentifyVisionTrackSelection.select(
            tracker.visionCandidates(speedSampleInterval: visionConfig.speedSampleInterval),
            active: visionTracker.activeTrackIDs,
            referenceArea: visibleRect.width * visibleRect.height,
            config: visionConfig
        )
        // A still object keeps its filtered size; only the center comes from the detector, so
        // each re-seed doesn't make the box breathe.
        let steadiness = IdentifySizeSteadiness(config: IdentifyTrackingConfig.standard.sizeSteadiness)
        var seeds: [UUID: CGRect] = [:]
        for candidate in selected {
            seeds[candidate.id] = candidate.detectedRect.map {
                steadiness.seedRect(detected: $0, filtered: candidate.viewRect, centerSpeed: candidate.speed)
            }
        }
        visionTracker.sync(selected: Set(selected.map(\.id)), seeds: seeds, on: frame)
    }

    private static func cameraSnapshot(of frame: ARFrame?, in arView: ARView) -> IdentifyCameraSnapshot? {
        guard let frame else { return nil }
        return IdentifyCameraSnapshot(
            camera: frame.camera,
            orientation: interfaceOrientation(in: arView),
            viewportSize: arView.bounds.size
        )
    }

    /// Skips SwiftUI updates when nothing moved more than `minPublishMovement`.
    private static func hasVisiblyMoved(_ new: [IdentifyDetection], from old: [IdentifyDetection]) -> Bool {
        guard new.count == old.count else { return true }
        return zip(new, old).contains { a, b in
            a.id != b.id || a.label != b.label || a.confidence != b.confidence || a.opacity != b.opacity
                || abs(a.viewRect.minX - b.viewRect.minX) > minPublishMovement
                || abs(a.viewRect.minY - b.viewRect.minY) > minPublishMovement
                || abs(a.viewRect.width - b.viewRect.width) > minPublishMovement
                || abs(a.viewRect.height - b.viewRect.height) > minPublishMovement
        }
    }

    // Drawable region = viewport minus the system safe-area insets (status bar / notch /
    // home indicator chrome), shrunk further by `safeZoneExtraInset`. The portion of a box
    // inside this region is what's actually visible to the user.
    private static func drawableRect(
        viewport: CGSize,
        safeAreaInsets: UIEdgeInsets,
        extraInset: CGFloat
    ) -> CGRect {
        CGRect(
            x: safeAreaInsets.left,
            y: safeAreaInsets.top,
            width: viewport.width - safeAreaInsets.left - safeAreaInsets.right,
            height: viewport.height - safeAreaInsets.top - safeAreaInsets.bottom
        ).insetBy(dx: extraInset, dy: extraInset)
    }

    // Distance from camera to the nearest visible surface under `screenPoint`, in meters.
    // Reuses the reticle's nearest-surface raycast (LiDAR mesh + existing plane + estimated
    // plane, closest hit wins) so a box on a table doesn't raycast through to the floor.
    private func raycastDistance(
        from screenPoint: CGPoint,
        camWorld: SIMD3<Float>,
        arView: ARView
    ) -> Float? {
        guard let hit = host?.raycastReticle(from: screenPoint, cameraPosition: camWorld, in: arView)
        else { return nil }
        return simd_distance(hit.position, camWorld)
    }

    private func applyScores(
        to detections: [IdentifyDetection],
        drawableRect: CGRect,
        camWorld: SIMD3<Float>,
        frameCamera: IdentifyCameraSnapshot,
        arView: ARView
    ) -> [IdentifyDetection] {
        detections.map { det in
            let center = CGPoint(x: det.viewRect.midX, y: det.viewRect.midY)
            let centrality = IdentifyScoring.centrality(viewRect: det.viewRect, drawableRect: drawableRect)
            let meters = raycastDistance(from: center, camWorld: camWorld, arView: arView)
            let proximity = meters.map { IdentifyScoring.proximity(distanceMeters: $0) } ?? 0
            // Without a surface hit, a 1 m guess still tracks camera rotation exactly; only
            // sideways camera translation is off, and the next detection corrects it.
            let anchor = frameCamera.worldPoint(at: center, distance: meters ?? Self.fallbackAnchorDistance)
            let score = IdentifyScoring.score(
                confidence: det.confidence,
                centrality: centrality,
                proximity: proximity
            )
            return IdentifyDetection(
                id: det.id,
                label: det.label,
                confidence: det.confidence,
                viewRect: det.viewRect,
                centralityNormalized: centrality,
                proximityNormalized: proximity,
                score: score,
                anchorWorld: anchor
            )
        }
    }

    private func topDetections(_ detections: [IdentifyDetection], limit: Int) -> [IdentifyDetection] {
        return detections
            .sorted {
                if $0.score != $1.score { return $0.score > $1.score }
                if $0.confidence != $1.confidence { return $0.confidence > $1.confidence }
                return $0.id.uuidString < $1.id.uuidString // stable tie breaking
            }
            .prefix(limit)
            .map { $0 }
    }

    func resetTracks() {
        tracker.reset()
        visionTracker?.reset()
        hasPublishedDetections = false
        detectionGeneration += 1
    }

    // MARK: - Mapping

    /// `boxNormalized` is already in upright (oriented) image space, which shares the
    /// viewport's orientation, so there is no rotation to apply — only the aspect-fill
    /// scale + crop that `ARView` uses to render the camera feed. Applying
    /// `displayTransform` here re-rotated the box and swapped its width/height; mapping
    /// directly in oriented space preserves the detection's aspect ratio.
    private func mapToView(
        _ raw: [RawDetection],
        frame: ARFrame,
        orientation: UIInterfaceOrientation,
        viewport: CGSize,
        safeAreaInsets: UIEdgeInsets,
        debugFrameID: Int
    ) -> [IdentifyDetection] {
        guard viewport.width > 0, viewport.height > 0 else { return [] }

        // ARView renders the camera aspect-fill; the mapping applies that scale and crop.
        guard let mapping = IdentifyImageViewMapping(
            pixelBuffer: frame.capturedImage, orientation: orientation, viewport: viewport
        ) else { return [] }

        // Drawable region = viewport minus the system safe-area insets (status bar / notch /
        // home indicator chrome), shrunk further by `safeZoneExtraInset`. The portion of a box
        // inside this region is what's actually visible to the user.
        let drawableRect = Self.drawableRect(
            viewport: viewport,
            safeAreaInsets: safeAreaInsets,
            extraInset: safeZoneExtraInset
        )

        let debugIndex = raw.indices.max(by: { raw[$0].confidence < raw[$1].confidence })
        return raw.enumerated().compactMap { idx, d -> IdentifyDetection? in
            let viewRect = mapping.viewRect(fromNormalized: d.boxNormalized)

            // Drop any box that isn't entirely inside the drawable region: a partly off-screen or
            // chrome-covered box means the object isn't fully in view.
            guard !viewRect.isEmpty, drawableRect.contains(viewRect) else { return nil }

            #if DEBUG
            if idx == debugIndex {
                IdentifyPipelineDebug.log.notice(
                    """
                    frame=\(debugFrameID, privacy: .public) \(d.label, privacy: .public) conf=\(d.confidence, privacy: .public)
                    3 viewRect: x=\(viewRect.minX, privacy: .public) y=\(viewRect.minY, privacy: .public) w=\(viewRect.width, privacy: .public) h=\(viewRect.height, privacy: .public) viewport=\(viewport.width, privacy: .public)x\(viewport.height, privacy: .public)
                    """
                )
            }
            #endif

            return IdentifyDetection(id: UUID(), label: d.label,
                                     confidence: d.confidence, viewRect: viewRect,
                                     centralityNormalized: 0, proximityNormalized: 0, score: 0)
        }
    }

    private static func interfaceOrientation(in arView: ARView) -> UIInterfaceOrientation {
        arView.window?.windowScene?.interfaceOrientation
            ?? UIApplication.shared.connectedScenes
                .compactMap { ($0 as? UIWindowScene)?.interfaceOrientation }.first
            ?? .portrait
    }

    private static func cgOrientation(for ui: UIInterfaceOrientation) -> CGImagePropertyOrientation {
        // ARFrame.capturedImage is sensor-native (landscape-right). Map per UI orientation.
        switch ui {
        case .portrait:           return .right
        case .portraitUpsideDown: return .left
        case .landscapeLeft:      return .down
        case .landscapeRight:     return .up
        default:                  return .right
        }
    }
}
