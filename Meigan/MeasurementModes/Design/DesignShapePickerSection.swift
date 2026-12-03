//
//  DesignShapePickerSection.swift
//  Meigan
//
//  Shapes picker for Design Mode: sidebar section on iPad and compact Menu pill on iPhone.
//  Driven directly by `DesignShapeCatalog.entries`.
//

import SwiftUI

struct DesignShapePickerSection: View {
    let selectedKind: DesignShapeKind
    let onSelect: (DesignShapeKind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Shapes")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.68))

            HStack(spacing: 6) {
                ForEach(DesignShapeCatalog.entries) { entry in
                    let isSelected = entry.kind == selectedKind
                    Button {
                        onSelect(entry.kind)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: entry.symbolName)
                                .font(.subheadline.weight(.semibold))
                            Text(entry.displayName)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.88))
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .padding(.horizontal, 8)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.white)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(entry.accessibilityLabel)
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color.black.opacity(0.28))
            )
        }
    }
}

struct DesignCompactShapeMenu: View {
    let selectedKind: DesignShapeKind
    let onSelect: (DesignShapeKind) -> Void

    private var selectedEntry: DesignShapeCatalogEntry {
        DesignShapeCatalog.entry(for: selectedKind)
    }

    var body: some View {
        Menu {
            ForEach(DesignShapeCatalog.entries) { entry in
                Button {
                    onSelect(entry.kind)
                } label: {
                    if entry.kind == selectedKind {
                        Label(entry.displayName, systemImage: "checkmark")
                    } else {
                        Label(entry.displayName, systemImage: entry.symbolName)
                    }
                }
                .accessibilityLabel(entry.accessibilityLabel)
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: selectedEntry.symbolName)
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
        .accessibilityLabel("Shape, \(selectedEntry.accessibilityLabel)")
    }
}
