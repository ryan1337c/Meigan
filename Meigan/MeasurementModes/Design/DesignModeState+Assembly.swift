//
//  DesignModeState+Assembly.swift
//  Meigan
//
//  Panel state while a Design Assembly is selected or its copy is previewed. Controls that act on
//  one Design Item stay unavailable (`isEditingSelectedItem` is false). Editing the overall
//  height is in `DesignModeState+AssemblyResize`.
//

import Foundation

/// One labelled value in the panel's read-only dimension summaries.
nonisolated struct DesignDimensionReadout: Equatable, Identifiable, Sendable {
    let id: DesignShapeParameterID
    let label: String
    let text: String
}

nonisolated extension DesignModeState {
    var selectedAssembly: DesignAssemblySummary? { sceneStatus.selectedAssembly }

    /// The assembly whose overall size replaces the single-item dimension controls.
    var shownAssembly: DesignAssemblySummary? { selectedAssembly ?? previewedAssembly }

    /// True while one item or an assembly is selected, so nothing new is being aimed or placed.
    var hasSelection: Bool { isEditingSelectedItem || selectedAssembly != nil }

    var panelTitle: String {
        if let selectedAssembly { return "Assembly · \(selectedAssembly.partCount) parts" }
        if isEditingSelectedItem { return "Editing item" }
        if previewedAssembly != nil { return "Copying assembly" }
        return isCopying ? "Copying item" : "Dimensions"
    }

    /// Overall dimensions of the assembly shown, or the active shape's own parameters.
    func summaryReadouts(locale: Locale = .current) -> [DesignDimensionReadout] {
        guard let shownAssembly else {
            return activeParameterSchema.map {
                DesignDimensionReadout(id: $0.id, label: $0.label, text: draft[$0.id])
            }
        }
        let values: [(DesignShapeParameterID, Double)] = [
            (.width, shownAssembly.widthMeters),
            (.depth, shownAssembly.depthMeters),
            (.height, shownAssembly.heightMeters)
        ]
        return values.map { id, meters in
            DesignDimensionReadout(
                id: id,
                label: id.label,
                text: draft.unit.formatForInput(meters: meters, locale: locale)
            )
        }
    }

    /// One-line text for the collapsed panel.
    var collapsedSummary: String {
        guard shownAssembly != nil else { return draft.compactSummary() ?? panelTitle }
        return summaryReadouts().map(\.text).joined(separator: " × ") + " \(draft.unit.symbol)"
    }
}
