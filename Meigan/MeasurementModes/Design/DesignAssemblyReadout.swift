//
//  DesignAssemblyReadout.swift
//  Meigan
//
//  Read-only overall Width / Depth / Height of the selected or copied Design Assembly, in place
//  of the dimension controls in every panel layout.
//

import SwiftUI

struct DesignAssemblyReadout: View {
    let state: DesignModeState

    var body: some View {
        HStack(spacing: 2) {
            ForEach(state.summaryReadouts()) { readout in
                VStack(spacing: 1) {
                    Text(readout.label.uppercased())
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(DesignInspectorStyle.inactiveLabelOpacity))
                    Text(readout.text)
                        .font(.callout.weight(.semibold).monospacedDigit())
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: DesignInspectorStyle.minTarget)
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
