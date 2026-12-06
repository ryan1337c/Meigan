//
//  DesignSelectedLabelTests.swift
//  MeiganTests
//
//  Design-only dimension-label scale. Deletable if the constants move.
//  Does not touch the shared Ruler/Flatten `MeasurementLabelStyle` scaler.
//

import Foundation
import Testing
import simd
@testable import Meigan

struct DesignSelectedLabelTests {
    private let ref = DesignLabelStyle.referenceCameraDistanceMeters

    /// On-screen size relative to the old shared label at 0.65 m (scale 1).
    private func screenSize(_ distance: Float) -> Float {
        DesignLabelStyle.uniformScale(distanceMeters: distance) * ref / distance
    }

    @Test func sharedRulerScaleConstantsAreUnchanged() {
        #expect(MeasurementLabelStyle.labelReferenceCameraDistanceMeters == 0.65)
        #expect(MeasurementLabelStyle.labelDistanceScaleMin == 0.3)
        #expect(MeasurementLabelStyle.labelDistanceScaleMax == 12.0)
    }

    @Test func atArmLengthLabelsAreSmallerThanTheOldSharedSize() {
        let scale = DesignLabelStyle.uniformScale(distanceMeters: ref)
        #expect(abs(scale - DesignLabelStyle.nearScale) < 1e-5)
        #expect(scale < 1.0)
        #expect(scale > 0.4)
    }

    @Test func labelsShrinkAsTheCameraMovesAwayThenFloor() {
        let near = screenSize(ref)
        let mid = screenSize(1.4)
        let far = screenSize(3.0)
        let farther = screenSize(6.0)
        #expect(mid < near - 0.05)
        #expect(far < mid + 1e-4)
        #expect(abs(far - DesignLabelStyle.minimumScale) < 1e-4)
        #expect(abs(farther - far) < 1e-4)
        #expect(far + 0.05 < 1.0)
    }

    @Test func closeUpScreenSizeDoesNotExceedTheNearCap() {
        let close = screenSize(0.25)
        let atRef = screenSize(ref)
        #expect(abs(close - DesignLabelStyle.nearScale) < 1e-4)
        #expect(abs(close - atRef) < 1e-4)
    }

    @Test func scaleDependsOnlyOnDistance() {
        let a = DesignLabelStyle.uniformScale(
            cameraWorld: .zero,
            labelWorldPosition: SIMD3<Float>(0, 0, 2)
        )
        let b = DesignLabelStyle.uniformScale(distanceMeters: 2)
        #expect(abs(a - b) < 1e-6)
    }

    // MARK: - Panel unit

    @Test func meshLabelsUseTheChosenPanelUnitWithoutAutoSwitching() {
        // Settings metric would show 0.30 m as "30.0 cm"; the panel's meters stays in metres.
        #expect(DesignInputUnit.centimeters.formatForMesh3D(meters: 0.30) == "30.0 cm")
        #expect(DesignInputUnit.meters.formatForMesh3D(meters: 0.30) == "0.30 m")
        #expect(DesignInputUnit.meters.formatForMesh3D(meters: 1.5) == "1.50 m")
        #expect(DesignInputUnit.inches.formatForMesh3D(meters: 0.254) == "10.0 in")
        #expect(DesignInputUnit.feet.formatForMesh3D(meters: 0.3048) == "1.00 ft")
    }

    @Test func settingsMeshFormatIsUnchanged() {
        #expect(MeasurementUnit.formatDistanceForMesh3D(meters: 0.30, unit: .metric) == "30.0 cm")
        #expect(MeasurementUnit.formatDistanceForMesh3D(meters: 1.5, unit: .metric) == "1.50 m")
        #expect(MeasurementUnit.formatDistanceForMesh3D(meters: 0.254, unit: .imperial) == "10.0 in")
    }

    @Test func sceneInputCarriesTheCurrentPanelUnit() {
        var state = DesignModeState()
        #expect(state.sceneInput().unit == .centimeters)
        state.draft.switchUnit(to: .feet)
        #expect(state.sceneInput().unit == .feet)
        state.draft.switchUnit(to: .meters)
        #expect(state.sceneInput().unit == .meters)
    }
}
