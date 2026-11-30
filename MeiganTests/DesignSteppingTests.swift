import Foundation
import SwiftUI
import Testing
@testable import Meigan

struct DesignSteppingTests {
    private let usLocale = Locale(identifier: "en_US_POSIX")

    // MARK: - Stepper

    @Test func steppingAnEmptyAxisStartsAtTheUnitMinimum() {
        var cm = DesignDimensionDraft(unit: .centimeters)
        cm.step(.width, by: 1, locale: usLocale)
        #expect(cm.widthText == "1")

        var inches = DesignDimensionDraft(unit: .inches)
        inches.step(.height, by: -1, locale: usLocale)
        #expect(inches.heightText == "0.5")
    }

    @Test func steppingSnapsToTheStepGrid() {
        var draft = DesignDimensionDraft(unit: .centimeters, widthText: "8.3", depthText: "8.5", heightText: "8.5")
        draft.step(.width, by: 1, locale: usLocale)
        draft.step(.depth, by: 1, locale: usLocale)
        draft.step(.height, by: -1, locale: usLocale)
        #expect(draft.widthText == "8.5")
        #expect(draft.depthText == "9")
        #expect(draft.heightText == "8")

        var down = DesignDimensionDraft(unit: .centimeters, widthText: "8.3")
        down.step(.width, by: -1, locale: usLocale)
        #expect(down.widthText == "8")
    }

    @Test func steppingIsStableAgainstFloatingPointNoise() {
        var draft = DesignDimensionDraft(unit: .meters, widthText: "0.15")
        draft.step(.width, by: 1, locale: usLocale)
        #expect(draft.widthText == "0.16")
    }

    @Test func steppingClampsToTheValidRange() {
        var draft = DesignDimensionDraft(unit: .centimeters, widthText: "1000", depthText: "1")
        draft.step(.width, by: 1, locale: usLocale)
        draft.step(.depth, by: -1, locale: usLocale)
        #expect(draft.widthText == "1000")
        #expect(draft.depthText == "1")

        var inches = DesignDimensionDraft(unit: .inches, widthText: "393.5")
        inches.step(.width, by: 1, locale: usLocale)
        #expect(inches.widthText == "393.5")
    }

    // MARK: - Slider / direct values

    @Test func setValueClampsAndUsesTheUnitInputPrecision() {
        var draft = DesignDimensionDraft(unit: .meters)
        draft.setValue(2.3456, for: .width, locale: usLocale)
        #expect(draft.widthText == "2.346")

        draft.switchUnit(to: .centimeters, locale: usLocale)
        draft.setValue(12.34, for: .depth, locale: usLocale)
        draft.setValue(5000, for: .height, locale: usLocale)
        #expect(draft.depthText == "12.3")
        #expect(draft.heightText == "1000")
    }

    @Test func steppableRangeBoundsAlwaysParseAsValidDimensions() {
        for unit in DesignInputUnit.allCases {
            let range = unit.steppableRange
            for bound in [range.lowerBound, range.upperBound, unit.sliderRange.upperBound] {
                let text = unit.formatForInput(
                    meters: unit.meters(from: bound),
                    locale: usLocale,
                    maxFractionDigits: unit.inputFractionDigits
                )
                #expect(DesignDimensions.parseAxis(text, unit: unit, locale: usLocale).meters != nil, "\(unit) \(text)")
            }
            #expect(unit.sliderRange.lowerBound == range.lowerBound)
            #expect(unit.sliderRange.upperBound <= range.upperBound)
        }
    }

    // MARK: - Keypad focus

    @Test func keypadFocusMovesBetweenAxesAndCollapsingEndsEditing() {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        #expect(state.activeAxis == nil)

        state.beginEditing(.width)
        state.focusNext()
        #expect(state.activeAxis == .depth)
        #expect(state.selectedAxis == .depth)

        state.focusNext()
        state.focusNext()
        #expect(state.activeAxis == .height)

        state.focusPrevious()
        #expect(state.activeAxis == .depth)

        state.setPanelExpanded(false)
        #expect(state.activeAxis == nil)
        #expect(!state.isPanelExpanded)
        #expect(state.selectedAxis == .depth)
    }

    // MARK: - Layout

    @Test func panelLayoutFollowsSizeClasses() {
        #expect(DesignPanelLayout.resolve(horizontal: .regular, vertical: .regular) == .regular)
        #expect(DesignPanelLayout.resolve(horizontal: .compact, vertical: .regular) == .compactPortrait)
        #expect(DesignPanelLayout.resolve(horizontal: .compact, vertical: .compact) == .compactLandscape)
        #expect(DesignPanelLayout.resolve(horizontal: .regular, vertical: .compact) == .compactLandscape)
    }
}
