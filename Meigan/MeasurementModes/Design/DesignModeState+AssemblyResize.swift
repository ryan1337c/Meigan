//
//  DesignModeState+AssemblyResize.swift
//  Meigan
//
//  Editing the overall height of the selected Design Assembly. The panel sends a request only
//  when the user changes the number, so text that was merely rounded for display is never
//  applied as a size.
//

import Foundation

/// Asks the scene to give exactly these items an overall height, or as close to it as fits.
nonisolated struct DesignAssemblyResizeRequest: Equatable, Sendable {
    let itemIDs: Set<UUID>
    let dimension: DesignAssemblyDimension
    let meters: Double
    /// Applied once per value.
    let token: Int
}

/// The selected assembly's overall size as shown and typed in the panel.
nonisolated struct DesignAssemblyEditor: Equatable, Sendable {
    let itemIDs: Set<UUID>
    /// Kept apart from the draft for the next new item. Holds the overall width, depth and height.
    var draft: DesignDimensionDraft
}

nonisolated extension DesignModeState {
    /// A typed height and the real one differ visibly beyond this.
    private static let blockedDifferenceMeters = 0.0001

    /// What the dimension controls show and edit: the selected assembly's overall size, or the
    /// size of the selected or next item. Changing an assembly's height asks the scene for it.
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
            let previousHeight = activeDraft.state(for: .height).meters
            draft.switchUnit(to: newValue.unit)
            guard canEdit(.height) else { return }
            assemblyEditor?.draft = newValue
            if let height = newValue.state(for: .height).meters, height != previousHeight {
                requestAssemblyHeight(height)
            }
        }
    }

    /// Why the selected assembly's height can't be changed; `nil` if it can.
    var assemblyHeightBlock: DesignAssemblyResizeBlock? { selectedAssembly?.resizeBlocks[.height] }

    /// Only a selected assembly's height can be edited, and only when the parts allow it. A copied
    /// assembly being previewed is placed exactly as it was.
    func canEdit(_ parameter: DesignShapeParameterID) -> Bool {
        guard shownAssembly != nil else { return true }
        return selectedAssembly != nil && parameter == .height && assemblyHeightBlock == nil
    }

    /// True while the height being typed is one the assembly couldn't reach.
    var isTypedAssemblyHeightBlocked: Bool {
        guard activeAxis == .height, !isAssemblyResizePending(in: sceneStatus),
              let real = selectedAssembly?.heightMeters,
              let typed = assemblyEditor?.draft.state(for: .height).meters
        else { return false }
        return abs(typed - real) > Self.blockedDifferenceMeters
    }

    /// Starts, refreshes or ends editing to match the selection in `status`. A size set in the
    /// scene (a pinch) also replaces a height being typed.
    mutating func syncAssemblyEditor(with status: DesignSceneStatus, wasResizedInScene: Bool, locale: Locale) {
        guard status.selectedAssembly?.itemIDs != assemblyEditor?.itemIDs else {
            if status.selectedAssembly?.resizeBlocks[.height] != nil, activeAxis != nil { endEditing(locale: locale) }
            showRealAssemblySize(from: status, replacingTypedHeight: wasResizedInScene, locale: locale)
            return
        }
        // Whatever was being typed was for the previous selection.
        assemblyEditor = nil
        if isKeypadOpen { endEditing(locale: locale) }
        guard let assembly = status.selectedAssembly else { return }
        assemblyEditor = DesignAssemblyEditor(
            itemIDs: assembly.itemIDs,
            draft: DesignDimensionDraft(unit: draft.unit, shapeKind: .box)
        )
        showRealAssemblySize(from: status, locale: locale)
    }

    /// Shows the assembly's real size, except where the user is typing or a request hasn't been
    /// handled yet.
    mutating func showRealAssemblySize(
        from status: DesignSceneStatus,
        replacingTypedHeight: Bool = false,
        locale: Locale
    ) {
        guard var editor = assemblyEditor, let assembly = status.selectedAssembly,
              assembly.itemIDs == editor.itemIDs
        else { return }
        editor.draft.switchUnit(to: draft.unit, locale: locale)
        editor.draft.show(meters: assembly.widthMeters, for: .width, locale: locale)
        editor.draft.show(meters: assembly.depthMeters, for: .depth, locale: locale)
        if activeAxis != .height || replacingTypedHeight, !isAssemblyResizePending(in: status) {
            editor.draft.show(meters: assembly.heightMeters, for: .height, locale: locale)
        }
        assemblyEditor = editor
    }

    private func isAssemblyResizePending(in status: DesignSceneStatus) -> Bool {
        guard let request = lastAssemblyResize, request.itemIDs == assemblyEditor?.itemIDs else { return false }
        return status.handledAssemblyResizeToken != request.token
    }

    private mutating func requestAssemblyHeight(_ meters: Double) {
        guard let assemblyEditor else { return }
        lastAssemblyResize = DesignAssemblyResizeRequest(
            itemIDs: assemblyEditor.itemIDs,
            dimension: .height,
            meters: meters,
            token: (lastAssemblyResize?.token ?? 0) + 1
        )
    }
}
