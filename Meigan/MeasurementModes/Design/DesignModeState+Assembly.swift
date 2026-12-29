//
//  DesignModeState+Assembly.swift
//  Meigan
//
//  Panel state while a Design Assembly is selected. Its overall dimensions are read-only, and
//  controls that act on one Design Item stay unavailable (`isEditingSelectedItem` is false).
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

    /// True while one item or an assembly is selected, so nothing new is being aimed or placed.
    var hasSelection: Bool { isEditingSelectedItem || selectedAssembly != nil }

    var panelTitle: String {
        if let selectedAssembly { return "Assembly · \(selectedAssembly.partCount) parts" }
        if isEditingSelectedItem { return "Editing item" }
        return isCopying ? "Copying item" : "Dimensions"
    }

    /// Overall dimensions of the selected assembly, or the active shape's own parameters.
    func summaryReadouts(locale: Locale = .current) -> [DesignDimensionReadout] {
        guard let selectedAssembly else {
            return activeParameterSchema.map {
                DesignDimensionReadout(id: $0.id, label: $0.label, text: draft[$0.id])
            }
        }
        let values: [(DesignShapeParameterID, Double)] = [
            (.width, selectedAssembly.widthMeters),
            (.depth, selectedAssembly.depthMeters),
            (.height, selectedAssembly.heightMeters)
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
        guard selectedAssembly != nil else { return draft.compactSummary() ?? panelTitle }
        return summaryReadouts().map(\.text).joined(separator: " × ") + " \(draft.unit.symbol)"
    }
}
