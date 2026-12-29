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
    /// Mounted beneath `OverlaysView` so the shared action bar renders on top of the portrait
    /// container's glass; the panel and keypad never overlap its buttons by layout.
    @ViewBuilder
    func designModeOverlay(isSelected: Bool, isCoachingActive: Bool, footerHeight: CGFloat) -> some View {
        if isSelected {
            DesignModeOverlay(state: $designState, footerHeight: footerHeight)
                .opacity(isCoachingActive ? 0 : 1)
                .allowsHitTesting(!isCoachingActive)
                .accessibilityHidden(isCoachingActive)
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

    /// Hide preview, a post-place ghost suppression, or an active item selection
    /// suppresses crosshair, placing, and aiming hints (including "Doesn't fit here").
    private var isDesignViewOnly: Bool {
        designState.isPreviewHidden
            || designState.sceneStatus.isPreviewSuppressed
            || designState.hasSelection
    }

    /// True for one item or a whole assembly, so both get Delete.
    var isDesignItemSelected: Bool {
        designState.canDeleteSelection
    }

    /// Target flag for the HUD; false in Design view mode or while editing a selected item.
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
        if designState.hasSelection {
            return ""
        }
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
            MeasurementHaptics.medium()
        }
    }

    func handleDesignDeleteTap() {
        guard designState.requestDeletion() else { return }
        playDesignDeletionHaptic()
    }

    /// Asks before an assembly is deleted; single items never show this.
    @ViewBuilder
    var designDeletionDialog: some View {
        if let prompt = designState.deletionPrompt {
            DeleteAssemblyDialog(
                title: prompt,
                onDelete: {
                    guard designState.confirmAssemblyDeletion() else { return }
                    playDesignDeletionHaptic()
                },
                onCancel: { designState.cancelAssemblyDeletion() }
            )
            .transition(.opacity)
        }
    }

    private func playDesignDeletionHaptic() {
        if settings.hapticFeedbackEnabled {
            MeasurementHaptics.medium()
        }
    }
}
