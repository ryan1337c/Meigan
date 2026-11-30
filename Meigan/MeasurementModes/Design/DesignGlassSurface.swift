//
//  DesignGlassSurface.swift
//  Meigan
//
//  Shared glass background for Design Mode panels and the docked keypad.
//

import SwiftUI

extension View {
    @ViewBuilder
    func designGlassSurface(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26.0, *) {
            self
                .glassEffect(.regular, in: shape)
                .overlay(
                    shape.strokeBorder(Color.white.opacity(0.2), lineWidth: 1)
                )
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(
                    shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                )
        }
    }
}
