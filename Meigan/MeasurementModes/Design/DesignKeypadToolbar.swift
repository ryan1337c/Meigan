//
//  DesignKeypadToolbar.swift
//  Meigan
//
//  Field navigation (‹ › and field tabs such as Width/Depth/Height or Pitch/Yaw/Roll)
//  plus Done for the docked keypads.
//

import SwiftUI

struct DesignKeypadToolbar<Field: Hashable & Identifiable, Accessory: View>: View {
    let fields: [Field]
    let activeField: Field
    let label: (Field) -> String
    let showsFieldArrows: Bool
    let onSelect: (Field) -> Void
    let onDone: () -> Void
    /// Sits between the field tabs and Done (the portrait container shows the typed value here).
    @ViewBuilder var accessory: Accessory

    private var activeIndex: Int? { fields.firstIndex(of: activeField) }

    var body: some View {
        HStack(spacing: 8) {
            if showsFieldArrows {
                HStack(spacing: 0) {
                    arrowButton("chevron.left", label: "Previous field", isEnabled: field(offset: -1) != nil) {
                        if let previous = field(offset: -1) { onSelect(previous) }
                    }
                    arrowButton("chevron.right", label: "Next field", isEnabled: field(offset: 1) != nil) {
                        if let next = field(offset: 1) { onSelect(next) }
                    }
                }
                .background(Capsule().fill(Color.white.opacity(0.12)))
            }

            axisTabs

            accessory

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
            ForEach(fields) { field in
                let isSelected = field == activeField
                Button {
                    onSelect(field)
                } label: {
                    Text(label(field))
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
                .accessibilityLabel("Edit \(label(field))")
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.white.opacity(0.1)))
    }

    private func field(offset: Int) -> Field? {
        guard let index = activeIndex.map({ $0 + offset }), fields.indices.contains(index) else { return nil }
        return fields[index]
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

extension DesignKeypadToolbar where Accessory == EmptyView {
    init(
        fields: [Field],
        activeField: Field,
        label: @escaping (Field) -> String,
        showsFieldArrows: Bool,
        onSelect: @escaping (Field) -> Void,
        onDone: @escaping () -> Void
    ) {
        self.init(
            fields: fields,
            activeField: activeField,
            label: label,
            showsFieldArrows: showsFieldArrows,
            onSelect: onSelect,
            onDone: onDone
        ) { EmptyView() }
    }
}
