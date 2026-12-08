//
//  DesignGlassSurface.swift
//  Meigan
//
//  Shared glass background for Design Mode panels and the docked keypad.
//

import SwiftUI
import UIKit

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

/// Rounds only the top two corners; the bottom edge sits flush on the mode tab bar.
struct DesignTopRoundedShape: Shape {
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(
            UIBezierPath(
                roundedRect: rect,
                byRoundingCorners: [.topLeft, .topRight],
                cornerRadii: CGSize(width: radius, height: radius)
            ).cgPath
        )
    }
}

extension View {
    /// Same glass as `designGlassSurface(cornerRadius:)` for a non-uniform shape.
    @ViewBuilder
    func designGlassSurface<S: Shape>(in shape: S) -> some View {
        if #available(iOS 26.0, *) {
            self
                .glassEffect(.regular, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.2), lineWidth: 1))
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.22), lineWidth: 1))
        }
    }
}

extension View {
    /// Frames a docked keypad. Phones in portrait draw it inside the merged container's glass
    /// (no second surface); landscape phones and iPad give it its own.
    @ViewBuilder
    func designDockSurface(layout: DesignPanelLayout) -> some View {
        switch layout {
        case .compactPortrait:
            self.padding(.horizontal, 12).padding(.bottom, 2).foregroundStyle(.white)
        case .compactLandscape:
            self.padding(8).designGlassSurface(cornerRadius: 24).foregroundStyle(.white)
        case .regular:
            self.padding(14).designGlassSurface(cornerRadius: 30).foregroundStyle(.white)
        }
    }
}
