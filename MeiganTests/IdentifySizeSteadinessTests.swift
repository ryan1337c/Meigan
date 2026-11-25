import CoreGraphics
import Foundation
import Testing
@testable import Meigan

struct IdentifySizeSteadinessTests {
    private let box = CGRect(x: 400, y: 400, width: 100, height: 200)
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 1000)
    /// YOLO rate.
    private let dt: TimeInterval = 1.0 / 15

    private func detection(_ rect: CGRect) -> IdentifyDetection {
        IdentifyDetection(id: UUID(), label: "bottle", confidence: 0.7, viewRect: rect,
                          centralityNormalized: 1, proximityNormalized: 1, score: 1)
    }

    /// `box` with its size scaled about its center and its center nudged.
    private func resized(_ scaleW: CGFloat, _ scaleH: CGFloat, dx: CGFloat = 0) -> CGRect {
        let w = box.width * scaleW, h = box.height * scaleH
        return CGRect(x: box.midX + dx - w / 2, y: box.midY - h / 2, width: w, height: h)
    }

    // MARK: - Filter and tracker

    @Test func stationaryJitterKeepsDisplayedSizeSteady() throws {
        let tracker = IdentifyTracker()
        let jitter: [(CGFloat, CGFloat)] = [(1.03, 0.97), (0.97, 1.02), (1.02, 1.03), (0.98, 0.98), (1.035, 1.01)]
        var worst: CGFloat = 0
        for frame in 0..<45 {
            let (sw, sh) = frame == 0 ? (1, 1) : jitter[frame % jitter.count]
            let measured = resized(sw, sh, dx: frame.isMultiple(of: 2) ? 0.5 : -0.5)
            let time = Double(frame) * dt
            let shown = tracker.update(with: [detection(measured)], frameTimestamp: time,
                                       displayTimestamp: time, visibleRect: screen)
            if frame >= 2, let rect = shown.first?.viewRect {
                worst = max(worst, abs(rect.width - box.width), abs(rect.height - box.height))
            }
        }
        #expect(worst < 1, "Displayed size moved \(worst) pt for a still object")
    }

    @Test func genuineSizeGrowthIsFollowed() {
        var filter = IdentifyKalmanBoxFilter(rect: box)
        for _ in 0..<15 {
            filter.predict(dt: dt)
            filter.correct(with: box)
        }
        for _ in 0..<15 {
            filter.predict(dt: dt)
            filter.correct(with: resized(1.2, 1.2))
        }
        #expect(abs(filter.rect.width - 120) < 2)
        #expect(abs(filter.rect.height - 240) < 4)
    }

    @Test func movingObjectSizeIsNotHeld() {
        var filter = IdentifyKalmanBoxFilter(rect: box)
        var measured = box
        for _ in 0..<30 {   // 300 pt/s
            measured = measured.offsetBy(dx: 20, dy: 0)
            filter.predict(dt: dt)
            filter.correct(with: measured)
        }
        for _ in 0..<30 {
            measured = measured.offsetBy(dx: 20, dy: 0)
            let grown = CGRect(x: measured.midX - 51.5, y: measured.midY - 103,
                               width: 103, height: 206)
            filter.predict(dt: dt)
            filter.correct(with: grown)
        }
        #expect(filter.rect.width > 102, "A 3% size change of a moving object should be followed")
        #expect(abs(filter.rect.midX - measured.midX) < 5, "Position should still follow the motion")
    }

    @Test func disabledSteadinessLetsSmallSizeChangesThrough() {
        var config = IdentifyTrackingConfig.SizeSteadiness()
        config.isEnabled = false
        var filter = IdentifyKalmanBoxFilter(rect: box, steadiness: config)
        for _ in 0..<30 {
            filter.predict(dt: dt)
            filter.correct(with: resized(1.03, 1.03))
        }
        #expect(filter.rect.width > 102)
    }

    @Test func sizeDoesNotDriftWithoutMeasurements() {
        var filter = IdentifyKalmanBoxFilter(rect: box)
        for _ in 0..<10 {
            filter.predict(dt: dt)
            filter.correct(with: resized(1.2, 1.2))
        }
        let before = filter.rect.width
        for _ in 0..<15 { filter.predict(dt: dt) }
        #expect(abs(filter.rect.width - before) < 2)
    }

    // MARK: - Deadband and re-seeding

    @Test func deadbandOnlyAppliesToStillObjectsAndSmallChanges() {
        let steadiness = IdentifySizeSteadiness()
        let current = CGSize(width: 100, height: 200)
        #expect(steadiness.isJitter(current: current, measured: CGSize(width: 103, height: 194), centerSpeed: 5))
        #expect(!steadiness.isJitter(current: current, measured: CGSize(width: 106, height: 200), centerSpeed: 5))
        #expect(!steadiness.isJitter(current: current, measured: CGSize(width: 103, height: 200), centerSpeed: 100))
    }

    @Test func reseedKeepsFilteredSizeForStillObject() {
        let steadiness = IdentifySizeSteadiness()
        let detected = CGRect(x: 452, y: 403, width: 103, height: 197)
        let seed = steadiness.seedRect(detected: detected, filtered: box, centerSpeed: 5)
        #expect(seed.size == box.size)
        #expect(abs(seed.midX - detected.midX) < 1e-9 && abs(seed.midY - detected.midY) < 1e-9)
    }

    @Test func reseedUsesDetectorBoxForMovingOrResizedObject() {
        let steadiness = IdentifySizeSteadiness()
        let detected = CGRect(x: 452, y: 403, width: 103, height: 197)
        #expect(steadiness.seedRect(detected: detected, filtered: box, centerSpeed: 100) == detected)
        let grown = CGRect(x: 440, y: 380, width: 120, height: 240)
        #expect(steadiness.seedRect(detected: grown, filtered: box, centerSpeed: 5) == grown)
    }
}
