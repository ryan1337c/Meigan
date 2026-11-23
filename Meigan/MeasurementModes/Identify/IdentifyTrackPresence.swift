import CoreGraphics

/// Decides how present a track is: whether it survives, how confident its label reads,
/// and how visible its box should be while it fades out.
struct IdentifyTrackPresence {
    /// EMA of per-frame confidence, where a missed frame counts as 0.
    private(set) var existence: Float
    /// Smoothed confidence of the displayed label; unchanged by misses so the text stays truthful.
    private(set) var displayConfidence: Float
    private var existenceAtLastHit: Float
    private let config: IdentifyTrackingConfig.Presence

    init(confidence: Float, config: IdentifyTrackingConfig.Presence = .init()) {
        self.existence = confidence
        self.displayConfidence = confidence
        self.existenceAtLastHit = confidence
        self.config = config
    }

    var isAlive: Bool { existence >= config.dropThreshold }

    /// 1 while matched; fades toward `minimumOpacity` as existence decays toward the drop threshold.
    var opacity: CGFloat {
        let range = existenceAtLastHit - config.dropThreshold
        guard range > 0 else { return 1 }
        let t = CGFloat((existence - config.dropThreshold) / range)
        return config.minimumOpacity + (1 - config.minimumOpacity) * min(1, max(0, t))
    }

    /// `labelConfidence` is the detection's confidence when it agrees with the shown label, else nil.
    mutating func registerHit(confidence: Float, labelConfidence: Float?) {
        existence = config.existenceDecay * existence + (1 - config.existenceDecay) * confidence
        existenceAtLastHit = existence
        if let labelConfidence {
            displayConfidence = config.confidenceSmoothing * displayConfidence
                + (1 - config.confidenceSmoothing) * labelConfidence
        }
    }

    mutating func registerMiss() {
        existence *= config.existenceDecay
    }

    /// The shown label changed, so the old label's smoothed confidence no longer applies.
    mutating func resetDisplayConfidence(to confidence: Float) {
        displayConfidence = confidence
    }
}
