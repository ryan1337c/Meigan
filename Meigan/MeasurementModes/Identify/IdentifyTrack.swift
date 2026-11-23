import CoreGraphics
import Foundation
import simd

/// A detected object followed across inference frames.
struct IdentifyTrack {
    let id: UUID
    var label: String
    var filter: any IdentifyBoxFiltering
    var presence: IdentifyTrackPresence
    /// Consecutive inference frames this track went unmatched (coasting).
    var missFrames: Int = 0
    /// Total inference frames this track was matched (including the one that created it).
    var hitCount: Int = 1
    /// Decayed, accumulated confidence per label; the displayed `label` only changes when
    /// another label clearly overtakes it.
    var labelScores: [String: Float] = [:]
    var centralityNormalized: CGFloat = 0
    var proximityNormalized: CGFloat = 0
    var score: CGFloat = 0
    /// World point under the box center, used to move the box with the camera between detections.
    var anchorWorld: SIMD3<Float>?
    /// The latest unfiltered detector box (debug overlay); nil while coasting.
    var rawRect: CGRect?
    /// Eases the shown box after a detection moved it; nil when nothing is being eased.
    var correctionBlend: IdentifyCorrectionBlend?

    var viewRect: CGRect { filter.rect }
    var isCoasting: Bool { missFrames > 0 }
}
