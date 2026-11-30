//
//  ARMeasurementView+Design.swift
//  Meigan
//
//  Design Mode overlay and interaction wiring kept in an extension so
//  `ARMeasurementView.swift` stays under the 500-line cap.
//

import SwiftUI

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

    func handleDesignPlaceTap() {
        // Pass 1: Place button is enabled when dimensions are valid; Design Item placement is Pass 2.
    }
}
