//
//  DesignInspectorStyle.swift
//  Meigan
//
//  Shared look for the Design inspector's segmented fields, so the active field reads clearly
//  against inactive ones on both the iPhone card and the iPad panel.
//

import SwiftUI

enum DesignInspectorStyle {
    /// Active field: solid accent fill, full-strength white text.
    static let activeFill = Color.accentColor
    static let activeLabelOpacity: Double = 1.0
    static let activeValueOpacity: Double = 1.0

    /// Inactive fields: no fill on a darker track, visibly dimmer text.
    static let trackFill = Color.black.opacity(0.30)
    static let inactiveLabelOpacity: Double = 0.5
    static let inactiveValueOpacity: Double = 0.62

    /// Text saying a size or pose can't be used.
    static let warning = Color(red: 1.0, green: 0.55, blue: 0.55)

    /// A control that can't be used right now.
    static let unavailableOpacity: Double = 0.7

    static let controlCorner: CGFloat = 11
    static let trackCorner: CGFloat = 14
    static let minTarget: CGFloat = 44
}
