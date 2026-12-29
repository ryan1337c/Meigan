//
//  DesignJoystickView.swift
//  Meigan
//
//  On-screen rotation joystick for the selection. It only reports how far it is
//  pushed; `DesignJoystickController` does the rotating.
//

import SwiftUI

nonisolated enum DesignJoystickLayout {
    static let baseSize: CGFloat = 112
    static let knobSize: CGFloat = 48
    /// Finger travel, in points, for full speed.
    static let travel: CGFloat = 40

    static let portraitEdgePadding: CGFloat = 16
    static let gapBesideColumn: CGFloat = 16
    /// Keeps the "Doesn't fit here" capsule in the space beside the joystick on the narrowest phone.
    static let largestWarningTextSize: DynamicTypeSize = .accessibility1

    /// iPad: clears the trailing Camera / + / Delete column.
    static var regularTrailingPadding: CGFloat {
        ARModeActionBarMetrics.regularColumnTrailingPadding
            + ARModeActionBarScale.standard.placeFrame
            + gapBesideColumn
    }
}

struct DesignJoystickView: View {
    /// Current push, or `nil` while nobody is touching the joystick.
    @Binding var deflection: SIMD2<Float>?

    /// Resets by itself when the drag ends or the system cancels it.
    @GestureState private var translation: CGSize?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var push: SIMD2<Float>? {
        translation.map {
            DesignJoystickRotation.deflection(translation: $0, travel: DesignJoystickLayout.travel)
        }
    }

    private var knobOffset: CGSize {
        let push = push ?? .zero
        // The knob stays inside the ring even though the finger may travel farther.
        let reach = (DesignJoystickLayout.baseSize - DesignJoystickLayout.knobSize) / 2
        return CGSize(width: CGFloat(push.x) * reach, height: CGFloat(-push.y) * reach)
    }

    var body: some View {
        ZStack {
            directionHints
            Circle()
                .fill(Color.white.opacity(translation == nil ? 0.75 : 0.95))
                .frame(width: DesignJoystickLayout.knobSize, height: DesignJoystickLayout.knobSize)
                .shadow(color: .black.opacity(0.3), radius: 4, y: 1)
                .offset(knobOffset)
                .animation(
                    translation == nil && !reduceMotion ? .spring(response: 0.25, dampingFraction: 0.7) : nil,
                    value: translation
                )
        }
        .frame(width: DesignJoystickLayout.baseSize, height: DesignJoystickLayout.baseSize)
        .designGlassSurface(cornerRadius: DesignJoystickLayout.baseSize / 2)
        .contentShape(Circle())
        // Global space, so a push isn't disturbed if the layout around the joystick shifts.
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .updating($translation) { value, current, _ in current = value.translation }
        )
        .onChange(of: translation) { _ in deflection = push }
        .onDisappear { deflection = nil }
        // A held drag doesn't work with VoiceOver; the Rotation tab offers the same rotation
        // for single items.
        .accessibilityHidden(true)
    }

    private var directionHints: some View {
        ZStack {
            Image(systemName: "chevron.up").frame(maxHeight: .infinity, alignment: .top)
            Image(systemName: "chevron.down").frame(maxHeight: .infinity, alignment: .bottom)
            Image(systemName: "chevron.left").frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.system(size: 12, weight: .bold))
        .foregroundStyle(.white.opacity(0.6))
        .padding(9)
    }
}

#Preview {
    ZStack {
        Color.gray.ignoresSafeArea()
        DesignJoystickView(deflection: .constant(nil))
    }
}
