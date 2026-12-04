import Foundation
import Testing
import simd
@testable import Meigan

struct DesignDimensionTests {
    private let usLocale = Locale(identifier: "en_US_POSIX")
    private let euLocale = Locale(identifier: "de_DE")

    // MARK: - Unit defaults & conversion

    @Test func defaultInputUnitMatchesSettingsMeasurementUnit() {
        #expect(DesignInputUnit.defaultUnit(for: .metric) == .centimeters)
        #expect(DesignInputUnit.defaultUnit(for: .imperial) == .inches)
    }

    @Test func parsesCentimetersMetersInchesAndFeetIntoMeters() {
        #expect(DesignDimensions.parseAxis("120", unit: .centimeters, locale: usLocale) == .valid(meters: 1.2))
        #expect(DesignDimensions.parseAxis("1.5", unit: .meters, locale: usLocale) == .valid(meters: 1.5))
        #expect(DesignDimensions.parseAxis("10", unit: .inches, locale: usLocale) == .valid(meters: 0.254))
        #expect(DesignDimensions.parseAxis("2", unit: .feet, locale: usLocale) == .valid(meters: 0.6096))
    }

    @Test func trimsWhitespaceAndAcceptsLocaleDecimalSeparator() {
        #expect(DesignDimensions.parseAxis("  75.5  ", unit: .centimeters, locale: usLocale) == .valid(meters: 0.755))
        #expect(DesignDimensions.parseAxis("12,5", unit: .centimeters, locale: euLocale) == .valid(meters: 0.125))
        #expect(DesignDimensions.parseAxis("12.5", unit: .centimeters, locale: euLocale) == .valid(meters: 0.125))
    }

    // MARK: - Bounds & invalid input

    @Test func acceptsExactMinAndMaxBoundaries() {
        #expect(DesignDimensions.parseAxis("1", unit: .centimeters, locale: usLocale) == .valid(meters: 0.01))
        #expect(DesignDimensions.parseAxis("1000", unit: .centimeters, locale: usLocale) == .valid(meters: 10.0))
        #expect(DesignDimensions.parseAxis("0.01", unit: .meters, locale: usLocale) == .valid(meters: 0.01))
        #expect(DesignDimensions.parseAxis("10", unit: .meters, locale: usLocale) == .valid(meters: 10.0))
    }

    @Test func rejectsOutOfRangeNonPositiveAndMalformedValues() {
        #expect(DesignDimensions.parseAxis("", unit: .centimeters, locale: usLocale) == .empty)
        #expect(DesignDimensions.parseAxis("   ", unit: .centimeters, locale: usLocale) == .empty)

        #expect(DesignDimensions.parseAxis("0", unit: .centimeters, locale: usLocale) == .invalid(.nonPositive))
        #expect(DesignDimensions.parseAxis("-5", unit: .centimeters, locale: usLocale) == .invalid(.nonPositive))

        #expect(
            DesignDimensions.parseAxis("0.5", unit: .centimeters, locale: usLocale)
                == .invalid(.belowMinimum(minMeters: DesignDimensions.minMeters))
        )
        #expect(
            DesignDimensions.parseAxis("1001", unit: .centimeters, locale: usLocale)
                == .invalid(.aboveMaximum(maxMeters: DesignDimensions.maxMeters))
        )
        #expect(
            DesignDimensions.parseAxis("33", unit: .feet, locale: usLocale)
                == .invalid(.aboveMaximum(maxMeters: DesignDimensions.maxMeters))
        )

        #expect(DesignDimensions.parseAxis("abc", unit: .centimeters, locale: usLocale) == .invalid(.invalidNumber))
        #expect(DesignDimensions.parseAxis("1,200.5", unit: .centimeters, locale: usLocale) == .invalid(.invalidNumber))
        #expect(DesignDimensions.parseAxis("1e2", unit: .centimeters, locale: usLocale) == .invalid(.invalidNumber))
    }

    @Test func multipleDecimalPointsAreADistinctError() {
        #expect(
            DesignDimensions.parseAxis("2.......0", unit: .centimeters, locale: usLocale)
                == .invalid(.multipleDecimalPoints)
        )
        #expect(
            DesignDimensions.parseAxis("1.2.3", unit: .centimeters, locale: usLocale)
                == .invalid(.multipleDecimalPoints)
        )
        #expect(
            DesignDimensions.parseAxis("12,5,0", unit: .centimeters, locale: euLocale)
                == .invalid(.multipleDecimalPoints)
        )
    }

    @Test func validationErrorMessagesDescribeTheFailureInTheActiveUnit() {
        #expect(
            DesignDimensionValidationError.multipleDecimalPoints.message(unit: .centimeters, locale: usLocale)
                == "Only one decimal point allowed"
        )
        #expect(
            DesignDimensionValidationError.nonPositive.message(unit: .centimeters, locale: usLocale)
                == "Must be greater than 0"
        )
        #expect(
            DesignDimensionValidationError.invalidNumber.message(unit: .centimeters, locale: usLocale)
                == "Enter a valid number"
        )
        #expect(
            DesignDimensionValidationError.belowMinimum(minMeters: DesignDimensions.minMeters)
                .message(unit: .centimeters, locale: usLocale)
                == "Minimum 1 cm"
        )
        #expect(
            DesignDimensionValidationError.aboveMaximum(maxMeters: DesignDimensions.maxMeters)
                .message(unit: .meters, locale: usLocale)
                == "Maximum 10 m"
        )
        #expect(
            DesignDimensionValidationError.aboveMaximum(maxMeters: DesignDimensions.maxMeters)
                .message(unit: .inches, locale: usLocale)
                == "Maximum 393.7 in"
        )
    }

    @Test func designDimensionsMapsWidthDepthHeightToRealityKitAxes() throws {
        let dims = try #require(DesignDimensions(widthMeters: 0.8, depthMeters: 0.6, heightMeters: 0.75))
        #expect(dims.simdExtent == SIMD3<Float>(0.8, 0.75, 0.6))

        #expect(DesignDimensions(widthMeters: 0.005, depthMeters: 1, heightMeters: 1) == nil)
        #expect(DesignDimensions(widthMeters: 1, depthMeters: 10.1, heightMeters: 1) == nil)
        #expect(DesignDimensions(widthMeters: .nan, depthMeters: 1, heightMeters: 1) == nil)
    }

    // MARK: - Draft validation & unit switching

    @Test func draftRequiresAllThreeValidAxesBeforeEnablingPlacement() {
        var draft = DesignDimensionDraft(unit: .centimeters, widthText: "80", depthText: "60", heightText: "")
        #expect(draft.validatedDimensions(locale: usLocale) == nil)
        #expect(draft.compactSummary(locale: usLocale) == nil)

        draft.heightText = "0"
        #expect(draft.validatedDimensions(locale: usLocale) == nil)

        draft.heightText = "75"
        let dims = draft.validatedDimensions(locale: usLocale)
        #expect(dims == DesignDimensions(widthMeters: 0.8, depthMeters: 0.6, heightMeters: 0.75))
        #expect(draft.compactSummary(locale: usLocale) == "80 × 60 × 75 cm")
    }

    @Test func typingLargeValuesNeverFlipsActiveUnit() {
        let draft = DesignDimensionDraft(unit: .centimeters, widthText: "250", depthText: "150", heightText: "100")
        #expect(draft.unit == .centimeters)
        #expect(draft.widthText == "250")
        #expect(draft.validatedDimensions(locale: usLocale) == DesignDimensions(widthMeters: 2.5, depthMeters: 1.5, heightMeters: 1.0))
    }

    @Test func explicitUnitSwitchConvertsValidAxesAndClearsBlankOrInvalidAxes() {
        var draft = DesignDimensionDraft(unit: .centimeters, widthText: "120", depthText: "abc", heightText: "")
        draft.switchUnit(to: .meters, locale: usLocale)

        #expect(draft.unit == .meters)
        #expect(draft.widthText == "1.2")
        #expect(draft.depthText == "")
        #expect(draft.heightText == "")

        var imperial = DesignDimensionDraft(unit: .inches, widthText: "36", depthText: "18", heightText: "12")
        imperial.switchUnit(to: .feet, locale: usLocale)
        #expect(imperial.unit == .feet)
        #expect(imperial.widthText == "3")
        #expect(imperial.depthText == "1.5")
        #expect(imperial.heightText == "1")
    }

    @Test func switchingFromFeetToInchesRoundsToOneDecimalAndTrimsTrailingZeros() {
        var draft = DesignDimensionDraft(unit: .feet, widthText: "2.5", depthText: "1", heightText: "0.5")
        draft.switchUnit(to: .inches, locale: usLocale)

        #expect(draft.widthText == "30")
        #expect(draft.depthText == "12")
        #expect(draft.heightText == "6")
    }

    @Test func boundaryValuesStayValidAndDoNotDriftAcrossUnitSwitches() {
        var draft = DesignDimensionDraft(unit: .centimeters, widthText: "1", depthText: "100", heightText: "1000")
        let original = draft.validatedDimensions(locale: usLocale)
        #expect(original == DesignDimensions(widthMeters: 0.01, depthMeters: 1.0, heightMeters: 10.0))

        draft.switchUnit(to: .feet, locale: usLocale)
        #expect(draft.validatedDimensions(locale: usLocale) == original)

        draft.switchUnit(to: .inches, locale: usLocale)
        #expect(draft.validatedDimensions(locale: usLocale) == original)

        draft.switchUnit(to: .centimeters, locale: usLocale)
        #expect(draft.widthText == "1")
        #expect(draft.depthText == "100")
        #expect(draft.heightText == "1000")
        #expect(draft.validatedDimensions(locale: usLocale) == original)

        // Editing an axis after a switch replaces the stored metres with the newly typed value.
        draft.depthText = "50"
        #expect(draft.state(for: .depth, locale: usLocale) == .valid(meters: 0.5))
    }

    // MARK: - DesignModeState independence from later Settings changes

    @Test func designModeStateSeedsOnceAndIgnoresSubsequentSettingsChanges() {
        var state = DesignModeState()
        state.seedInitialUnitIfNeeded(from: .imperial)
        #expect(state.draft.unit == .inches)

        state.draft.switchUnit(to: .meters, locale: usLocale)
        state.seedInitialUnitIfNeeded(from: .metric)
        #expect(state.draft.unit == .meters)
    }

    @Test func designModeStateCanPlaceReflectsValidatedDraft() {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        #expect(state.canPlace(locale: usLocale))

        state.draft.widthText = ""
        #expect(!state.canPlace(locale: usLocale))

        state.draft.widthText = "50"
        state.draft.depthText = "40"
        state.draft.heightText = "30"
        #expect(state.canPlace(locale: usLocale))
    }
}
