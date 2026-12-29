//
//  DesignModeState+AssemblyResize.swift
//  Meigan
//
//  Editing the overall width, depth and height of the selected Design Assembly. The
//  panel sends a request only when the user changes the number, so text that was merely rounded
//  for display is never applied as a size.
//

import Foundation

/// Asks the scene to change one overall dimension of exactly these items to a size, or as close
/// to it as fits.
nonisolated struct DesignAssemblyResizeRequest: Equatable, Sendable {
    let itemIDs: Set<UUID>
    let dimension: DesignAssemblyDimension
    let meters: Double
    /// Applied once per value.
    let token: Int
}

/// The selected assembly's overall size as shown and typed in the panel.
nonisolated struct DesignAssemblyEditor: Equatable, Sendable {
    /// Beyond any assembly the item limit allows, so only the parts' own maximum holds one back.
    static let maxMeters: Double = 1000

    let itemIDs: Set<UUID>
    /// Kept apart from the draft for the next new item. Holds the overall width, depth and height.
    var draft: DesignDimensionDraft
}

nonisolated extension DesignModeState {
    /// A typed size and the real one differ visibly beyond this.
    private static let blockedDifferenceMeters = 0.0001

    /// What the dimension controls show and edit: the selected assembly's overall size, or the
    /// size of the selected or next item. Changing one of an assembly's dimensions asks the scene for it.
    var activeDraft: DesignDimensionDraft {
        get {
            guard var assemblyDraft = assemblyEditor?.draft else { return draft }
            assemblyDraft.switchUnit(to: draft.unit)
            return assemblyDraft
        }
        set {
            guard assemblyEditor != nil else {
                draft = newValue
                return
            }
            let previous = activeDraft
            draft.switchUnit(to: newValue.unit)
            let changed = DesignAssemblyDimension.allCases.filter {
                newValue.state(for: $0.parameterID) != previous.state(for: $0.parameterID)
            }
            guard changed.allSatisfy({ canEdit($0.parameterID) }) else { return }
            assemblyEditor?.draft = newValue
            // Each control edits one field at a time.
            if let dimension = changed.first, let meters = newValue.state(for: dimension.parameterID).meters {
                requestAssemblySize(meters, for: dimension)
            }
        }
    }

    /// Why the selected assembly's size can't be changed along `parameter`; `nil` if it can.
    func assemblyResizeBlock(for parameter: DesignShapeParameterID) -> DesignAssemblyResizeBlock? {
        DesignAssemblyDimension(parameter).flatMap { selectedAssembly?.resizeBlocks[$0] }
    }

    /// An assembly's dimension can be edited only while it is selected and the parts allow it. A
    /// copied assembly being previewed is placed exactly as it was.
    func canEdit(_ parameter: DesignShapeParameterID) -> Bool {
        guard shownAssembly != nil else { return true }
        return selectedAssembly != nil && DesignAssemblyDimension(parameter) != nil && assemblyResizeBlock(for: parameter) == nil
    }

    /// True while the size being typed is one the assembly couldn't reach.
    var isTypedAssemblySizeBlocked: Bool {
        guard let dimension = activeAxis.flatMap({ DesignAssemblyDimension($0) }),
              !isAssemblyResizePending(dimension, in: sceneStatus),
              let real = selectedAssembly?.meters(dimension),
              let typed = assemblyEditor?.draft.state(for: dimension.parameterID).meters
        else { return false }
        return abs(typed - real) > Self.blockedDifferenceMeters
    }

    /// Starts, refreshes or ends editing to match the selection in `status`. A size set in the
    /// scene (a pinch) also replaces a size being typed.
    mutating func syncAssemblyEditor(with status: DesignSceneStatus, wasResizedInScene: Bool, locale: Locale) {
        guard status.selectedAssembly?.itemIDs != assemblyEditor?.itemIDs else {
            if let dimension = activeAxis.flatMap({ DesignAssemblyDimension($0) }),
               status.selectedAssembly?.resizeBlocks[dimension] != nil {
                endEditing(locale: locale)
            }
            showRealAssemblySize(from: status, replacingTypedSize: wasResizedInScene, locale: locale)
            return
        }
        // Whatever was being typed was for the previous selection.
        assemblyEditor = nil
        if isKeypadOpen { endEditing(locale: locale) }
        guard let assembly = status.selectedAssembly else { return }
        assemblyEditor = DesignAssemblyEditor(
            itemIDs: assembly.itemIDs,
            draft: DesignDimensionDraft(unit: draft.unit, shapeKind: .box, maxMetersOverride: DesignAssemblyEditor.maxMeters)
        )
        showRealAssemblySize(from: status, locale: locale)
    }

    /// Shows the assembly's real size, except where the user is typing or a request hasn't been
    /// handled yet.
    mutating func showRealAssemblySize(
        from status: DesignSceneStatus,
        replacingTypedSize: Bool = false,
        locale: Locale
    ) {
        guard var editor = assemblyEditor, let assembly = status.selectedAssembly,
              assembly.itemIDs == editor.itemIDs
        else { return }
        editor.draft.switchUnit(to: draft.unit, locale: locale)
        for dimension in DesignAssemblyDimension.allCases
        where activeAxis != dimension.parameterID || replacingTypedSize {
            guard !isAssemblyResizePending(dimension, in: status) else { continue }
            editor.draft.show(meters: assembly.meters(dimension), for: dimension.parameterID, locale: locale)
        }
        assemblyEditor = editor
    }

    private func isAssemblyResizePending(_ dimension: DesignAssemblyDimension, in status: DesignSceneStatus) -> Bool {
        guard let request = lastAssemblyResize,
              request.dimension == dimension, request.itemIDs == assemblyEditor?.itemIDs
        else { return false }
        return status.handledAssemblyResizeToken != request.token
    }

    private mutating func requestAssemblySize(_ meters: Double, for dimension: DesignAssemblyDimension) {
        guard let assemblyEditor else { return }
        lastAssemblyResize = DesignAssemblyResizeRequest(
            itemIDs: assemblyEditor.itemIDs,
            dimension: dimension,
            meters: meters,
            token: (lastAssemblyResize?.token ?? 0) + 1
        )
    }
}
