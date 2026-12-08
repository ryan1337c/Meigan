import Foundation
import Testing
@testable import Meigan

@MainActor
struct DesignSelectionTests {
    private let posix = Locale(identifier: "en_US_POSIX")

    private func dims(_ w: Double, _ d: Double, _ h: Double) throws -> DesignDimensions {
        try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))
    }

    @Test func tapControllerSelectsSwitchesDismissesKeypadAndDeselects() {
        let controller = DesignSelectionController()
        let firstID = UUID()
        let secondID = UUID()

        // Tap empty space while unselected -> no-op
        #expect(controller.resolveTap(hitItemID: nil, isKeypadOpen: false) == .none)
        #expect(controller.selectedItemID == nil)

        // Tap first item -> selects it
        #expect(controller.resolveTap(hitItemID: firstID, isKeypadOpen: false) == .select(firstID))
        #expect(controller.selectedItemID == firstID)

        // Tap same item again -> no-op
        #expect(controller.resolveTap(hitItemID: firstID, isKeypadOpen: false) == .none)
        #expect(controller.selectedItemID == firstID)

        // Tap empty space while keypad is open -> dismisses keypad, keeps selection
        #expect(controller.resolveTap(hitItemID: nil, isKeypadOpen: true) == .dismissKeypad)
        #expect(controller.selectedItemID == firstID)

        // Tap second item -> switches selection directly
        #expect(controller.resolveTap(hitItemID: secondID, isKeypadOpen: true) == .select(secondID))
        #expect(controller.selectedItemID == secondID)

        // Tap empty space with keypad closed -> deselects
        #expect(controller.resolveTap(hitItemID: nil, isKeypadOpen: false) == .deselect)
        #expect(controller.selectedItemID == nil)
    }

    @Test func selectingItemStashesNewItemDraftAndRestoresConvertedToActiveUnit() throws {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        state.draft.widthText = "100"
        state.draft.depthText = "50"
        state.draft.heightText = "75"
        state.isPanelExpanded = false
        state.isPreviewHidden = true

        let itemID = UUID()
        let itemDims = try dims(0.8, 0.4, 0.6)

        // Select item -> loads item dims in cm, preserves collapsed panel & isPreviewHidden
        let selectedStatus = DesignSceneStatus(
            placedItemCount: 1,
            hasValidSurface: true,
            isValidPlacement: true,
            selectedItemID: itemID,
            selectedItemDimensions: itemDims
        )
        state.sceneStatus = selectedStatus
        state.syncFromSceneStatus(selectedStatus, locale: posix)

        #expect(state.isEditingSelectedItem)
        #expect(state.activeEditItemID == itemID)
        #expect(state.draft.unit == .centimeters)
        #expect(state.draft.validatedDimensions(locale: posix) == itemDims)
        #expect(!state.isPanelExpanded)
        #expect(state.isPreviewHidden)

        // User switches unit to metres while editing selected item
        state.draft.switchUnit(to: .meters, locale: posix)
        #expect(state.draft.unit == .meters)

        // Deselect -> restores stashed new-item draft converted to metres, keeps isPreviewHidden
        let clearedStatus = DesignSceneStatus(
            placedItemCount: 1,
            hasValidSurface: true,
            isValidPlacement: true,
            selectedItemID: nil,
            selectedItemDimensions: nil
        )
        state.sceneStatus = clearedStatus
        state.syncFromSceneStatus(clearedStatus, locale: posix)

        #expect(!state.isEditingSelectedItem)
        #expect(state.draft.unit == .meters)
        let restored = try #require(state.validatedDimensions(locale: posix))
        #expect(abs(restored.widthMeters - 1.0) < 1e-6)
        #expect(abs(restored.depthMeters - 0.5) < 1e-6)
        #expect(abs(restored.heightMeters - 0.75) < 1e-6)
        #expect(state.isPreviewHidden)
    }

    @Test func switchingSelectedItemPreservesOriginalNewItemDraft() throws {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        state.draft.widthText = "120"
        state.draft.depthText = "60"
        state.draft.heightText = "80"

        let firstID = UUID()
        let secondID = UUID()
        let firstDims = try dims(0.5, 0.5, 0.5)
        let secondDims = try dims(0.9, 0.3, 0.4)

        let firstStatus = DesignSceneStatus(
            placedItemCount: 2,
            selectedItemID: firstID,
            selectedItemDimensions: firstDims
        )
        state.syncFromSceneStatus(firstStatus, locale: posix)
        #expect(state.draft.validatedDimensions(locale: posix) == firstDims)

        let secondStatus = DesignSceneStatus(
            placedItemCount: 2,
            selectedItemID: secondID,
            selectedItemDimensions: secondDims
        )
        state.syncFromSceneStatus(secondStatus, locale: posix)
        #expect(state.activeEditItemID == secondID)
        #expect(state.draft.validatedDimensions(locale: posix) == secondDims)

        let clearedStatus = DesignSceneStatus(placedItemCount: 2, selectedItemID: nil, selectedItemDimensions: nil)
        state.syncFromSceneStatus(clearedStatus, locale: posix)
        let restored = try #require(state.validatedDimensions(locale: posix))
        #expect(abs(restored.widthMeters - 1.2) < 1e-6)
        #expect(abs(restored.depthMeters - 0.6) < 1e-6)
        #expect(abs(restored.heightMeters - 0.8) < 1e-6)
    }

    @Test func dismissKeypadTokenEndsEditingWithoutDeselectingItem() throws {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        let itemID = UUID()
        let itemDims = try dims(0.5, 0.5, 0.5)

        let selectedStatus = DesignSceneStatus(
            placedItemCount: 1,
            selectedItemID: itemID,
            selectedItemDimensions: itemDims,
            dismissKeypadToken: 0
        )
        state.syncFromSceneStatus(selectedStatus, locale: posix)
        state.beginEditing(.width)
        #expect(state.activeAxis == .width)

        let dismissStatus = DesignSceneStatus(
            placedItemCount: 1,
            selectedItemID: itemID,
            selectedItemDimensions: itemDims,
            dismissKeypadToken: 1
        )
        state.syncFromSceneStatus(dismissStatus, locale: posix)
        #expect(state.activeAxis == nil)
        #expect(state.activeEditItemID == itemID)
    }

    @Test func emptyTapCollapsesAnExpandedPanelAndDeselectsWhenKeypadIsClosed() {
        let controller = DesignSelectionController()
        let itemID = UUID()

        #expect(controller.resolveTap(hitItemID: nil, isKeypadOpen: false, isPanelExpanded: false) == .none)
        #expect(controller.resolveTap(hitItemID: nil, isKeypadOpen: false, isPanelExpanded: true) == .collapsePanel)

        #expect(controller.resolveTap(hitItemID: itemID, isKeypadOpen: false, isPanelExpanded: true) == .select(itemID))
        #expect(controller.resolveTap(hitItemID: nil, isKeypadOpen: true, isPanelExpanded: true) == .dismissKeypad)
        #expect(controller.selectedItemID == itemID)
        #expect(controller.resolveTap(hitItemID: nil, isKeypadOpen: false, isPanelExpanded: true) == .deselect)
        #expect(controller.selectedItemID == nil)
    }

    @Test func collapsePanelTokenMinimizesThePanelAndClosesTheKeypad() throws {
        var state = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        state.beginEditing(.width)
        #expect(state.isPanelExpanded)
        #expect(state.activeAxis == .width)

        let collapse = DesignSceneStatus(collapsePanelToken: 1)
        state.syncFromSceneStatus(collapse, locale: posix)
        #expect(!state.isPanelExpanded)
        #expect(state.activeAxis == nil)

        state.setPanelExpanded(true)
        state.syncFromSceneStatus(collapse, locale: posix)
        #expect(state.isPanelExpanded)
    }
}
