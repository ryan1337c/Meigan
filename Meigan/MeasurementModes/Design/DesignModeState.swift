//
//  DesignModeState.swift
//  Meigan
//
//  Session-scoped UI state for Design Mode. Preserves typed dimensions, the selected
//  shape kind, and the in-panel unit across mode switches, independent of later Settings changes.
//

import Foundation
import simd

/// A size the panel asked for that the coordinator has finished applying, in full or up to contact.
nonisolated struct DesignHandledResize: Equatable, Sendable {
    let itemID: UUID
    let requestedShape: DesignShape
    /// Distinguishes a repeat of the same request, so its result is published again.
    let serial: Int
}

/// Coordinator-reported placement and selection status for Design Mode, consumed by SwiftUI chrome.
nonisolated struct DesignSceneStatus: Equatable, Sendable {
    var placedItemCount: Int = 0
    var hasValidSurface: Bool = false
    var isValidPlacement: Bool = true
    /// True while the ghost is hidden after a place so it does not stack on the new item.
    var isPreviewSuppressed: Bool = false
    var selectedItemID: UUID? = nil
    var selectedItemShape: DesignShape? = nil
    var selectedItemDimensions: DesignDimensions? = nil
    var selectedItemRotation: DesignRotationDegrees? = nil
    /// Set only while several connected items are selected; `selectedItemID` is then `nil`.
    var selectedAssembly: DesignAssemblySummary? = nil
    /// True while the size being typed is larger than what fits.
    var editDimensionsBlocked: Bool = false
    var handledResize: DesignHandledResize? = nil
    /// Latest assembly resize request the coordinator has finished applying, in full or up to contact.
    var handledAssemblyResizeToken: Int = 0
    /// The latest copy taken in this Design Session.
    var copiedSelection: DesignCopiedSelection? = nil
    /// Bumped whenever the scene, not the panel, sets the selection's size (a pinch).
    var sceneResizeSerial: Int = 0
    /// Latest angle from the panel that was ignored because the selection was being dragged or
    /// pinched. A change makes the panel show the real angle again.
    var ignoredRotationEditToken: Int = 0
    /// True while the selection's live rotated pose collides (it reverts on release).
    var rotationBlocked: Bool = false
    var dismissKeypadToken: Int = 0
    /// Bumped when a scene tap should collapse the dimensions panel.
    var collapsePanelToken: Int = 0

    var slotsLeft: Int {
        max(0, DesignSession.defaultMaxCount - placedItemCount)
    }

    var resolvedSelectedShape: DesignShape? {
        selectedItemShape ?? selectedItemDimensions.map { .box($0) }
    }
}

/// SwiftUI-to-coordinator input for Design Mode, passed through `ARSceneView` as one value.
nonisolated struct DesignSceneInput: Equatable, Sendable {
    /// The panel's size, or `nil` while it is incomplete.
    var shape: DesignShape?
    /// What + places next. Not used while editing an item.
    var placementTemplate: DesignPlacementTemplate?
    /// Hides only the live ghost preview; placement logic and placed items are unaffected.
    var isPreviewHidden: Bool = false
    var isKeypadOpen: Bool = false
    var isPanelExpanded: Bool = true
    /// Non-nil when SwiftUI's `shape` represents edits to the selected Design Item.
    var editingItemID: UUID? = nil
    /// Latest `DesignSceneStatus.sceneResizeSerial` the panel has shown. While it is behind, `shape`
    /// is an outdated size rather than an edit.
    var shownSceneResizeSerial: Int = 0
    var deleteRequest: DesignDeleteRequest? = nil
    var copySelectedToken: Int = 0
    /// Latest width, depth or height the user asked for the selected assembly.
    var assemblyResize: DesignAssemblyResizeRequest? = nil
    /// Latest Pitch / Yaw / Roll change from the panel; applied once per `token`.
    var rotationEdit: DesignRotationEdit? = nil
    /// Joystick push (`+x` right, `+y` up, inside the unit circle); `nil` when released.
    var joystickDeflection: SIMD2<Float>? = nil
    /// Current side-panel unit (cm / m / in / ft). Shared for the session; not stored per item.
    var unit: DesignInputUnit = .centimeters
}

nonisolated struct DesignModeState: Equatable, Sendable {
    /// Selected shape kind for the next placed item and live preview.
    var selectedShapeKind: DesignShapeKind = .box
    var draft: DesignDimensionDraft
    var isPanelExpanded: Bool = true
    /// Parameter currently being typed into with the docked keypad (`nil` hides the keypad).
    var activeAxis: DesignShapeParameterID?
    /// Parameter shown by the single-parameter compact (iPhone) card.
    var selectedAxis: DesignShapeParameterID = .width
    /// Pitch / Yaw / Roll controls for the selected item.
    var rotation = DesignRotationEditorState()
    /// Current joystick push; `nil` when nobody is touching it.
    var joystickDeflection: SIMD2<Float>?
    /// iPhone card: shows the rotation controls instead of the dimension controls.
    var isShowingRotation: Bool = false
    /// Live scene status published from `ARSceneView.Coordinator`.
    var sceneStatus = DesignSceneStatus()
    /// When true the ghost preview is hidden. Not persisted; reset when leaving Design Mode.
    var isPreviewHidden: Bool = false
    /// ID of the placed Design Item currently loaded into the panel for live editing.
    private(set) var activeEditItemID: UUID? = nil
    /// Latest deletion the user asked for, and confirmed if it was an assembly.
    var deleteRequest: DesignDeleteRequest?
    /// Parts of the assembly the user is being asked about; `nil` hides the prompt.
    var assemblyAwaitingDeletion: Set<UUID>?
    /// The selected assembly's size as shown and typed; `nil` unless an assembly is selected.
    var assemblyEditor: DesignAssemblyEditor?
    var lastAssemblyResize: DesignAssemblyResizeRequest?
    /// Incremented when the user taps Copy for the selection.
    var copySelectedToken: Int = 0
    /// Set while + places copies instead of new items, including while an item is selected meanwhile.
    private(set) var copyMode: DesignCopyMode? = nil
    private var lastHandledCopyID: UUID? = nil
    private var stashedNewItemDraft: DesignDimensionDraft? = nil
    private var stashedDraftsByKind: [DesignShapeKind: DesignDimensionDraft] = [:]
    private var lastHandledDismissKeypadToken: Int = 0
    private var lastHandledCollapsePanelToken: Int = 0
    private var shownSceneResizeSerial: Int = 0
    private var hasSeededInitialUnit: Bool

    init(initialUnit: DesignInputUnit = .centimeters, isSeeded: Bool = false) {
        self.draft = DesignDimensionDraft.populatedWithCatalogDefaults(
            shapeKind: .box,
            unit: initialUnit
        )
        self.hasSeededInitialUnit = isSeeded
    }

    var isEditingSelectedItem: Bool {
        activeEditItemID != nil
    }

    var isEditDimensionsBlocked: Bool {
        (isEditingSelectedItem && sceneStatus.editDimensionsBlocked)
            || (hasSelection && sceneStatus.rotationBlocked)
            || isTypedAssemblySizeBlocked
    }

    /// Placement "Doesn't fit here" while aiming a new item (not while a placed item is selected).
    var showsPlacementFitWarning: Bool {
        guard !hasSelection, !isPreviewHidden, !sceneStatus.isPreviewSuppressed else { return false }
        guard hasRoomToPlace, sceneStatus.hasValidSurface else { return false }
        return canPlace() && !sceneStatus.isValidPlacement
    }

    var showsCompactFitWarning: Bool {
        isEditDimensionsBlocked || showsPlacementFitWarning
    }

    /// True while either keypad (dimensions or rotation) is open.
    var isKeypadOpen: Bool {
        activeAxis != nil || rotation.activeAxis != nil
    }

    /// The rotation joystick needs something to rotate, and gives way to the keypad.
    var showsJoystick: Bool {
        hasSelection && !isKeypadOpen
    }

    /// Parameters the panel shows: those of the active shape or selected item, or an assembly's
    /// overall dimensions.
    var activeParameterSchema: [DesignShapeParameterDescriptor] {
        assemblyEditor?.draft.parameterSchema ?? draft.parameterSchema
    }

    /// The shown parameters that can be typed into, in keypad order.
    var editableParameterSchema: [DesignShapeParameterDescriptor] {
        activeParameterSchema.filter { canEdit($0.id) }
    }

    /// Seeds the panel's starting unit once from Settings (`cm` for Metric, `in` for Imperial).
    /// Subsequent calls are ignored so later Settings changes do not overwrite the Design panel.
    mutating func seedInitialUnitIfNeeded(from measurementUnit: MeasurementUnit, locale: Locale = .current) {
        guard !hasSeededInitialUnit else { return }
        hasSeededInitialUnit = true
        let newUnit = DesignInputUnit.defaultUnit(for: measurementUnit)
        if draft.unit != newUnit {
            draft.switchUnit(to: newUnit, locale: locale)
        }
    }

    func validatedShape(locale: Locale = .current) -> DesignShape? {
        draft.validatedShape(locale: locale)
    }

    func validatedDimensions(locale: Locale = .current) -> DesignDimensions? {
        draft.validatedDimensions(locale: locale)
    }

    func canPlace(locale: Locale = .current) -> Bool {
        placementTemplate(locale: locale) != nil
    }

    func sceneInput(locale: Locale = .current) -> DesignSceneInput {
        DesignSceneInput(
            shape: validatedShape(locale: locale),
            placementTemplate: placementTemplate(locale: locale),
            isPreviewHidden: isPreviewHidden,
            isKeypadOpen: isKeypadOpen,
            isPanelExpanded: isPanelExpanded,
            editingItemID: activeEditItemID,
            shownSceneResizeSerial: shownSceneResizeSerial,
            deleteRequest: deleteRequest,
            copySelectedToken: copySelectedToken,
            assemblyResize: lastAssemblyResize,
            rotationEdit: rotation.lastEdit,
            joystickDeflection: showsJoystick ? joystickDeflection : nil,
            unit: draft.unit
        )
    }

    /// True when the current live preview passes scene and placed-item fit checks.
    var isValidPlacement: Bool {
        sceneStatus.isValidPlacement
    }

    /// Changes the shape for the next placed item without converting any placed items. Ends copying,
    /// even when the choice is the shape that was selected before.
    mutating func selectShapeKind(_ newKind: DesignShapeKind, locale: Locale = .current) {
        guard !hasSelection else { return }
        endCopying(locale: locale)
        guard newKind != selectedShapeKind else { return }
        stashedDraftsByKind[selectedShapeKind] = draft
        selectedShapeKind = newKind

        let currentUnit = draft.unit
        if var restored = stashedDraftsByKind[newKind] {
            if restored.unit != currentUnit {
                restored.switchUnit(to: currentUnit, locale: locale)
            }
            draft = restored
        } else {
            draft = DesignDimensionDraft.populatedWithCatalogDefaults(
                shapeKind: newKind,
                unit: currentUnit,
                locale: locale
            )
        }

        ensureSelectedAxisInSchema()
        endEditing()
    }

    /// Reconciles SwiftUI panel state with coordinator-published selection and keypad signals.
    mutating func syncFromSceneStatus(_ status: DesignSceneStatus, locale: Locale = .current) {
        if status.dismissKeypadToken != lastHandledDismissKeypadToken {
            lastHandledDismissKeypadToken = status.dismissKeypadToken
            endEditing(locale: locale)
        }

        if status.collapsePanelToken != lastHandledCollapsePanelToken {
            lastHandledCollapsePanelToken = status.collapsePanelToken
            if status.collapsePanelToken > 0 {
                setPanelExpanded(false)
            }
        }

        closeDeletionPromptIfOutdated(by: status)
        rotation.sync(itemID: status.selectedItemID, degrees: status.selectedItemRotation)
        let wasResizedInScene = status.sceneResizeSerial != shownSceneResizeSerial
        shownSceneResizeSerial = status.sceneResizeSerial
        // Also closes the keypad when the selection changes: a draft being typed is for the next new item.
        syncAssemblyEditor(with: status, wasResizedInScene: wasResizedInScene, locale: locale)
        if let copied = status.copiedSelection, copied.id != lastHandledCopyID {
            lastHandledCopyID = copied.id
            beginCopying(copied, locale: locale)
        } else if status.copiedSelection == nil {
            // Clear All or a session reset dropped the copy.
            endCopying(locale: locale)
        }
        guard status.selectedItemID != activeEditItemID else {
            if wasResizedInScene, activeEditItemID != nil, let realShape = status.resolvedSelectedShape {
                draft.adopt(realShape, locale: locale)
                return
            }
            showRealSizeOfSelectedItem(from: status, locale: locale)
            return
        }

        if let newID = status.selectedItemID, let shape = status.resolvedSelectedShape {
            if activeEditItemID == nil {
                stashedNewItemDraft = draft
            }
            activeEditItemID = newID
            draft = DesignDimensionDraft.populated(from: shape, unit: draft.unit, locale: locale)
            ensureSelectedAxisInSchema()
            endEditing()
        } else {
            activeEditItemID = nil
            isShowingRotation = false
            if var restored = stashedNewItemDraft {
                if restored.unit != draft.unit {
                    restored.switchUnit(to: draft.unit, locale: locale)
                }
                draft = restored
                stashedNewItemDraft = nil
            }
            ensureSelectedAxisInSchema()
            endEditing()
        }
    }

    // MARK: - Copying

    /// Makes the copy the live preview, setting aside the size the user had for new items.
    private mutating func beginCopying(_ copied: DesignCopiedSelection, locale: Locale) {
        let unit = draft.unit
        var newItemDraft = copyMode?.newItemDraft ?? stashedNewItemDraft ?? draft
        copyMode = DesignCopyMode(
            newItemDraft: newItemDraft,
            copied: copied
        )
        stashedNewItemDraft = nil
        activeEditItemID = nil
        isShowingRotation = false
        isPreviewHidden = false
        if copied.assembly == nil, let part = copied.template.parts.first {
            draft = DesignDimensionDraft.populated(from: part.shape, unit: unit, locale: locale)
        } else {
            // A copied assembly's size can't be edited, so the draft only carries the unit.
            newItemDraft.switchUnit(to: unit, locale: locale)
            draft = newItemDraft
        }
        ensureSelectedAxisInSchema()
        endEditing(locale: locale)
    }

    /// Goes back to placing new items at the size the user had before copying.
    mutating func endCopying(locale: Locale = .current) {
        guard var newItemDraft = copyMode?.newItemDraft else { return }
        copyMode = nil
        guard !isEditingSelectedItem else {
            stashedNewItemDraft = newItemDraft
            return
        }
        newItemDraft.switchUnit(to: draft.unit, locale: locale)
        draft = newItemDraft
        ensureSelectedAxisInSchema()
        endEditing(locale: locale)
    }

    // MARK: - Keypad focus

    mutating func beginEditing(_ axis: DesignShapeParameterID, locale: Locale = .current) {
        guard canEdit(axis) else { return }
        rotation.endTyping()
        activeAxis = axis
        selectedAxis = axis
        // A field left with a size the assembly couldn't reach goes back to the real one.
        showRealAssemblySize(from: sceneStatus, locale: locale)
    }

    mutating func beginEditing(_ axis: DesignRotationAxis) {
        activeAxis = nil
        rotation.beginTyping(axis)
    }

    /// Closes whichever keypad is open; a typed rotation is released (it may revert if it collides)
    /// and a typed size gives way to the item's real one.
    mutating func endEditing(locale: Locale = .current) {
        activeAxis = nil
        rotation.endTyping()
        showRealSizeOfSelectedItem(from: sceneStatus, locale: locale)
        showRealAssemblySize(from: sceneStatus, locale: locale)
    }

    /// Replaces a request that stopped at contact with the size the item really has. Text being
    /// typed, and requests the coordinator has not handled yet, are left alone.
    private mutating func showRealSizeOfSelectedItem(from status: DesignSceneStatus, locale: Locale) {
        guard activeAxis == nil,
              let itemID = activeEditItemID, status.selectedItemID == itemID,
              let realShape = status.resolvedSelectedShape
        else { return }
        if let requested = validatedShape(locale: locale) {
            guard let handled = status.handledResize,
                  handled.itemID == itemID, handled.requestedShape == requested
            else { return }
        }
        draft.adopt(realShape, locale: locale)
    }

    mutating func focusNext() {
        guard let current = activeAxis else { return }
        let ids = editableParameterSchema.map(\.id)
        guard let index = ids.firstIndex(of: current), index + 1 < ids.count else { return }
        beginEditing(ids[index + 1])
    }

    mutating func focusPrevious() {
        guard let current = activeAxis else { return }
        let ids = editableParameterSchema.map(\.id)
        guard let index = ids.firstIndex(of: current), index > 0 else { return }
        beginEditing(ids[index - 1])
    }

    /// Collapsing the panel also dismisses the keypad.
    mutating func setPanelExpanded(_ expanded: Bool) {
        isPanelExpanded = expanded
        if !expanded { endEditing() }
    }

    private mutating func ensureSelectedAxisInSchema() {
        let ids = draft.parameterSchema.map(\.id)
        if !ids.contains(selectedAxis), let first = ids.first {
            selectedAxis = first
        }
    }
}
