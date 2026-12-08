//
//  ARLandscapeActionRail.swift
//  Meigan
//
//  Landscape phones use the iPad arrangement: Camera, + and Delete stacked on the trailing
//  edge. The rail sits between the Clear All row and the footer, so it can never overlap
//  either, and shrinks slightly (never below 85 %) if a very short window needs it.
//  Identify's lone Camera stays vertically centred because the shared layout centres
//  whichever slots are visible.
//

import SwiftUI

struct ARLandscapeActionRail: View {
    let state: ARModeActionBarState
    let actions: ARModeActionBarActions

    static let scale = ARModeActionBarScale.condensed
    static let trailingPadding: CGFloat = 16
    static let minimumFit: CGFloat = 0.85
    /// Width the rail occupies from the trailing edge (column + margin + a gap), for layouts
    /// that must stay clear of it.
    static var reservedWidth: CGFloat {
        scale.placeFrame + trailingPadding + 12
    }

    /// Scale applied so the tallest column (Delete visible) fits `availableHeight`.
    static func fit(availableHeight: CGFloat) -> CGFloat {
        let needed = scale.columnHeight(showsDelete: true)
        guard needed > 0, availableHeight > 0 else { return 1 }
        return min(1, max(minimumFit, availableHeight / needed))
    }

    var body: some View {
        VStack(spacing: 0) {
            DesignTopChromeLayout.railTopReserve
            GeometryReader { proxy in
                ARModeActionBar(placement: .sideColumn, state: state, actions: actions, scale: Self.scale)
                    .scaleEffect(Self.fit(availableHeight: proxy.size.height), anchor: .trailing)
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .trailing)
            }
            .padding(.bottom, DesignTopChromeLayout.railBottomGap)
        }
        // Only as wide as the buttons, so the rail never sits over the leading panel or keypad.
        .frame(width: Self.scale.placeFrame)
        .padding(.trailing, Self.trailingPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
    }
}
