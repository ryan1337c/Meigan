//
//  ARLayoutMode.swift
//  Meigan
//
//  The one place that decides how the AR HUD is arranged for the current window. Every
//  surface (action bar, guides, Design panel and keypad) reads this instead of repeating
//  size-class checks, so landscape phones, iPad and iPad Split View stay consistent.
//
//  The decision uses the window's size classes only (not the physical screen), so Split
//  View, Slide Over and Stage Manager windows resolve by the space they actually have.
//

import SwiftUI

nonisolated enum ARLayoutMode: Equatable, Sendable {
    /// iPhone portrait, and iPad windows narrower than a regular width (Slide Over, narrow
    /// Split View): action row along the bottom, Design card above it.
    case compactPortrait
    /// Short windows (iPhone landscape, either rotation): the iPad model with condensed
    /// metrics: panel on the leading side, Camera / + / Delete on the trailing edge.
    case landscapeRail
    /// iPad-sized windows: leading side panel, full-size trailing button column.
    case regular

    static func resolve(
        horizontal: UserInterfaceSizeClass?,
        vertical: UserInterfaceSizeClass?
    ) -> ARLayoutMode {
        if vertical == .compact { return .landscapeRail }
        if horizontal == .compact { return .compactPortrait }
        return .regular
    }

    /// Camera / + / Delete stack on the trailing edge instead of a bottom row.
    var usesSideRail: Bool { self != .compactPortrait }

    /// Longest a guide may wrap in the top bar. Short and wide layouts keep guides to two
    /// lines so the Design panel (which starts below them) is never covered.
    var guideLineLimit: Int { self == .compactPortrait ? 3 : 2 }

    var panelLayout: DesignPanelLayout {
        switch self {
        case .compactPortrait: return .compactPortrait
        case .landscapeRail: return .compactLandscape
        case .regular: return .regular
        }
    }
}
