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

    var canPlaceDesignItem: Bool {
        let noTrackingGuide = trackingGuideMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return designState.canPlace()
            && designState.sceneStatus.hasValidSurface
            && !designState.sceneStatus.isAtLimit
            && noTrackingGuide
            && !isFlattenScanActive
    }

    var designGuideText: String {
        if designState.sceneStatus.isAtLimit {
            return "Maximum of \(DesignSession.defaultMaxCount) items placed — tap Clear to start over"
        }
        if designState.canPlace(), hasValidTarget, !designState.sceneStatus.hasValidSurface {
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
