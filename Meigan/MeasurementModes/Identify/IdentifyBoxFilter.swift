import CoreGraphics
import Foundation

/// Smooths a track's box across inference frames and predicts it while detections are missing.
protocol IdentifyBoxFiltering {
    /// Current best estimate of the box.
    var rect: CGRect { get }
    /// Advances the estimate by `dt` seconds without a measurement.
    mutating func predict(dt: TimeInterval)
    /// Folds in a measurement taken at the (already predicted) current time.
    mutating func correct(with measurement: CGRect)
    /// Scales the estimated velocity, used while coasting.
    mutating func dampVelocity(by factor: CGFloat)
    /// Moves the box without changing its velocity, e.g. to follow camera motion.
    mutating func translate(by offset: CGVector)
    /// Where the box is expected `lead` seconds from now; does not change state. The lead is
    /// scaled down while recent motion has been unpredictable, so a stop doesn't overshoot.
    func projected(by lead: TimeInterval) -> CGRect
}

/// One-dimensional constant-velocity Kalman filter. State is (value, rate); only value is measured.
/// Measurements far outside the predicted spread are treated as maneuvers: the stale rate is
/// cleared and the covariance inflated, so the filter re-locks within a frame instead of lagging,
/// then overshooting. `leadConfidence` tracks how well the rate has been predicting lately.
struct ConstantVelocityKalman1D {
    private(set) var value: CGFloat
    private(set) var rate: CGFloat = 0
    /// 0…1. Drops at once on a surprising measurement and recovers gradually while the
    /// constant-velocity model keeps fitting; scales how far `projected(by:)` extrapolates.
    private(set) var leadConfidence: CGFloat = 0

    // Symmetric 2×2 covariance [[p00, p01], [p01, p11]].
    private var p00: CGFloat
    private var p01: CGFloat = 0
    private var p11: CGFloat

    private let processNoise: CGFloat
    private let measurementNoise: CGFloat
    private let maneuverGateSigmas: CGFloat
    private let maneuverInflation: CGFloat
    private let leadConfidenceThreshold: CGFloat
    private let leadConfidenceSmoothing: CGFloat
    /// Interval of the latest predict step, used to turn a maneuver's jump into a rate uncertainty.
    private var lastInterval: CGFloat = 0.1

    init(value: CGFloat, processNoise: CGFloat, measurementNoise: CGFloat, initialRateVariance: CGFloat,
         maneuverGateSigmas: CGFloat = 0, maneuverInflation: CGFloat = 1,
         leadConfidenceThreshold: CGFloat = 6, leadConfidenceSmoothing: CGFloat = 0.5) {
        self.value = value
        self.processNoise = processNoise
        self.measurementNoise = measurementNoise
        self.maneuverGateSigmas = maneuverGateSigmas
        self.maneuverInflation = maneuverInflation
        self.leadConfidenceThreshold = leadConfidenceThreshold
        self.leadConfidenceSmoothing = leadConfidenceSmoothing
        self.p00 = measurementNoise
        self.p11 = initialRateVariance
    }

    /// x ← F x,  P ← F P Fᵀ + Q  with F = [[1, dt], [0, 1]] and white-acceleration Q.
    mutating func predict(dt: TimeInterval) {
        let t = CGFloat(dt)
        guard t > 0 else { return }
        lastInterval = t
        value += rate * t

        let t2 = t * t
        let q = processNoise
        let n00 = p00 + 2 * t * p01 + t2 * p11 + q * t2 * t2 / 4
        let n01 = p01 + t * p11 + q * t2 * t / 2
        let n11 = p11 + q * t2
        p00 = n00
        p01 = n01
        p11 = n11
    }

    /// Standard update with H = [1, 0].
    mutating func correct(with measurement: CGFloat) {
        let innovation = measurement - value
        let normalizedSquare = innovation * innovation / max(p00 + measurementNoise, .ulpOfOne)
        let maneuver = isManeuver(innovation)
        if maneuver {
            p00 += maneuverInflation * innovation * innovation
            let rateJump = innovation / lastInterval
            p11 += maneuverInflation * rateJump * rateJump
            p01 = 0
            // The old rate is what made the prediction wrong (typically a sudden stop): drop it
            // and relearn from the next measurements instead of carrying it past the object.
            rate = 0
        }
        updateLeadConfidence(normalizedSquare: normalizedSquare, isManeuver: maneuver)

        let innovationVariance = p00 + measurementNoise
        guard innovationVariance > 0 else { return }
        let k0 = p00 / innovationVariance
        let k1 = p01 / innovationVariance

        value += k0 * innovation
        rate += k1 * innovation

        let n00 = (1 - k0) * p00
        let n01 = (1 - k0) * p01
        let n11 = p11 - k1 * p01
        p00 = n00
        p01 = n01
        p11 = n11
    }

    mutating func dampRate(by factor: CGFloat) {
        rate *= factor
    }

    /// Treats the current value as measured and stops the rate: the quantity is known not to be
    /// changing. Keeps the covariance bounded, unlike skipping the update.
    mutating func hold() {
        correct(with: value)
        rate = 0
    }

    mutating func shift(by offset: CGFloat) {
        value += offset
    }

    func projected(by lead: TimeInterval) -> CGFloat {
        value + rate * CGFloat(lead) * leadConfidence
    }

    /// Falls immediately to the fit of the latest measurement, rises toward it smoothly.
    private mutating func updateLeadConfidence(normalizedSquare: CGFloat, isManeuver: Bool) {
        let fit = isManeuver || leadConfidenceThreshold <= 0
            ? 0
            : max(0, 1 - normalizedSquare / leadConfidenceThreshold)
        let smoothed = leadConfidenceSmoothing * leadConfidence + (1 - leadConfidenceSmoothing) * fit
        leadConfidence = min(fit, smoothed)
    }

    private func isManeuver(_ innovation: CGFloat) -> Bool {
        guard maneuverGateSigmas > 0 else { return false }
        let gate = maneuverGateSigmas * maneuverGateSigmas * (p00 + measurementNoise)
        return innovation * innovation > gate
    }
}

/// Filters a box as four independent constant-velocity channels: center x/y, width, height.
/// Width and height are filtered as logarithms, so smoothing, gating and the steadiness deadband
/// are relative to the box size: ±4% jitter looks the same on a 50 pt box as on a 500 pt one.
struct IdentifyKalmanBoxFilter: IdentifyBoxFiltering {
    private var centerX: ConstantVelocityKalman1D
    private var centerY: ConstantVelocityKalman1D
    private var logWidth: ConstantVelocityKalman1D
    private var logHeight: ConstantVelocityKalman1D
    private let minimumSide: CGFloat
    private let sizeRateRetentionPerSecond: CGFloat
    private let extrapolatesSize: Bool
    private let steadiness: IdentifySizeSteadiness

    init(rect: CGRect, config: IdentifyTrackingConfig.Kalman = .init(),
         steadiness: IdentifyTrackingConfig.SizeSteadiness = .init()) {
        func channel(_ value: CGFloat, _ q: CGFloat, _ r: CGFloat, _ rateVariance: CGFloat) -> ConstantVelocityKalman1D {
            ConstantVelocityKalman1D(value: value, processNoise: q, measurementNoise: r,
                                     initialRateVariance: rateVariance,
                                     maneuverGateSigmas: config.maneuverGateSigmas,
                                     maneuverInflation: config.maneuverInflation,
                                     leadConfidenceThreshold: config.leadConfidenceThreshold,
                                     leadConfidenceSmoothing: config.leadConfidenceSmoothing)
        }
        let position = (config.positionProcessNoise, config.positionMeasurementNoise, config.initialRateVariance)
        let size = (config.logSizeProcessNoise, config.logSizeMeasurementNoise, config.logSizeInitialRateVariance)
        centerX = channel(rect.midX, position.0, position.1, position.2)
        centerY = channel(rect.midY, position.0, position.1, position.2)
        logWidth = channel(Self.logSide(rect.width, minimum: config.minimumSide), size.0, size.1, size.2)
        logHeight = channel(Self.logSide(rect.height, minimum: config.minimumSide), size.0, size.1, size.2)
        minimumSide = config.minimumSide
        sizeRateRetentionPerSecond = config.sizeRateRetentionPerSecond
        extrapolatesSize = config.extrapolatesSize
        self.steadiness = IdentifySizeSteadiness(config: steadiness)
    }

    var rect: CGRect {
        makeRect(centerX.value, centerY.value, exp(logWidth.value), exp(logHeight.value))
    }

    /// Estimated speed of the box center, in points per second.
    var centerSpeed: CGFloat { hypot(centerX.rate, centerY.rate) }

    mutating func predict(dt: TimeInterval) {
        centerX.predict(dt: dt)
        centerY.predict(dt: dt)
        logWidth.predict(dt: dt)
        logHeight.predict(dt: dt)
        guard dt > 0 else { return }
        // Keeps size velocity near zero so the size doesn't keep drifting between measurements.
        let retention = pow(sizeRateRetentionPerSecond, CGFloat(dt))
        logWidth.dampRate(by: retention)
        logHeight.dampRate(by: retention)
    }

    /// Position is always corrected. Size is held (no change, no growth rate) when the object is
    /// still and the measured size is within the steadiness deadband (detector jitter); larger
    /// changes pass through.
    mutating func correct(with measurement: CGRect) {
        let holdsSize = steadiness.isJitter(current: rect.size, measured: measurement.size,
                                            centerSpeed: centerSpeed)
        centerX.correct(with: measurement.midX)
        centerY.correct(with: measurement.midY)
        guard !holdsSize else {
            logWidth.hold()
            logHeight.hold()
            return
        }
        logWidth.correct(with: Self.logSide(measurement.width, minimum: minimumSide))
        logHeight.correct(with: Self.logSide(measurement.height, minimum: minimumSide))
    }

    mutating func dampVelocity(by factor: CGFloat) {
        centerX.dampRate(by: factor)
        centerY.dampRate(by: factor)
        logWidth.dampRate(by: factor)
        logHeight.dampRate(by: factor)
    }

    /// Width and height are unaffected: camera motion is applied as a pure shift.
    mutating func translate(by offset: CGVector) {
        centerX.shift(by: offset.dx)
        centerY.shift(by: offset.dy)
    }

    func projected(by lead: TimeInterval) -> CGRect {
        let sizeLead = extrapolatesSize ? lead : 0
        return makeRect(centerX.projected(by: lead), centerY.projected(by: lead),
                        exp(logWidth.projected(by: sizeLead)), exp(logHeight.projected(by: sizeLead)))
    }

    private static func logSide(_ side: CGFloat, minimum: CGFloat) -> CGFloat {
        log(max(side, minimum, 1))
    }

    private func makeRect(_ cx: CGFloat, _ cy: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        let w = max(w, minimumSide)
        let h = max(h, minimumSide)
        return CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
    }
}
