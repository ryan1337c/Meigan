//
//  DesignAxisStepperControl.swift
//  Meigan
//
//  -/+ steppers around a tappable value (opens the docked keypad) and an optional
//  slider for one Design axis. Shared by the iPad side-panel cards and the iPhone card.
//

import SwiftUI
import UIKit

struct DesignAxisStepperControl: View {
    @Binding var draft: DesignDimensionDraft
    let axis: DesignAxis
    let isEditing: Bool
    let showsSlider: Bool
    let valueFontSize: CGFloat
    let hapticsEnabled: Bool
    let onEditValue: () -> Void

    @ScaledMetric(relativeTo: .title3) private var stepperSize: CGFloat = 48

    private var unit: DesignInputUnit { draft.unit }
    private var text: String { draft[axis] }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                stepButton(direction: -1, systemImage: "minus", label: "Decrease \(axis.label)")
                valueButton
                stepButton(direction: 1, systemImage: "plus", label: "Increase \(axis.label)")
            }

            if showsSlider {
                Slider(value: sliderValue, in: unit.sliderRange, step: unit.stepSize)
                    .tint(Color(red: 0.35, green: 0.78, blue: 0.98))
                    .accessibilityLabel("\(axis.label) slider")
                    .accessibilityValue(text.isEmpty ? "empty" : "\(text) \(unit.symbol)")
            }
        }
    }

    private var valueButton: some View {
        Button(action: onEditValue) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(text.isEmpty ? "0" : text)
                    .font(.system(size: valueFontSize, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(text.isEmpty ? .white.opacity(0.4) : .white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)

                if isEditing {
                    DesignEditingCaret(height: valueFontSize * 0.8)
                }

                Text(unit.symbol)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity, minHeight: max(44, stepperSize))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(axis.label) in \(unit.symbol)")
        .accessibilityValue(text.isEmpty ? "empty" : text)
        .accessibilityHint("Opens the number pad")
        .accessibilityAddTraits(isEditing ? [.isSelected] : [])
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(1)
            case .decrement: step(-1)
            @unknown default: break
            }
        }
    }

    private var sliderValue: Binding<Double> {
        Binding(
            get: {
                let range = unit.sliderRange
                let value = draft.displayValue(for: axis) ?? range.lowerBound
                return min(max(value, range.lowerBound), range.upperBound)
            },
            set: { draft.setValue($0, for: axis) }
        )
    }

    private func stepButton(direction: Int, systemImage: String, label: String) -> some View {
        Button {
            step(direction)
        } label: {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: stepperSize, height: stepperSize)
                .background(Circle().fill(Color.white.opacity(0.18)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func step(_ direction: Int) {
        draft.step(axis, by: direction)
        if hapticsEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}

/// Blinking insertion caret for the axis being typed into; static under Reduce Motion.
struct DesignEditingCaret: View {
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if reduceMotion {
                bar
            } else {
                TimelineView(.periodic(from: .now, by: 0.53)) { context in
                    let visible = Int(context.date.timeIntervalSinceReferenceDate / 0.53) % 2 == 0
                    bar.opacity(visible ? 1 : 0)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var bar: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(Color(red: 0.35, green: 0.78, blue: 0.98))
            .frame(width: 2, height: height)
    }
}
