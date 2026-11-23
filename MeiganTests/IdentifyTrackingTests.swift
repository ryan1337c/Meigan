import CoreGraphics
import Foundation
import Testing
import simd
@testable import Meigan

struct IdentifyTrackingTests {
    private let box = CGRect(x: 400, y: 400, width: 100, height: 200)
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 1000)
    private let frameInterval: TimeInterval = 0.1

    private func detection(_ rect: CGRect, confidence: Float = 0.7, label: String = "bottle") -> IdentifyDetection {
        IdentifyDetection(id: UUID(), label: label, confidence: confidence, viewRect: rect,
                          centralityNormalized: 1, proximityNormalized: 1, score: 1)
    }

    // MARK: - Box filter

    @Test func kalmanSmoothsStationaryJitter() {
        var filter = IdentifyKalmanBoxFilter(rect: box)
        var worstError: CGFloat = 0
        for frame in 0..<30 {
            let offset: CGFloat = frame.isMultiple(of: 2) ? -3 : 3
            filter.predict(dt: frameInterval)
            filter.correct(with: box.offsetBy(dx: offset, dy: offset))
            if frame >= 20 { worstError = max(worstError, abs(filter.rect.midX - box.midX)) }
        }
        #expect(worstError < 2, "Filtered jitter should be smaller than the raw ±3 pt jitter")
    }

    @Test func kalmanPredictsConstantMotion() {
        var filter = IdentifyKalmanBoxFilter(rect: box)
        var measured = box
        for _ in 0..<20 {
            measured = measured.offsetBy(dx: 20, dy: 0)
            filter.predict(dt: frameInterval)
            filter.correct(with: measured)
        }
        let expectedNextX = measured.midX + 20
        #expect(abs(filter.projected(by: frameInterval).midX - expectedNextX) < 5)
        filter.predict(dt: frameInterval)
        #expect(abs(filter.rect.midX - expectedNextX) < 5)
    }

    @Test func dampingSlowsCoastingBox() {
        var filter = IdentifyKalmanBoxFilter(rect: box)
        var measured = box
        for _ in 0..<20 {
            measured = measured.offsetBy(dx: 20, dy: 0)
            filter.predict(dt: frameInterval)
            filter.correct(with: measured)
        }
        let undamped = filter.projected(by: frameInterval).midX - filter.rect.midX
        filter.dampVelocity(by: 0.5)
        let damped = filter.projected(by: frameInterval).midX - filter.rect.midX
        #expect(abs(damped - undamped * 0.5) < 0.5)
    }

    // MARK: - Presence

    @Test func presenceDropsAfterAboutSixMisses() {
        var presence = IdentifyTrackPresence(confidence: 0.67)
        var misses = 0
        var lastOpacity = presence.opacity
        while presence.isAlive && misses < 20 {
            presence.registerMiss()
            misses += 1
            #expect(presence.opacity <= lastOpacity)
            lastOpacity = presence.opacity
        }
        #expect(misses == 6)
    }

    @Test func presenceKeepsDisplayConfidenceWhileMissing() {
        var presence = IdentifyTrackPresence(confidence: 0.8)
        presence.registerMiss()
        presence.registerMiss()
        #expect(presence.displayConfidence == 0.8)
    }

    @Test func presenceSmoothsConfidenceOnlyForShownLabel() {
        var presence = IdentifyTrackPresence(confidence: 0.8)
        presence.registerHit(confidence: 0.4, labelConfidence: nil)
        #expect(presence.displayConfidence == 0.8)
        presence.registerHit(confidence: 0.4, labelConfidence: 0.4)
        #expect(presence.displayConfidence < 0.8 && presence.displayConfidence > 0.4)
    }

    // MARK: - Tracker

    private func run(_ tracker: IdentifyTracker, _ detections: [IdentifyDetection],
                     at time: TimeInterval, visible: CGRect? = nil) -> [IdentifyDetection] {
        tracker.update(with: detections, frameTimestamp: time, displayTimestamp: time,
                       visibleRect: visible ?? screen)
    }

    @Test func trackerCoastsPastOldThreeFrameLimitAndFades() {
        let tracker = IdentifyTracker()
        var time: TimeInterval = 0
        _ = run(tracker, [detection(box)], at: time)
        time += frameInterval
        let shown = run(tracker, [detection(box)], at: time)
        #expect(shown.count == 1)
        #expect(shown.first?.opacity == 1)

        var output: [IdentifyDetection] = []
        for _ in 0..<4 {
            time += frameInterval
            output = run(tracker, [], at: time)
        }
        #expect(output.count == 1)
        #expect(output.first?.id == shown.first?.id)
        #expect((output.first?.opacity ?? 1) < 1)
    }

    @Test func trackerDropsTrackOnceExistenceDecays() {
        let tracker = IdentifyTracker()
        var time: TimeInterval = 0
        _ = run(tracker, [detection(box)], at: time)
        time += frameInterval
        _ = run(tracker, [detection(box)], at: time)
        var output: [IdentifyDetection] = []
        for _ in 0..<6 {
            time += frameInterval
            output = run(tracker, [], at: time)
        }
        #expect(output.isEmpty)
    }

    @Test func trackerReacquiresCoastingTrackWithSameID() {
        let tracker = IdentifyTracker()
        var time: TimeInterval = 0
        _ = run(tracker, [detection(box)], at: time)
        time += frameInterval
        let shown = run(tracker, [detection(box)], at: time)
        time += frameInterval
        _ = run(tracker, [], at: time)
        time += frameInterval
        let reacquired = run(tracker, [detection(box.offsetBy(dx: 5, dy: 0))], at: time)
        #expect(reacquired.count == 1)
        #expect(reacquired.first?.id == shown.first?.id)
        #expect(reacquired.first?.opacity == 1)
    }

    @Test func trackerDropsCoastingTrackThatLeavesView() {
        let tracker = IdentifyTracker()
        var time: TimeInterval = 0
        _ = run(tracker, [detection(box)], at: time)
        time += frameInterval
        _ = run(tracker, [detection(box)], at: time)
        time += frameInterval
        let offscreen = CGRect(x: 0, y: 0, width: 300, height: 300)
        #expect(run(tracker, [], at: time, visible: offscreen).isEmpty)
    }

    @Test func predictedDetectionsGlideBetweenInferenceFrames() {
        let tracker = IdentifyTracker()
        var time: TimeInterval = 0
        var measured = box
        var shown: [IdentifyDetection] = []
        for _ in 0..<10 {
            measured = measured.offsetBy(dx: 20, dy: 0)
            shown = run(tracker, [detection(measured)], at: time)
            time += frameInterval
        }
        let lastFrame = time - frameInterval
        let early = tracker.predictedDetections(at: lastFrame + 0.03)
        let later = tracker.predictedDetections(at: lastFrame + 0.06)
        #expect(early.first?.id == shown.first?.id)
        let earlyX = early.first?.viewRect.midX ?? 0
        let laterX = later.first?.viewRect.midX ?? 0
        #expect(laterX > earlyX, "Boxes should keep moving between detections")
    }

    // MARK: - Maneuvers and camera motion

    @Test func kalmanStopsQuicklyAfterFastMotion() {
        var filter = IdentifyKalmanBoxFilter(rect: box)
        var measured = box
        for _ in 0..<10 {
            measured = measured.offsetBy(dx: 50, dy: 0)
            filter.predict(dt: frameInterval)
            filter.correct(with: measured)
        }
        for _ in 0..<2 {
            filter.predict(dt: frameInterval)
            filter.correct(with: measured)
        }
        #expect(abs(filter.rect.midX - measured.midX) < 5, "Box should not sail past a sudden stop")
    }

    @Test func latencyLeadDoesNotOvershootSuddenStop() {
        var filter = IdentifyKalmanBoxFilter(rect: box)
        var measured = box
        for _ in 0..<10 {
            measured = measured.offsetBy(dx: 25, dy: 0)
            filter.predict(dt: frameInterval)
            filter.correct(with: measured)
        }
        for _ in 0..<2 {
            filter.predict(dt: frameInterval)
            filter.correct(with: measured)
        }
        let shown = filter.projected(by: 0.15)
        #expect(abs(shown.midX - measured.midX) < 3, "Lead should not push a stopped box past the object")
    }

    @Test func correctionJumpsAreEasedNotSnapped() {
        let tracker = IdentifyTracker()
        var time: TimeInterval = 0
        for _ in 0..<3 {
            _ = run(tracker, [detection(box)], at: time)
            time += frameInterval
        }
        let jumped = box.offsetBy(dx: 30, dy: 0)
        let atJump = run(tracker, [detection(jumped)], at: time)
        let midway = tracker.predictedDetections(at: time + 0.04)
        let settled = tracker.predictedDetections(at: time + 0.1)

        let startX = atJump.first?.viewRect.midX ?? 0
        let midX = midway.first?.viewRect.midX ?? 0
        let endX = settled.first?.viewRect.midX ?? 0
        #expect(abs(startX - box.midX) < 3, "The box should start from where it was shown")
        #expect(midX > startX + 5 && midX < endX - 5, "The box should be partway there")
        #expect(abs(endX - jumped.midX) < 3, "The box should settle on the new detection")
    }

    /// Projects world x/y straight to view points, shifted as if the camera panned by `pan`.
    private struct PanningCamera: IdentifyViewProjecting {
        var pan: CGFloat
        func project(_ worldPoint: SIMD3<Float>) -> CGPoint? {
            CGPoint(x: CGFloat(worldPoint.x) + pan, y: CGFloat(worldPoint.y))
        }
    }

    private func anchored(_ rect: CGRect, pan: CGFloat) -> IdentifyDetection {
        var det = detection(rect)
        det.anchorWorld = SIMD3<Float>(Float(rect.midX - pan), Float(rect.midY), 0)
        return det
    }

    @Test func boxesFollowCameraBeforeNextDetection() {
        let tracker = IdentifyTracker()
        let still = PanningCamera(pan: 0)
        _ = tracker.update(with: [anchored(box, pan: 0)], frameTimestamp: 0, displayTimestamp: 0,
                           visibleRect: screen, frameCamera: still, displayCamera: still)
        _ = tracker.update(with: [anchored(box, pan: 0)], frameTimestamp: 0.1, displayTimestamp: 0.1,
                           visibleRect: screen, frameCamera: still, displayCamera: still)

        let panned = tracker.predictedDetections(at: 0.1, camera: PanningCamera(pan: 60))
        #expect(abs((panned.first?.viewRect.midX ?? 0) - (box.midX + 60)) < 0.5)
    }

    @Test func cameraPanIsNotMistakenForObjectVelocity() {
        let tracker = IdentifyTracker()
        var time: TimeInterval = 0
        var pan: CGFloat = 0
        for _ in 0..<10 {
            let camera = PanningCamera(pan: pan)
            let seen = box.offsetBy(dx: pan, dy: 0)
            _ = tracker.update(with: [anchored(seen, pan: pan)], frameTimestamp: time,
                               displayTimestamp: time, visibleRect: screen,
                               frameCamera: camera, displayCamera: camera)
            time += frameInterval
            pan += 30
        }
        // Camera holds still: the box should stay put instead of drifting on with the pan.
        let lastCamera = PanningCamera(pan: pan - 30)
        let now = tracker.predictedDetections(at: time - frameInterval, camera: lastCamera)
        let later = tracker.predictedDetections(at: time + 0.1, camera: lastCamera)
        let drift = abs((later.first?.viewRect.midX ?? 0) - (now.first?.viewRect.midX ?? 0))
        #expect(drift < 2)
    }
}
