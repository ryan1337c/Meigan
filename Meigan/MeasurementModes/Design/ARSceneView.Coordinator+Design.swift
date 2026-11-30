//
//  ARSceneView.Coordinator+Design.swift
//  Meigan
//
//  Design Mode coordinator wiring kept in an extension so `ARSceneView.swift`
//  stays under the 500-line cap.
//

import Foundation

extension ARSceneView.Coordinator {
    var isDesignMode: Bool {
        appliedMeasurementModeRaw == ARFooterFeature.design.rawValue
    }
}
