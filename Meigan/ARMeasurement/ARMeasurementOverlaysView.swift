//
//  ARMeasurementOverlaysView.swift
//  Meigan
//
//  Full-screen HUD layered over the AR scene: back button, guidance banners, crosshair,
//  clear controls, the shared action bar (`ARModeActionBar`), and the mode footer.
//

import SwiftUI

// View for crosshair, buttons, etc.
struct OverlaysView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    let isCoachingActive: Bool
    let isRelocalizing: Bool
    let hasValidTarget: Bool
    let selectedFeature: ARFooterFeature
    let flattenSegmentCount: Int
    let flattenRelocationActive: Bool
    let flattenScanCornersReady: Bool
    let isFlattenScanActive: Bool
    let placementWarningMessage: String
    let placementBannerKind: PlacementBannerKind
    let trackingGuideMessage: String
    let trackingGuideKind: PlacementBannerKind
    /// When set, top guidance is hidden and this banner occupies that slot (e.g. after Save to Photos).
    let photoSavedBannerMessage: String?
    let profileInitial: String
    let isGuest: Bool
    let hasPinnedPoints: Bool
    let lockedFeatures: Set<ARFooterFeature>
    let canPlaceDesignItem: Bool
    let isDesignPlacementBlocked: Bool
    let designGuideText: String
    let isDesignItemSelected: Bool
    let onBack: () -> Void
    let onStartScan: () -> Void
    let onSelectFeature: (ARFooterFeature) -> Void
    let onScreenshot: () -> Void
    let onPlaceMark: () -> Void
    let onPlaceDesignItem: () -> Void
    let onDeleteDesignItem: () -> Void
    let onClearMarks: () -> Void
    let onAccount: () -> Void
    let onSettings: () -> Void
    let onLogOut: () -> Void
    let onFooterHeightChange: (CGFloat) -> Void

    private var trackingGuideActive: Bool {
        !trackingGuideMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// How the HUD is arranged for this window (see `ARLayoutMode`).
    private var layoutMode: ARLayoutMode {
        .resolve(horizontal: horizontalSizeClass, vertical: verticalSizeClass)
    }

    private var hintText: String {
        if selectedFeature == .identify || selectedFeature == .design {
            return ""
        }
        if selectedFeature == .flatten && flattenRelocationActive {
            return "Corner selected, move to re adjust"
        }
        if selectedFeature == .flatten {
            guard flattenSegmentCount < 4 else { return "" }
            return "Add point (\(flattenSegmentCount + 1)/4)"
        }
        return "Add a point"
    }

    private var trimmedHintText: String {
        hintText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Same capsule as coordinator `showPlacementWarning(..., .instruction)` messages (“Corner …”, “All 4 corners…”).
    private var secondaryGuideText: String {
        guard !isFlattenScanActive else { return "" }
        if trackingGuideActive {
            return trackingGuideMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !placementWarningMessage.isEmpty {
            return placementWarningMessage
        }
        if selectedFeature == .design, !designGuideText.isEmpty {
            return designGuideText
        }
        if selectedFeature == .flatten,
           flattenSegmentCount >= 3,
           !flattenRelocationActive,
           !flattenScanCornersReady {
            return Self.scanCornersUnavailableGuide
        }
        return ""
    }

    private var secondaryGuideKind: PlacementBannerKind {
        if trackingGuideActive {
            return trackingGuideKind
        }
        if !placementWarningMessage.isEmpty {
            return placementBannerKind
        }
        return .instruction
    }

    private static let scanCornersUnavailableGuide =
        "Start Scan is unavailable until all four corner marks appear inside the frame."

    /// Drives ease-in (no ease-out) when hint / tracking / placement secondary copy changes.
    private var guidanceAnimationSignature: String {
        let sec = secondaryGuideText.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(isFlattenScanActive)|\(trackingGuideActive)|\(trimmedHintText)|\(sec)|\(String(describing: secondaryGuideKind))"
    }

    var body: some View {
        ZStack {
            if !isCoachingActive {
                // The center dot is a 3D child entity of the reticle ring at local `.zero`,
                // so ring and dot render in the same RealityKit pass and cannot drift apart.

                VStack(spacing: 0) {
                    topChrome

                    Spacer()

                    VStack(spacing: 10) {
                        if layoutMode.usesSideRail {
                            if actionBarState.showsStartScan {
                                HStack {
                                    Spacer()
                                    ARModeStartScanButton(
                                        isReady: actionBarState.startScanReady,
                                        isBusy: actionBarState.startScanBusy,
                                        action: onStartScan
                                    )
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                            }
                        } else {
                            ARModeActionBar(placement: .bottomRow, state: actionBarState, actions: actionBarActions)
                        }
                    }
                    .padding(.bottom, ARModeActionBarMetrics.compactRowBottomPadding)
                }
                .overlay(alignment: .trailing) {
                    // Landscape phones: the iPad arrangement, condensed. Overlaying the VStack
                    // (not the full screen) keeps the rail clear of the footer.
                    if layoutMode == .landscapeRail {
                        ARLandscapeActionRail(state: actionBarState, actions: actionBarActions)
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    ARApplicationFooter(
                        profileInitial: profileInitial,
                        isGuest: isGuest,
                        selectedFeature: selectedFeature,
                        lockedFeatures: lockedFeatures,
                        interactionLockedDuringFlattenScan: isFlattenScanActive,
                        onSelectFeature: onSelectFeature,
                        onAccount: onAccount,
                        onSettings: onSettings,
                        onLogOut: onLogOut
                    )
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(key: ARFooterHeightPreferenceKey.self, value: proxy.size.height)
                        }
                    )
                    .frame(maxWidth: .infinity)
                    .background {
                        Rectangle()
                        .fill(Color.black.opacity(0.78))
                        .ignoresSafeArea(edges: [.horizontal, .bottom])
                    }
                }

                if layoutMode == .regular {
                    ARModeActionBar(placement: .sideColumn, state: actionBarState, actions: actionBarActions)
                        .padding(.trailing, ARModeActionBarMetrics.regularColumnTrailingPadding)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                }
            }
        }
        .foregroundColor(.white)
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: photoSavedBannerMessage)
        .onPreferenceChange(ARFooterHeightPreferenceKey.self, perform: onFooterHeightChange)
    }

    private var isDesignMode: Bool {
        selectedFeature == .design
    }

    /// Guides always sit in the top bar between Back and Clear All, in every layout. The Design
    /// panel starts below the bar (`DesignTopChromeLayout.panelTopInset`), so they never overlap it.
    /// Landscape phones also hold space for the eye beside Clear All, which keeps the trailing
    /// rail below a single short row.
    private var topChrome: some View {
        HStack(alignment: .top, spacing: DesignTopChromeLayout.columnSpacing) {
            backButton
            guidanceSlot
                .frame(maxWidth: layoutMode == .regular ? DesignTopChromeLayout.bannerMaxWidth : .infinity)
                .frame(maxWidth: .infinity, minHeight: DesignTopChromeLayout.controlMinHeight)
            if isDesignMode, layoutMode == .landscapeRail {
                DesignPreviewToggleButton.slotReserve
            }
            clearButton
        }
        .padding(.horizontal, DesignTopChromeLayout.rowHorizontalPadding)
        .padding(.top, DesignTopChromeLayout.rowTopPadding)
        .padding(.bottom, isDesignMode ? DesignTopChromeLayout.spacingBelowClear : 8)
    }

    @ViewBuilder
    private var guidanceSlot: some View {
        let lineLimit = layoutMode.guideLineLimit
        if isFlattenScanActive {
            Color.clear
                .frame(height: 1)
        } else if let savedMessage = photoSavedBannerMessage {
            TopDownNoticeBanner(message: savedMessage, sitsInTopBar: true, lineLimit: lineLimit)
                .transition(.move(edge: .top).combined(with: .opacity))
        } else {
            VStack(spacing: 4) {
                if !trackingGuideActive, !isFlattenScanActive, !trimmedHintText.isEmpty {
                    Text(hintText)
                        .font(.callout.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .lineLimit(lineLimit)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 12)
                        .padding(.vertical, DesignTopChromeLayout.guideVerticalPadding)
                        .background(.thinMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color.black.opacity(0.25))
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }

                OverlayGuideBanner(
                    text: secondaryGuideText,
                    kind: secondaryGuideKind,
                    sitsInTopBar: true,
                    lineLimit: lineLimit
                )
            }
            .frame(maxWidth: .infinity)
            .animation(.easeIn(duration: 0.14), value: guidanceAnimationSignature)
        }
    }

    private var backButton: some View {
        Button {
            onBack()
        } label: {
            Image(systemName: "arrow.backward")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(minWidth: 46, minHeight: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .disabled(isFlattenScanActive)
        .opacity(isFlattenScanActive ? 0.45 : 1)
        .accessibilityLabel("Back")
    }

    private var clearButton: some View {
        Button {
            onClearMarks()
        } label: {
            Text("Clear All")
                .font(.callout.weight(.semibold))
                .foregroundStyle(hasPinnedPoints ? Color.white : Color.white.opacity(0.4))
                .animation(.easeInOut(duration: 0.28), value: hasPinnedPoints)
                .frame(minWidth: 56, minHeight: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .disabled(isFlattenScanActive || (selectedFeature == .design && !hasPinnedPoints))
        .opacity(isFlattenScanActive ? 0.45 : 1)
    }

    private var actionBarState: ARModeActionBarState {
        var state = ARModeActionBarState(
            ARModeActionBarInputs(
                feature: selectedFeature,
                hasValidTarget: hasValidTarget,
                trackingGuideActive: trackingGuideActive,
                isFlattenScanActive: isFlattenScanActive,
                canPlaceDesignItem: canPlaceDesignItem,
                isDesignPlacementBlocked: isDesignPlacementBlocked,
                isDesignItemSelected: isDesignItemSelected,
                flattenSegmentCount: flattenSegmentCount,
                flattenRelocationActive: flattenRelocationActive,
                flattenScanCornersReady: flattenScanCornersReady,
                showsDesignRowActions: layoutMode == .compactPortrait
            )
        )
        // Phones (portrait and landscape): "Doesn't fit here" is attached to the Design panel,
        // not the plus. Only the iPad layout shows it beside the plus.
        if layoutMode != .regular {
            state.placementHint = nil
        }
        return state
    }

    /// One wiring for every mode: Design places a shape, the other modes drop a point.
    private var actionBarActions: ARModeActionBarActions {
        ARModeActionBarActions(
            place: { selectedFeature == .design ? onPlaceDesignItem() : onPlaceMark() },
            screenshot: onScreenshot,
            delete: onDeleteDesignItem,
            startScan: onStartScan
        )
    }
}

private struct ARFooterHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
