//
//  ARMeasurementView+Design.swift
//  Meigan
//
//  Design Mode overlay and interaction wiring kept in an extension so
//  `ARMeasurementView.swift` stays under the 500-line cap.
//

import SwiftUI
import UIKit

extension ARMeasurementView {
    @ViewBuilder
    func designModeOverlay(isSelected: Bool, isCoachingActive: Bool, footerHeight: CGFloat) -> some View {
        if isSelected, !isCoachingActive {
            DesignModeOverlay(state: $designState, footerHeight: footerHeight)
        }
    }

    func prepareDesignModeIfNeeded(for feature: ARFooterFeature, settingsUnitRaw: String) {
        guard feature == .design else { return }
        let unit = MeasurementUnit.from(storage: settingsUnitRaw)
        designState.seedInitialUnitIfNeeded(from: unit)
    }

    private var hasDesignPlacementPrerequisites: Bool {
        let noTrackingGuide = trackingGuideMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return designState.canPlace()
            && designState.sceneStatus.hasValidSurface
            && !designState.sceneStatus.isAtLimit
            && noTrackingGuide
            && !isFlattenScanActive
    }

    /// Hide preview is a view mode: no crosshair, no placing, no aiming hints.
    private var isDesignViewOnly: Bool {
        designState.isPreviewHidden
    }

    /// Target flag for the HUD; false in Design view mode so the crosshair dot hides.
    /// (`isPreviewHidden` resets when leaving Design, so other modes are unaffected.)
    var overlayHasValidTarget: Bool {
        hasValidTarget && !isDesignViewOnly
    }

    var canPlaceDesignItem: Bool {
        hasDesignPlacementPrerequisites && designState.isValidPlacement && !isDesignViewOnly
    }

    var isDesignPlacementBlocked: Bool {
        hasDesignPlacementPrerequisites && !designState.isValidPlacement && !isDesignViewOnly
    }

    var designGuideText: String {
        if designState.sceneStatus.isAtLimit {
            return "Maximum of \(DesignSession.defaultMaxCount) items placed — tap Clear All to start over"
        }
        if !isDesignViewOnly, designState.canPlace(), hasValidTarget, !designState.sceneStatus.hasValidSurface {
            return "Aim at a flat horizontal surface"
        }
        return ""
    }

    func handleDesignPlaceTap() {
        guard canPlaceDesignItem else { return }
        placeMarkToken += 1
        if settings.hapticFeedbackEnabled {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }
}
