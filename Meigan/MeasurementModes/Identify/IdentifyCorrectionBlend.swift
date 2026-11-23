import CoreGraphics
import Foundation

/// Eases a shown box from where it was to where a new detection put it, so corrections slide
/// into place over a few display frames instead of snapping.
struct IdentifyCorrectionBlend {
    // Remaining offset of the old box from the new one at `start`: center and size.
    private let dx: CGFloat
    private let dy: CGFloat
    private let dw: CGFloat
    private let dh: CGFloat
    private let start: TimeInterval
    private let duration: TimeInterval

    /// Returns nil when there is nothing to ease.
    init?(from shown: CGRect, to target: CGRect, start: TimeInterval, duration: TimeInterval) {
        guard duration > 0, shown != target else { return nil }
        dx = shown.midX - target.midX
        dy = shown.midY - target.midY
        dw = shown.width - target.width
        dh = shown.height - target.height
        self.start = start
        self.duration = duration
    }

    /// `rect` plus whatever part of the correction hasn't been eased out by `time`.
    func apply(to rect: CGRect, at time: TimeInterval) -> CGRect {
        let remaining = remainingFraction(at: time)
        guard remaining > 0 else { return rect }
        let width = max(0, rect.width + dw * remaining)
        let height = max(0, rect.height + dh * remaining)
        return CGRect(x: rect.midX + dx * remaining - width / 2,
                      y: rect.midY + dy * remaining - height / 2,
                      width: width, height: height)
    }

    /// 1 at `start`, 0 once `duration` has passed, smoothstep in between (fast start, soft landing).
    private func remainingFraction(at time: TimeInterval) -> CGFloat {
        let progress = CGFloat(min(max((time - start) / duration, 0), 1))
        return 1 - progress * progress * (3 - 2 * progress)
    }
}
