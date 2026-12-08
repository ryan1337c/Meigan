//
//  DesignInspectorTab.swift
//  Meigan
//
//  Dimensions / Rotation tab selection for the Design inspector. One rule for both layouts:
//  the iPhone header toggle and the iPad tab bar both go through `selectInspectorTab`.
//

import Foundation

nonisolated enum DesignInspectorTab: String, CaseIterable, Identifiable, Sendable {
    case dimensions
    case rotation

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dimensions: return "Dimensions"
        case .rotation:   return "Rotation"
        }
    }

    var symbolName: String {
        switch self {
        case .dimensions: return "ruler"
        case .rotation:   return "rotate.3d"
        }
    }
}

nonisolated extension DesignModeState {
    /// Rotation is only offered while a placed item is selected.
    var inspectorTab: DesignInspectorTab {
        isEditingSelectedItem && isShowingRotation ? .rotation : .dimensions
    }

    /// Switches tab and closes any open keypad. Rotation is ignored without a selected item.
    mutating func selectInspectorTab(_ tab: DesignInspectorTab) {
        let wantsRotation = tab == .rotation && isEditingSelectedItem
        guard wantsRotation != isShowingRotation else { return }
        endEditing()
        isShowingRotation = wantsRotation
    }
}
