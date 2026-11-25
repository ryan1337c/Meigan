import CoreGraphics
import Foundation
import Testing
@testable import Meigan

struct IdentifyVisionTrackingTests {
    private let box = CGRect(x: 400, y: 400, width: 100, height: 200)
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 1000)
    /// Portrait phone: a 1920×1440 camera image shown aspect-fill in a 390×844 viewport.
    private let mapping = IdentifyImageViewMapping(
        orientedImageSize: CGSize(width: 1440, height: 1920), viewport: CGSize(width: 390, height: 844)
    )!

    private func isClose(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = 1e-6) -> Bool {
        abs(a.minX - b.minX) < tolerance && abs(a.minY - b.minY) < tolerance
            && abs(a.width - b.width) < tolerance && abs(a.height - b.height) < tolerance
    }

    private func detection(_ rect: CGRect) -> IdentifyDetection {
        IdentifyDetection(id: UUID(), label: "bottle", confidence: 0.7, viewRect: rect,
                          centralityNormalized: 1, proximityNormalized: 1, score: 1)
    }

    private func candidate(score: CGFloat = 0.6, speed: CGFloat = 0, side: CGFloat = 100) -> IdentifyVisionCandidate {
        let rect = CGRect(x: 100, y: 100, width: side, height: side)
        return IdentifyVisionCandidate(id: UUID(), viewRect: rect, speed: speed, score: score, detectedRect: rect)
    }

    /// A tracker holding one confirmed, stationary track at `box`.
    private func confirmedTracker() throws -> (IdentifyTracker, UUID) {
        let tracker = IdentifyTracker()
        _ = tracker.update(with: [detection(box)], frameTimestamp: 0, displayTimestamp: 0, visibleRect: screen)
        let shown = tracker.update(with: [detection(box)], frameTimestamp: 0.1, displayTimestamp: 0.1,
                                   visibleRect: screen)
        return (tracker, try #require(shown.first?.id))
    }

    // MARK: - Coordinates

    @Test func imageCenterMapsToViewCenter() {
        let center = mapping.viewRect(fromNormalized: CGRect(x: 0.45, y: 0.45, width: 0.1, height: 0.1))
        #expect(abs(center.midX - 195) < 1e-6)
        #expect(abs(center.midY - 422) < 1e-6)
    }

    @Test func viewToNormalizedRoundTrips() {
        let rect = CGRect(x: 40, y: 300, width: 120, height: 80)
        #expect(isClose(mapping.viewRect(fromNormalized: mapping.normalizedRect(fromViewRect: rect)), rect))
    }

    @Test func visionRectUsesBottomLeftOrigin() throws {
        let topLeft = CGRect(x: 0.2, y: 0.1, width: 0.3, height: 0.4)
        let view = mapping.viewRect(fromNormalized: topLeft)
        let vision = try #require(mapping.visionRect(fromViewRect: view))
        #expect(isClose(vision, CGRect(x: 0.2, y: 0.5, width: 0.3, height: 0.4)))
        #expect(isClose(mapping.viewRect(fromVisionRect: vision), view))
    }

    @Test func visionRectClipsToImageAndRejectsBoxesOutsideIt() throws {
        // The image overflows the viewport by ~121 pt per side, so view x = -200 is off-image.
        let partly = try #require(mapping.visionRect(fromViewRect: CGRect(x: -200, y: 300, width: 200, height: 100)))
        #expect(abs(partly.minX) < 1e-9)
        #expect(mapping.visionRect(fromViewRect: CGRect(x: -400, y: 300, width: 100, height: 100)) == nil)
    }

    // MARK: - Selection

    @Test func selectionKeepsOnlyTopN() {
        var config = IdentifyTrackingConfig.VisionTracking()
        config.maxTrackedBoxes = 2
        let low = candidate(score: 0.2), mid = candidate(score: 0.5), high = candidate(score: 0.9)
        let picked = IdentifyVisionTrackSelection.select([low, high, mid], active: [],
                                                         referenceArea: 1_000_000, config: config)
        #expect(picked.map(\.id) == [high.id, mid.id])
    }

    @Test func selectionPrefersMovingBoxes() {
        var config = IdentifyTrackingConfig.VisionTracking()
        config.maxTrackedBoxes = 1
        let still = candidate(), moving = candidate(speed: 300)
        let picked = IdentifyVisionTrackSelection.select([still, moving], active: [],
                                                         referenceArea: 1_000_000, config: config)
        #expect(picked.map(\.id) == [moving.id])
    }

    @Test func selectionPrefersLargerBoxes() {
        var config = IdentifyTrackingConfig.VisionTracking()
        config.maxTrackedBoxes = 1
        let small = candidate(side: 50), large = candidate(side: 600)
        let picked = IdentifyVisionTrackSelection.select([small, large], active: [],
                                                         referenceArea: 1_000_000, config: config)
        #expect(picked.map(\.id) == [large.id])
    }

    @Test func selectionKeepsAlreadyTrackedBoxOnTie() {
        var config = IdentifyTrackingConfig.VisionTracking()
        config.maxTrackedBoxes = 1
        let a = candidate(), b = candidate()
        for incumbent in [a, b] {
            let picked = IdentifyVisionTrackSelection.select([a, b], active: [incumbent.id],
                                                             referenceArea: 1_000_000, config: config)
            #expect(picked.map(\.id) == [incumbent.id])
        }
    }

    @Test func selectionIsEmptyWhenNoBoxesAllowed() {
        var config = IdentifyTrackingConfig.VisionTracking()
        config.maxTrackedBoxes = 0
        #expect(IdentifyVisionTrackSelection.select([candidate()], active: [], referenceArea: 1,
                                                    config: config).isEmpty)
    }

    // MARK: - Re-seed and drop rules

    @Test func planReseedsSelectedDetectionsAndStopsUnselected() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let seed = CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2)
        let plan = IdentifyVisionTrackingRules.plan(selected: [a, b], seeds: [a: seed, c: seed], active: [b, d])
        #expect(plan.seeds == [a: seed])   // c isn't selected
        #expect(plan.drops == [d])         // b was missed by the detector but stays tracked
    }

    @Test func lowConfidenceObservationIsDropped() {
        let config = IdentifyTrackingConfig.VisionTracking()
        let rect = CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)
        #expect(IdentifyVisionTrackingRules.shouldKeep(confidence: 0.8, visionRect: rect, config: config))
        #expect(!IdentifyVisionTrackingRules.shouldKeep(confidence: 0.2, visionRect: rect, config: config))
    }

    @Test func observationLeavingImageIsDropped() {
        let config = IdentifyTrackingConfig.VisionTracking()
        let mostlyOut = CGRect(x: 0.9, y: 0.4, width: 0.3, height: 0.2)
        #expect(!IdentifyVisionTrackingRules.shouldKeep(confidence: 0.9, visionRect: mostlyOut, config: config))
    }

    // MARK: - Tracker integration

    @Test func visionMeasurementMovesTrackedBox() throws {
        let (tracker, id) = try confirmedTracker()
        _ = tracker.applyVisionMeasurements([id: box.offsetBy(dx: 20, dy: 0)],
                                            frameTimestamp: 0.133, displayTimestamp: 0.133)
        let shown = try #require(tracker.predictedDetections(at: 1).first)
        #expect(shown.viewRect.midX > box.midX + 5)
    }

    @Test func visionMeasurementForUnknownTrackIsIgnored() throws {
        let (tracker, _) = try confirmedTracker()
        _ = tracker.applyVisionMeasurements([UUID(): box.offsetBy(dx: 50, dy: 0)],
                                            frameTimestamp: 0.133, displayTimestamp: 0.133)
        let shown = try #require(tracker.predictedDetections(at: 1).first)
        #expect(abs(shown.viewRect.midX - box.midX) < 1)
    }

    @Test func detectionDoesNotMoveVisionTrackedBox() throws {
        let (followed, id) = try confirmedTracker()
        _ = followed.update(with: [detection(box.offsetBy(dx: 20, dy: 0))], frameTimestamp: 0.2,
                            displayTimestamp: 0.2, visibleRect: screen, visionTrackedIDs: [id])
        let held = try #require(followed.predictedDetections(at: 1).first)
        #expect(held.id == id)
        #expect(abs(held.viewRect.midX - box.midX) < 1)

        let (plain, _) = try confirmedTracker()
        _ = plain.update(with: [detection(box.offsetBy(dx: 20, dy: 0))], frameTimestamp: 0.2,
                         displayTimestamp: 0.2, visibleRect: screen)
        let moved = try #require(plain.predictedDetections(at: 1).first)
        #expect(moved.viewRect.midX > box.midX + 5)
    }

    @Test func candidatesReportDetectorBoxOnlyWhenSeen() throws {
        let (tracker, id) = try confirmedTracker()
        let seen = tracker.visionCandidates(speedSampleInterval: 0.1)
        #expect(seen.map(\.id) == [id])
        #expect(seen.first?.detectedRect == box)

        _ = tracker.update(with: [], frameTimestamp: 0.2, displayTimestamp: 0.2, visibleRect: screen)
        #expect(tracker.visionCandidates(speedSampleInterval: 0.1).first?.detectedRect == nil)
    }
}
