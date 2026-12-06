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
}

/// Equatable description of the bar: which buttons are visible, enabled, and which icon they use.
struct ARModeActionBarState: Equatable {
    static let placementBlockedHint = "Doesn't fit here"

    var placeIcon = "plus.circle.fill"
    var placeAccessibilityLabel = "Place"
    var showsPlace = false
    var placeEnabled = false
    var placementHint: String?

    var screenshotIcon = "camera.fill"
    var screenshotEnabled = true

    var showsDelete = false

    var showsStartScan = false
    var startScanReady = false
    var startScanBusy = false

    init() {}

    init(_ inputs: ARModeActionBarInputs) {
        let isDesign = inputs.feature == .design
        showsPlace = inputs.feature != .identify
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
        showsStartScan = inputs.feature == .flatten
            && inputs.flattenSegmentCount >= 3
            && !inputs.flattenRelocationActive
        startScanReady = inputs.flattenScanCornersReady
        startScanBusy = inputs.isFlattenScanActive
    }

    /// Changes here move buttons, so the bar animates its layout; enabled state fades on its own.
    var slotSignature: [Bool] {
        [showsDelete, showsPlace, showsStartScan]
    }
}

/// Callbacks the bar invokes; the host wires them once and they never depend on the mode.
struct ARModeActionBarActions {
    var place: () -> Void
    var screenshot: () -> Void
    var delete: () -> Void
    var startScan: () -> Void
}
