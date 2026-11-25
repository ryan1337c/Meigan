import CoreGraphics

/// Tells detector size jitter apart from a real size change for a still object.
///
/// Consecutive detections of a stationary object disagree on its size by a few percent. Feeding
/// that into the filter (or re-seeding the Vision tracker with it) makes the box breathe, so
/// while the object is still, size differences inside a small relative deadband are ignored.
/// Larger differences (the object really got closer or farther) always pass through.
struct IdentifySizeSteadiness {
    let config: IdentifyTrackingConfig.SizeSteadiness

    init(config: IdentifyTrackingConfig.SizeSteadiness = .init()) {
        self.config = config
    }

    /// True when the object is still (`centerSpeed` in points/s) and `measured` is within the
    /// deadband of `current` on both sides.
    func isJitter(current: CGSize, measured: CGSize, centerSpeed: CGFloat) -> Bool {
        guard config.isEnabled, centerSpeed < config.stationarySpeed else { return false }
        return Self.relativeChange(from: current.width, to: measured.width) <= config.relativeDeadband
            && Self.relativeChange(from: current.height, to: measured.height) <= config.relativeDeadband
    }

    /// Seed box for a Vision tracker: the detector's center, with the filtered size kept when the
    /// detector's size differs from it only by jitter.
    func seedRect(detected: CGRect, filtered: CGRect, centerSpeed: CGFloat) -> CGRect {
        guard isJitter(current: filtered.size, measured: detected.size, centerSpeed: centerSpeed) else {
            return detected
        }
        return CGRect(x: detected.midX - filtered.width / 2, y: detected.midY - filtered.height / 2,
                      width: filtered.width, height: filtered.height)
    }

    private static func relativeChange(from current: CGFloat, to measured: CGFloat) -> CGFloat {
        guard current > 0 else { return .infinity }
        return abs(measured - current) / current
    }
}
