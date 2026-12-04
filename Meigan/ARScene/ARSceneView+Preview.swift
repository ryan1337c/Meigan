//
//  ARSceneView+Preview.swift
//  Meigan
//
//  SwiftUI preview for `ARSceneView`. Kept out of `ARSceneView.swift` so that
//  file can stay under the 500-line cap.
//

import SwiftUI

#Preview {
    ARSceneView(
        isSessionPaused: false,
        isCoachingActive: .constant(false),
        isRelocalizing: .constant(false),
        hasValidTarget: .constant(false),
        measurementReadout: .constant("—"),
        markCount: .constant(0),
        flattenSegmentCount: .constant(0),
        measurementModeRaw: .constant(ARFooterFeature.ruler.rawValue),
        measurementUnitRaw: .constant(MeasurementUnit.metric.rawValue),
        placeMarkToken: .constant(0),
        clearMarksToken: .constant(0),
        screenshotToken: .constant(0),
        screenshotPreviewImage: .constant(nil),
        flattenScanToken: .constant(0),
        flattenScanPreviewImage: .constant(nil),
        flattenScanResultImage: .constant(nil),
        flattenShapeFindings: .constant([]),
        flattenDetectionPreviewImage: .constant(nil),
        isFlattenScanActive: .constant(false),
        flattenScanCornersReady: .constant(false),
        hapticFeedbackEnabled: .constant(true),
        placementWarningMessage: .constant(""),
        placementWarningToken: .constant(0),
        placementBannerKind: .constant(.alert),
        flattenRelocationActive: .constant(false),
        flattenFooterHeight: .constant(0),
        trackingGuideShowThreshold: 6,
        activeTrackingReason: .constant(nil),
        trackingGuideMessage: .constant(""),
        trackingGuideKind: .constant(.instruction),
        identifyDetections: .constant([]),
        designInput: DesignSceneInput(), designSceneStatus: .constant(DesignSceneStatus())
    )
}
