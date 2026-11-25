import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import OSLog
import Vision

/// One camera frame for the Vision tracker, with the mapping between its image and the view.
struct IdentifyVisionFrame {
    let pixelBuffer: CVPixelBuffer
    let orientation: CGImagePropertyOrientation
    let mapping: IdentifyImageViewMapping
}

/// Follows selected Identify tracks between detections. Call everything on the main thread;
/// completions are delivered on the main thread.
protocol IdentifyVisionTracking: AnyObject {
    /// Tracks with a running tracker, as of the last sync or finished tick.
    var activeTrackIDs: Set<UUID> { get }
    /// True while a tracking step is running; new steps are dropped until it finishes.
    var isTickInFlight: Bool { get }
    /// Re-seeds `seeds` (view rects in `frame`) and stops trackers for tracks not in `selected`.
    func sync(selected: Set<UUID>, seeds: [UUID: CGRect], on frame: IdentifyVisionFrame)
    /// Runs every tracker on `frame`; `completion` gets each surviving track's view rect.
    func track(_ frame: IdentifyVisionFrame, completion: @escaping ([UUID: CGRect]) -> Void)
    func reset()
}

/// `VNTrackObjectRequest` per track, all performed in one `VNSequenceRequestHandler` call per
/// step on a background serial queue.
final class IdentifyVisionTracker: IdentifyVisionTracking {
    private struct TickResult {
        var measurements: [UUID: CGRect]
        var activeIDs: Set<UUID>
    }

    // Main-thread state.
    private(set) var activeTrackIDs: Set<UUID> = []
    private(set) var isTickInFlight = false
    private var generation = 0

    // Only touched on `queue`.
    private var handler = VNSequenceRequestHandler()
    private var requests: [UUID: VNTrackObjectRequest] = [:]
    /// Stopped trackers, performed once more with `isLastFrame` so Vision releases them.
    private var retiring: [VNTrackObjectRequest] = []

    private let config: IdentifyTrackingConfig.VisionTracking
    private let queue = DispatchQueue(label: "identify.visionTracker", qos: .userInitiated)

    init(config: IdentifyTrackingConfig.VisionTracking = IdentifyTrackingConfig.standard.visionTracking) {
        self.config = config
    }

    // MARK: - Actions

    func sync(selected: Set<UUID>, seeds: [UUID: CGRect], on frame: IdentifyVisionFrame) {
        let visionSeeds = seeds.compactMapValues { frame.mapping.visionRect(fromViewRect: $0) }
        let plan = IdentifyVisionTrackingRules.plan(selected: selected, seeds: visionSeeds, active: activeTrackIDs)
        activeTrackIDs = activeTrackIDs.subtracting(plan.drops).union(plan.seeds.keys)
        queue.async { [weak self] in
            self?.applySync(selected: selected, seeds: visionSeeds, on: frame)
        }
    }

    func track(_ frame: IdentifyVisionFrame, completion: @escaping ([UUID: CGRect]) -> Void) {
        guard !isTickInFlight else { return }
        isTickInFlight = true
        let generation = self.generation
        queue.async { [weak self] in
            guard let self else { return }
            let result = self.runTick(on: frame)
            DispatchQueue.main.async {
                self.isTickInFlight = false
                guard generation == self.generation else { return }
                self.activeTrackIDs = result.activeIDs
                completion(result.measurements)
            }
        }
    }

    func reset() {
        generation += 1
        activeTrackIDs = []
        queue.async { [weak self] in
            guard let self else { return }
            self.requests = [:]
            self.retiring = []
            // A fresh handler drops Vision's internal tracker state.
            self.handler = VNSequenceRequestHandler()
        }
    }

    // MARK: - Queue work

    private func applySync(selected: Set<UUID>, seeds: [UUID: CGRect], on frame: IdentifyVisionFrame) {
        let plan = IdentifyVisionTrackingRules.plan(selected: selected, seeds: seeds, active: Set(requests.keys))
        plan.drops.union(plan.seeds.keys).forEach(retire)
        for (id, box) in plan.seeds {
            let request = VNTrackObjectRequest(detectedObjectObservation: VNDetectedObjectObservation(boundingBox: box))
            request.trackingLevel = .fast
            requests[id] = request
        }
        // Started on the detection frame itself, so each tracker learns the object where the
        // detector saw it rather than where it has moved to since.
        _ = step(Array(plan.seeds.keys), on: frame)
    }

    private func runTick(on frame: IdentifyVisionFrame) -> TickResult {
        let boxes = step(Array(requests.keys), on: frame)
        return TickResult(measurements: boxes.mapValues { frame.mapping.viewRect(fromVisionRect: $0) },
                          activeIDs: Set(requests.keys))
    }

    /// Performs the trackers for `ids` (plus retiring ones) in one call and returns each surviving
    /// tracker's box in Vision space. Trackers that fail or lose confidence are retired.
    private func step(_ ids: [UUID], on frame: IdentifyVisionFrame) -> [UUID: CGRect] {
        let running = ids.compactMap { id in requests[id].map { (id: id, request: $0) } }
        let all = running.map(\.request) + retiring
        retiring = []
        guard !all.isEmpty else { return [:] }
        do {
            try handler.perform(all, on: frame.pixelBuffer, orientation: frame.orientation)
        } catch {
            IdentifyPipelineDebug.log.error("Vision tracking failed: \(error.localizedDescription, privacy: .public)")
            running.forEach { retire($0.id) }
            return [:]
        }

        var boxes: [UUID: CGRect] = [:]
        for (id, request) in running {
            guard let observation = request.results?.first as? VNDetectedObjectObservation,
                  IdentifyVisionTrackingRules.shouldKeep(confidence: observation.confidence,
                                                         visionRect: observation.boundingBox,
                                                         config: config) else {
                retire(id)
                continue
            }
            request.inputObservation = observation
            boxes[id] = observation.boundingBox
        }
        return boxes
    }

    private func retire(_ id: UUID) {
        guard let request = requests.removeValue(forKey: id) else { return }
        request.isLastFrame = true
        retiring.append(request)
    }
}
