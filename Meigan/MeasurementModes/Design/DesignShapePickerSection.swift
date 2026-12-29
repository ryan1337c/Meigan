//
//  DesignShapePickerSection.swift
//  Meigan
//
//  Shape picker for Design Mode: one SwiftUI `Menu` dropdown driven by
//  `DesignShapeCatalog.entries`. The iPad sidebar shows it full-width with the shape name;
//  the iPhone compact card shows the same dropdown as an icon pill.
//

import SwiftUI

/// iPad sidebar section: "Shapes" caption above a full-width dropdown.
struct DesignShapePickerSection: View {
    let selectedKind: DesignShapeKind?
    let isCopying: Bool
    let onSelect: (DesignShapeKind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Shapes")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.68))
            DesignShapeDropdown(selectedKind: selectedKind, isCopying: isCopying, style: .full, onSelect: onSelect)
        }
    }
}

/// iPhone compact card: the same dropdown as an icon pill.
struct DesignCompactShapeMenu: View {
    let selectedKind: DesignShapeKind?
    let isCopying: Bool
    let onSelect: (DesignShapeKind) -> Void

    var body: some View {
        DesignShapeDropdown(selectedKind: selectedKind, isCopying: isCopying, style: .compact, onSelect: onSelect)
    }
}

/// Single dropdown listing every catalog shape with its icon; the current shape is checked.
struct DesignShapeDropdown: View {
    enum Style { case full, compact }

    /// `nil` while a copied assembly, which has no single shape, is previewed.
    let selectedKind: DesignShapeKind?
    /// While copying nothing is checked, so choosing any shape (even the same one) counts.
    let isCopying: Bool
    let style: Style
    let onSelect: (DesignShapeKind) -> Void

    private var selectedEntry: DesignShapeCatalogEntry? {
        selectedKind.map { DesignShapeCatalog.entry(for: $0) }
    }

    private var symbolName: String {
        selectedEntry?.symbolName ?? DesignCopyButton.symbolName
    }

    private var title: String {
        let name = selectedEntry?.displayName ?? "assembly"
        return isCopying ? "Copy of \(name)" : name
    }

    private var selection: Binding<DesignShapeKind?> {
        let checkedKind = isCopying ? nil : selectedKind
        return Binding(get: { checkedKind }, set: { kind in
            if let kind, kind != checkedKind { onSelect(kind) }
        })
    }

    var body: some View {
        Menu {
            Picker("Shape", selection: selection) {
                ForEach(DesignShapeCatalog.entries) { entry in
                    Label(entry.displayName, systemImage: entry.symbolName)
                        .accessibilityLabel(entry.accessibilityLabel)
                        .tag(Optional(entry.kind))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            label
        }
        .accessibilityLabel("Shape, \(title)")
        .accessibilityHint(isCopying ? "Choosing a shape stops copying" : "Opens the list of shapes")
    }

    @ViewBuilder
    private var label: some View {
        switch style {
        case .full:
            HStack(spacing: 8) {
                Image(systemName: symbolName)
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 22)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.68))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.black.opacity(0.28))
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        case .compact:
            HStack(spacing: 4) {
                Image(systemName: isCopying ? DesignCopyButton.symbolName : symbolName)
                    .font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(minWidth: 48, minHeight: 44)
            .background(Capsule().fill(Color.white.opacity(0.14)))
            .contentShape(Capsule())
        }
    }
}
