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
struct IdentifyKalmanBoxFilter: IdentifyBoxFiltering {
    private var centerX: ConstantVelocityKalman1D
    private var centerY: ConstantVelocityKalman1D
    private var width: ConstantVelocityKalman1D
    private var height: ConstantVelocityKalman1D
    private let minimumSide: CGFloat

    init(rect: CGRect, config: IdentifyTrackingConfig.Kalman = .init()) {
        func channel(_ value: CGFloat, _ q: CGFloat, _ r: CGFloat) -> ConstantVelocityKalman1D {
            ConstantVelocityKalman1D(value: value, processNoise: q, measurementNoise: r,
                                     initialRateVariance: config.initialRateVariance,
                                     maneuverGateSigmas: config.maneuverGateSigmas,
                                     maneuverInflation: config.maneuverInflation,
                                     leadConfidenceThreshold: config.leadConfidenceThreshold,
                                     leadConfidenceSmoothing: config.leadConfidenceSmoothing)
        }
        centerX = channel(rect.midX, config.positionProcessNoise, config.positionMeasurementNoise)
        centerY = channel(rect.midY, config.positionProcessNoise, config.positionMeasurementNoise)
        width = channel(rect.width, config.sizeProcessNoise, config.sizeMeasurementNoise)
        height = channel(rect.height, config.sizeProcessNoise, config.sizeMeasurementNoise)
        minimumSide = config.minimumSide
    }

    var rect: CGRect {
        makeRect(centerX.value, centerY.value, width.value, height.value)
    }

    mutating func predict(dt: TimeInterval) {
        centerX.predict(dt: dt)
        centerY.predict(dt: dt)
        width.predict(dt: dt)
        height.predict(dt: dt)
    }

    mutating func correct(with measurement: CGRect) {
        centerX.correct(with: measurement.midX)
        centerY.correct(with: measurement.midY)
        width.correct(with: measurement.width)
        height.correct(with: measurement.height)
    }

    mutating func dampVelocity(by factor: CGFloat) {
        centerX.dampRate(by: factor)
        centerY.dampRate(by: factor)
        width.dampRate(by: factor)
        height.dampRate(by: factor)
    }

    /// Width and height are unaffected: camera motion is applied as a pure shift.
    mutating func translate(by offset: CGVector) {
        centerX.shift(by: offset.dx)
        centerY.shift(by: offset.dy)
    }

    func projected(by lead: TimeInterval) -> CGRect {
        makeRect(centerX.projected(by: lead), centerY.projected(by: lead),
                 width.projected(by: lead), height.projected(by: lead))
    }

    private func makeRect(_ cx: CGFloat, _ cy: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        let w = max(w, minimumSide)
        let h = max(h, minimumSide)
        return CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
    }
}
