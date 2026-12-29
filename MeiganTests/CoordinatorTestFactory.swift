//
//  CoordinatorTestFactory.swift
//  MeiganTests
//
//  A scene coordinator with no AR view, for tests that drive it the way SwiftUI does.
//

import SwiftUI
@testable import Meigan

extension ARSceneView.Coordinator {
    static func forTesting(
        sceneStatus: Binding<DesignSceneStatus> = .constant(DesignSceneStatus())
    ) -> ARSceneView.Coordinator {
        ARSceneView.Coordinator(
            isCoachingActive: .constant(false),
            isRelocalizing: .constant(false),
            hasValidTarget: .constant(false),
            measurementReadout: .constant(""),
            markCount: .constant(0),
            flattenSegmentCount: .constant(0),
            measurementModeRaw: .constant(ARFooterFeature.design.rawValue),
            measurementUnitRaw: .constant(""),
            screenshotPreviewImage: .constant(nil),
            flattenScanPreviewImage: .constant(nil),
            flattenScanResultImage: .constant(nil),
            flattenShapeFindings: .constant([]),
            flattenDetectionPreviewImage: .constant(nil),
            isFlattenScanActive: .constant(false),
            flattenScanCornersReady: .constant(false),
            hapticFeedbackEnabled: .constant(false),
            placementWarningMessage: .constant(""),
            placementWarningToken: .constant(0),
            placementBannerKind: .constant(.instruction),
            flattenRelocationActive: .constant(false),
            activeTrackingReason: .constant(nil),
            trackingGuideMessage: .constant(""),
            trackingGuideKind: .constant(.instruction),
            identifyDetections: .constant([]),
            designSceneStatus: sceneStatus
        )
    }
}
