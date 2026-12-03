//
//  DesignEdgeStyle.swift
//  Meigan
//
//  Shared edge and dashed-outline thickness for the live preview, placed Design
//  Items, and coral blocked-zone outlines.
//

import Foundation

nonisolated enum DesignEdgeStyle {
    /// Upper bound for unselected / preview / dashed edges (2 mm).
    static let maxThicknessMeters: Float = 0.002
    /// Lower bound so very small items still have a visible edge (0.6 mm).
    static let minThicknessMeters: Float = 0.0006
    /// Fraction of the item's smallest dimension, then clamped to min/max.
    static let thicknessFraction: Float = 0.06
    /// Selection highlight, relative to the unselected edge thickness.
    static let selectedMultiplier: Float = 1.6

    /// Coral dashed-edge on length (11 mm at the default scale).
    static let dashLengthMeters: Float = 0.011
    /// Gap between coral dashes (7 mm at the default scale).
    static let gapLengthMeters: Float = 0.007

    /// Unselected edge thickness for `shape`, optionally scaled (e.g. selection).
    static func thickness(for shape: DesignShape, multiplier: Float = 1.0) -> Float {
        let extents = shape.localBounds.extents
        let minDim = min(extents.x, min(extents.y, extents.z))
        let base = min(maxThicknessMeters, max(minThicknessMeters, minDim * thicknessFraction))
        return base * multiplier
    }

    /// Unselected edge thickness for `dimensions`, optionally scaled (e.g. selection).
    static func thickness(for dimensions: DesignDimensions, multiplier: Float = 1.0) -> Float {
        thickness(for: .box(dimensions), multiplier: multiplier)
    }
}
