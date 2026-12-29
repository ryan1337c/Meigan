//
//  ARModeActionBarMetrics.swift
//  Meigan
//
//  Sizes for the shared action bar. `standard` is used by the phone bottom row and the iPad
//  trailing column; `condensed` is the same arrangement scaled for short landscape heights.
//  Both keep every control at or above the 44 pt minimum hit target.
//

import SwiftUI

struct ARModeActionBarScale: Equatable, Sendable {
    var placeSymbol: CGFloat
    var placeFrame: CGFloat
    var glyph: CGFloat
    var glyphFrame: CGFloat
    var padding: CGFloat
    var spacing: CGFloat
    var cameraCorner: CGFloat

    /// Footprint of Camera / Delete (glyph frame plus padding on both sides).
    var controlSize: CGFloat { glyphFrame + padding * 2 }
    var deleteCorner: CGFloat { controlSize / 2 }

    /// Height of the stacked column: Camera, plus, and (optionally) Delete.
    func columnHeight(showsDelete: Bool) -> CGFloat {
        let count: CGFloat = showsDelete ? 3 : 2
        let controls: CGFloat = showsDelete ? 2 : 1
        return controlSize * controls + placeFrame + spacing * (count - 1)
    }

    static let standard = ARModeActionBarScale(
        placeSymbol: 92, placeFrame: 104, glyph: 22, glyphFrame: 56, padding: 10, spacing: 16, cameraCorner: 20
    )
    static let condensed = ARModeActionBarScale(
        placeSymbol: 64, placeFrame: 72, glyph: 20, glyphFrame: 44, padding: 4, spacing: 6, cameraCorner: 14
    )
}

/// Standard-size values, kept as named constants for layout maths that sits beside the bar.
enum ARModeActionBarMetrics {
    static let placeSymbolSize = ARModeActionBarScale.standard.placeSymbol
    static let placeFrame = ARModeActionBarScale.standard.placeFrame
    /// Matches the bottom padding on the compact action bar in `OverlaysView`.
    static let compactRowBottomPadding: CGFloat = 8

    static let secondaryGlyphSize = ARModeActionBarScale.standard.glyph
    static let secondaryGlyphFrame = ARModeActionBarScale.standard.glyphFrame
    static let secondaryPadding = ARModeActionBarScale.standard.padding
    static let cameraCornerRadius = ARModeActionBarScale.standard.cameraCorner
    static let deleteCornerRadius = ARModeActionBarScale.standard.deleteCorner
    static let sideColumnSpacing = ARModeActionBarScale.standard.spacing
    /// Gap between the iPad column and the trailing edge.
    static let regularColumnTrailingPadding: CGFloat = 28
    static let minTarget: CGFloat = 44
    /// Delete / Undo / Reset in the portrait row: two fit left of the plus on the narrowest phone.
    static let rowSideGlyphFrame: CGFloat = 44
    static let rowSidePadding: CGFloat = 6
    static var rowSideControlSize: CGFloat { rowSideGlyphFrame + rowSidePadding * 2 }

    static var secondaryControlSize: CGFloat { ARModeActionBarScale.standard.controlSize }
}
