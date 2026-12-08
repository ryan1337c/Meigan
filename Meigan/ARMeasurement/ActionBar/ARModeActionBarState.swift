//
//  ARModeActionBarState.swift
//  Meigan
//
//  What the shared bottom action bar shows. Modes never build their own buttons: they only
//  change these values, so the bar's views keep their identity across every mode switch.
//

import Foundation

/// Raw HUD facts the bar's state is derived from.
struct ARModeActionBarInputs {
    var feature: ARFooterFeature
    /// Ruler / Flatten target flag (already false in Design view-only states).
    var hasValidTarget: Bool
    var trackingGuideActive: Bool
    var isFlattenScanActive: Bool
    var canPlaceDesignItem: Bool
    var isDesignPlacementBlocked: Bool
    var isDesignItemSelected: Bool
    var flattenSegmentCount: Int
    var flattenRelocationActive: Bool
    var flattenScanCornersReady: Bool
    /// Portrait phones fold the Design inspector into the action row, which adds Reset
    /// (nothing selected) and Undo (item selected) beside the other buttons.
    var showsDesignRowActions = false
}

/// Equatable description of the bar: which buttons are visible, enabled, and which icon they use.
struct ARModeActionBarState: Equatable {
    static let placementBlockedHint = "Doesn't fit here"

    var placeIcon = "plus.circle.fill"
    var placeAccessibilityLabel = "Place"
    var showsPlace = false
    var placeEnabled = false
    var placementHint: String?
    /// Ruler, Flatten and Design pin the plus at the row's (or column's) centre, with
    /// Camera and any side buttons spaced evenly around it. Identify has no plus.
    var centersPlace = false

    var screenshotIcon = "camera.fill"
    var screenshotEnabled = true

    var showsDelete = false
    /// Portrait Design row only. Placeholders for now: visible, no behaviour behind them yet.
    var showsReset = false
    var showsUndo = false

    var showsStartScan = false
    var startScanReady = false
    var startScanBusy = false

    init() {}

    init(_ inputs: ARModeActionBarInputs) {
        let isDesign = inputs.feature == .design
        showsPlace = inputs.feature != .identify
        centersPlace = showsPlace
        placeAccessibilityLabel = isDesign ? "Place" : "Add point"
        if isDesign {
            placeEnabled = inputs.canPlaceDesignItem
            placementHint = inputs.isDesignPlacementBlocked ? Self.placementBlockedHint : nil
        } else {
            placeEnabled = showsPlace
                && inputs.hasValidTarget
                && !inputs.trackingGuideActive
                && !inputs.isFlattenScanActive
        }
        screenshotEnabled = !(inputs.trackingGuideActive || inputs.isFlattenScanActive)
        showsDelete = isDesign && inputs.isDesignItemSelected
        showsReset = isDesign && inputs.showsDesignRowActions && !inputs.isDesignItemSelected
        showsUndo = isDesign && inputs.showsDesignRowActions && inputs.isDesignItemSelected
        showsStartScan = inputs.feature == .flatten
            && inputs.flattenSegmentCount >= 3
            && !inputs.flattenRelocationActive
        startScanReady = inputs.flattenScanCornersReady
        startScanBusy = inputs.isFlattenScanActive
    }

    /// Changes here move buttons, so the bar animates its layout; enabled state fades on its own.
    var slotSignature: [Bool] {
        [showsDelete, showsReset, showsUndo, showsPlace, showsStartScan]
    }
}

/// Callbacks the bar invokes; the host wires them once and they never depend on the mode.
struct ARModeActionBarActions {
    var place: () -> Void
    var screenshot: () -> Void
    var delete: () -> Void
    var startScan: () -> Void
    // TODO(design-actions): wire Reset (restore the draft / item to its defaults) and Undo
    // (step back the last Design edit). Both are visible placeholders until then.
    var reset: () -> Void = {}
    var undo: () -> Void = {}
}
