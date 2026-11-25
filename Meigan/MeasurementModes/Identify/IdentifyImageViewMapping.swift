import CoreGraphics
import CoreVideo
import UIKit

/// Maps between view points and normalized coordinates in the upright (oriented) camera image.
///
/// ARView draws the camera aspect-fill: the image is scaled to cover the viewport and centered,
/// cropping the overflow on the longer axis. Detector boxes use a top-left origin; Vision's
/// tracker uses a bottom-left origin, so both conventions are provided.
struct IdentifyImageViewMapping: Equatable {
    private static let unitRect = CGRect(x: 0, y: 0, width: 1, height: 1)

    /// Size of the whole camera image on screen, including the cropped overflow.
    let displayedSize: CGSize
    /// View position of the image's top-left corner (negative on the cropped axis).
    let offset: CGPoint

    init?(orientedImageSize: CGSize, viewport: CGSize) {
        guard orientedImageSize.width > 0, orientedImageSize.height > 0,
              viewport.width > 0, viewport.height > 0 else { return nil }
        let scale = max(viewport.width / orientedImageSize.width,
                        viewport.height / orientedImageSize.height)
        displayedSize = CGSize(width: orientedImageSize.width * scale,
                               height: orientedImageSize.height * scale)
        offset = CGPoint(x: (viewport.width - displayedSize.width) / 2,
                         y: (viewport.height - displayedSize.height) / 2)
    }

    /// `capturedImage` is sensor-native (landscape), so portrait orientations swap width/height.
    init?(pixelBuffer: CVPixelBuffer, orientation: UIInterfaceOrientation, viewport: CGSize) {
        let width = CGFloat(CVPixelBufferGetWidth(pixelBuffer))
        let height = CGFloat(CVPixelBufferGetHeight(pixelBuffer))
        let isPortrait = orientation == .portrait || orientation == .portraitUpsideDown
        let size = isPortrait ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
        self.init(orientedImageSize: size, viewport: viewport)
    }

    /// View rect of a top-left-origin normalized image box.
    func viewRect(fromNormalized box: CGRect) -> CGRect {
        CGRect(x: box.minX * displayedSize.width + offset.x,
               y: box.minY * displayedSize.height + offset.y,
               width: box.width * displayedSize.width,
               height: box.height * displayedSize.height)
    }

    /// Top-left-origin normalized image box of a view rect; inverse of `viewRect(fromNormalized:)`.
    func normalizedRect(fromViewRect rect: CGRect) -> CGRect {
        CGRect(x: (rect.minX - offset.x) / displayedSize.width,
               y: (rect.minY - offset.y) / displayedSize.height,
               width: rect.width / displayedSize.width,
               height: rect.height / displayedSize.height)
    }

    /// View rect of a Vision (bottom-left-origin) normalized box.
    func viewRect(fromVisionRect box: CGRect) -> CGRect {
        viewRect(fromNormalized: Self.flippedVertically(box))
    }

    /// Vision (bottom-left-origin) box of a view rect, clipped to the image; nil when none of
    /// it is inside the image.
    func visionRect(fromViewRect rect: CGRect) -> CGRect? {
        let clipped = normalizedRect(fromViewRect: rect).intersection(Self.unitRect)
        guard !clipped.isNull, clipped.width > 0, clipped.height > 0 else { return nil }
        return Self.flippedVertically(clipped)
    }

    /// Switches a normalized box between top-left and bottom-left origins (its own inverse).
    static func flippedVertically(_ box: CGRect) -> CGRect {
        CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
    }
}
