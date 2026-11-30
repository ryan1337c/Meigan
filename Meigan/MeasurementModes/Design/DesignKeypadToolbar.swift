//
//  DesignKeypadToolbar.swift
//  Meigan
//
//  Field navigation (‹ › and Width/Depth/Height tabs) plus Done for the docked keypad.
//

import SwiftUI

struct DesignKeypadToolbar: View {
    let activeAxis: DesignAxis
    let showsFieldArrows: Bool
    let onSelect: (DesignAxis) -> Void
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onDone: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if showsFieldArrows {
                HStack(spacing: 0) {
                    arrowButton("chevron.left", label: "Previous field", isEnabled: activeAxis.previous != nil, action: onPrevious)
                    arrowButton("chevron.right", label: "Next field", isEnabled: activeAxis.next != nil, action: onNext)
                }
                .background(Capsule().fill(Color.white.opacity(0.12)))
            }

            axisTabs

            Button(action: onDone) {
                Label("Done", systemImage: "checkmark")
                    .labelStyle(.titleAndIcon)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(Color.white))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel("Done")
        }
    }

    private var axisTabs: some View {
        HStack(spacing: 2) {
            ForEach(DesignAxis.allCases) { axis in
                let isSelected = axis == activeAxis
                Button {
                    onSelect(axis)
                } label: {
                    Text(axis.label)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.72))
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .padding(.horizontal, 2)
                        .background {
                            if isSelected {
                                Capsule().fill(Color.accentColor)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit \(axis.label)")
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.white.opacity(0.1)))
    }

    private func arrowButton(
        _ systemImage: String,
        label: String,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }
}
