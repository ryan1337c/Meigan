//
//  DesignAssemblyReadout.swift
//  Meigan
//
//  Overall Width / Depth / Height of the selected or copied Design Assembly. While one is
//  selected, height is marked as the active field if it can be edited; its controls sit below.
//

import SwiftUI

struct DesignAssemblyReadout: View {
    let state: DesignModeState
    /// iPad leaves height out, because its card already shows it.
    var showsHeight = true

    var body: some View {
        HStack(spacing: 2) {
            ForEach(state.summaryReadouts().filter { showsHeight || $0.id != .height }) { readout in
                let isActive = state.canEdit(readout.id)
                VStack(spacing: 1) {
                    Text(readout.label.uppercased())
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(
                            isActive ? DesignInspectorStyle.activeLabelOpacity : DesignInspectorStyle.inactiveLabelOpacity
                        ))
                    Text(readout.text)
                        .font(.callout.weight(.semibold).monospacedDigit())
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: DesignInspectorStyle.minTarget)
                .background {
                    if isActive {
                        RoundedRectangle(cornerRadius: DesignInspectorStyle.controlCorner, style: .continuous)
                            .fill(DesignInspectorStyle.activeFill)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Overall \(readout.label.lowercased())")
                .accessibilityValue("\(readout.text) \(state.draft.unit.symbol)")
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: DesignInspectorStyle.trackCorner, style: .continuous)
                .fill(DesignInspectorStyle.trackFill)
        )
    }
}
