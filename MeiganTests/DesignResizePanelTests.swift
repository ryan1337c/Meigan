//
//  DesignResizePanelTests.swift
//  MeiganTests
//
//  Resizing a selected Design Item from the panel: the edit travels from `DesignModeState`
//  through the coordinator and back, as it does in the app (no AR frame, so placed items only).
//

import Foundation
import SwiftUI
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignResizePanelTests {
    private let posix = Locale(identifier: "en_US_POSIX")

    /// Leg on the floor with a 60 × 60 × 3 cm tabletop whose underside is `gap` above it.
    private func legUnderTabletop(
        legHeight: Double = 0.70,
        gap: Double = 0.003,
        unit: DesignInputUnit = .centimeters
    ) throws -> DesignPanelHarness {
        let harness = DesignPanelHarness(unit: unit, locale: posix)
        let leg = try #require(DesignDimensions(widthMeters: 0.05, depthMeters: 0.05, heightMeters: legHeight))
        let top = try #require(DesignDimensions(widthMeters: 0.6, depthMeters: 0.6, heightMeters: 0.03))
        try harness.place(.box(top), at: SIMD3<Float>(0, Float(legHeight + gap), -1))
        try harness.placeAndSelect(.box(leg), at: SIMD3<Float>(0, 0, -1))
        return harness
    }

    private func height(_ harness: DesignPanelHarness) throws -> Double {
        try #require(harness.selectedShape?.parameterValue(for: .height))
    }

    /// Types a height in the panel's unit one key at a time, as the docked keypad does.
    private func type(_ meters: Double, into harness: DesignPanelHarness) async -> String {
        let unit = harness.state.draft.unit
        let text = unit.formatForInput(meters: meters, locale: posix, maxFractionDigits: unit.inputFractionDigits)
        harness.state.beginEditing(.height)
        for end in text.indices {
            harness.state.draft.heightText = String(text[...end])
            await harness.settle()
        }
        return text
    }

    // MARK: - Reaching contact

    @Test func oversizedStepGrowsTheLegToTheTabletopInsteadOfBeingRejected() async throws {
        let harness = try legUnderTabletop()
        await harness.settle()

        harness.state.draft.step(.height, by: 1, locale: posix) // 70 → 70.5 cm, 2 mm too tall
        await harness.settle()

        #expect(abs(try height(harness) - 0.703) <= 0.0005)
    }

    @Test(arguments: DesignInputUnit.allCases)
    func everyControlReachesContactInEveryUnit(unit: DesignInputUnit) async throws {
        let stepper = try legUnderTabletop(unit: unit)
        await stepper.settle()
        for _ in 0..<3 {
            stepper.state.draft.step(.height, by: 1, locale: posix)
            await stepper.settle()
        }
        #expect(abs(try height(stepper) - 0.703) <= 0.0005)

        let slider = try legUnderTabletop(unit: unit)
        await slider.settle()
        slider.state.draft.setValue(unit.value(fromMeters: 1.2), for: .height, locale: posix)
        await slider.settle()
        #expect(abs(try height(slider) - 0.703) <= 0.0005)

        let keypad = try legUnderTabletop(unit: unit)
        await keypad.settle()
        _ = await type(1.2, into: keypad)
        #expect(abs(try height(keypad) - 0.703) <= 0.0005)
    }

    // MARK: - What the panel shows

    @Test func stepperAndSliderShowTheRealSizeAtOnceAndKeepItExact() async throws {
        let harness = try legUnderTabletop()
        await harness.settle()

        // The same blocked request twice: the panel must return to the real size both times.
        for _ in 0..<2 {
            harness.state.draft.setValue(120, for: .height, locale: posix)
            await harness.settle()
            #expect(harness.state.draft.heightText == "70.3")
            #expect(harness.state.validatedShape(locale: posix) == harness.selectedShape)
            #expect(!harness.state.isEditDimensionsBlocked)
        }

        let exact = try height(harness)
        #expect(exact != 0.703) // stored as found, not as the rounded text
        harness.state.draft.step(.width, by: 1, locale: posix)
        await harness.settle()
        #expect(try height(harness) == exact)
        let width = try #require(harness.selectedShape?.parameterValue(for: .width))
        #expect(abs(width - 0.055) < 1e-9)
    }

    @Test func typedTextIsLeftAloneUntilTheKeypadCloses() async throws {
        let harness = try legUnderTabletop()
        await harness.settle()

        let typed = await type(1.2, into: harness)
        #expect(harness.state.draft.heightText == typed)
        #expect(harness.state.isEditDimensionsBlocked)

        harness.state.endEditing(locale: posix)
        #expect(harness.state.draft.heightText == "70.3")
        await harness.settle()
        #expect(harness.state.validatedShape(locale: posix) == harness.selectedShape)
        #expect(!harness.state.isEditDimensionsBlocked)
    }

    @Test func closingTheKeypadBeforeTheLastKeyIsAppliedStillShowsTheRealSize() async throws {
        let harness = try legUnderTabletop()
        await harness.settle()
        harness.state.beginEditing(.height)
        harness.state.draft.heightText = "120"
        harness.state.endEditing(locale: posix)
        #expect(harness.state.draft.heightText == "120")

        await harness.settle()
        #expect(harness.state.draft.heightText == "70.3")
        #expect(abs(try height(harness) - 0.703) <= 0.0005)
    }

    @Test func closingTheKeypadOnAnEmptyFieldShowsTheRealSize() async throws {
        let harness = try legUnderTabletop()
        await harness.settle()
        harness.state.beginEditing(.height)
        harness.state.draft.heightText = ""
        await harness.settle()
        harness.state.endEditing(locale: posix)
        #expect(harness.state.draft.heightText == "70")
    }

    @Test func aLegAtContactCanBeSteppedDownAgain() async throws {
        let harness = try legUnderTabletop()
        await harness.settle()
        harness.state.draft.setValue(120, for: .height, locale: posix)
        await harness.settle()
        harness.state.draft.step(.height, by: -1, locale: posix)
        await harness.settle()
        #expect(abs(try height(harness) - 0.70) < 1e-9)
    }
}

/// Plays SwiftUI's part around a real coordinator: sends the panel input, then feeds the
/// published status back into `DesignModeState`.
@MainActor
final class DesignPanelHarness {
    private final class StatusBox { var value = DesignSceneStatus() }

    var state: DesignModeState
    let coordinator: ARSceneView.Coordinator
    private let status = StatusBox()
    private let locale: Locale

    init(unit: DesignInputUnit, locale: Locale) {
        self.locale = locale
        state = DesignModeState(initialUnit: unit, isSeeded: true)
        let status = status
        coordinator = ARSceneView.Coordinator(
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
            designSceneStatus: Binding(get: { status.value }, set: { status.value = $0 })
        )
        coordinator.appliedMeasurementModeRaw = ARFooterFeature.design.rawValue
    }

    var selectedShape: DesignShape? {
        let design = coordinator.designCoordinatorState
        return design.selectionController.selectedItemID.flatMap { design.session.item(withID: $0)?.shape }
    }

    @discardableResult
    func place(_ shape: DesignShape, at base: SIMD3<Float>) throws -> DesignItem {
        try #require(coordinator.designCoordinatorState.session.place(
            shape: shape, basePosition: base, yaw: 0, planeNormal: SIMD3<Float>(0, 1, 0)
        ))
    }

    func placeAndSelect(_ shape: DesignShape, at base: SIMD3<Float>) throws {
        let item = try place(shape, at: base)
        coordinator.handleDesignSceneTap(hitItemID: item.id)
    }

    /// Runs render → publish → `onChange` rounds until nothing changes.
    func settle() async {
        let maxRounds = 6
        for _ in 0..<maxRounds {
            let before = state
            coordinator.syncDesignInputFromSwiftUI(state.sceneInput(locale: locale))
            await withCheckedContinuation { continuation in
                DispatchQueue.main.async { continuation.resume() }
            }
            if state.sceneStatus != status.value {
                state.sceneStatus = status.value
                state.syncFromSceneStatus(status.value, locale: locale)
            }
            if state == before { return }
        }
        Issue.record("The panel and coordinator never settled")
    }
}
