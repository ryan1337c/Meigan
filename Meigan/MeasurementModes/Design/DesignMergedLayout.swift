//
//  DesignMergedLayout.swift
//  Meigan
//
//  Height budget for the portrait merged Design container. The whole container (glass top
//  edge down to the top of the mode tab bar, action row included) is at most one third of
//  the screen. The content above the shared action row may scroll if it cannot fit.
//

import CoreGraphics

nonisolated enum DesignMergedLayout {
    /// Share of the screen the container may use at most.
    static let maxScreenFraction: CGFloat = 1.0 / 3.0

    static let grabberHeight: CGFloat = 16
    static let summaryHeight: CGFloat = 44
    static let stepperSize: CGFloat = 44
    static let sliderHeight: CGFloat = 24

    /// Screen height from a geometry that respects the safe area (adds the insets back).
    static func screenHeight(geometryHeight: CGFloat, safeAreaTop: CGFloat, safeAreaBottom: CGFloat) -> CGFloat {
        geometryHeight + safeAreaTop + safeAreaBottom
    }

    /// Tallest the container may be: one third of the screen.
    static func heightCap(screenHeight: CGFloat) -> CGFloat {
        max(0, screenHeight * maxScreenFraction)
    }

    /// Height left for the grabber, inspector / keypad / summary above the shared action row.
    static func contentCap(screenHeight: CGFloat, actionRowReserve: CGFloat) -> CGFloat {
        max(0, heightCap(screenHeight: screenHeight) - actionRowReserve)
    }
}
