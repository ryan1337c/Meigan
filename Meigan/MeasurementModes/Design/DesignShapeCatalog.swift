//
//  DesignShapeCatalog.swift
//  Meigan
//
//  Ordered catalog of user-selectable Design Shapes for the Design Mode picker.
//  Adding a future shape (e.g. triangular prism, L-shape) requires a `DesignShapeDefinition`,
//  a `DesignShape` case, and one entry here.
//

import Foundation

/// Display metadata and default dimensions for one selectable Design Shape.
nonisolated struct DesignShapeCatalogEntry: Equatable, Hashable, Identifiable, Sendable {
    let kind: DesignShapeKind
    let displayName: String
    let symbolName: String
    let accessibilityLabel: String
    let defaultShape: DesignShape

    var id: DesignShapeKind { kind }
}

nonisolated enum DesignShapeCatalog {
    static let defaultBoxDimensions = DesignDimensions(
        widthMeters: 0.5,
        depthMeters: 0.5,
        heightMeters: 0.5
    )!

    static let defaultCylinderDimensions = DesignCylinderDimensions.defaultDimensions

    static let entries: [DesignShapeCatalogEntry] = [
        DesignShapeCatalogEntry(
            kind: .box,
            displayName: "Box",
            symbolName: "cube",
            accessibilityLabel: "Box shape",
            defaultShape: .box(defaultBoxDimensions)
        ),
        DesignShapeCatalogEntry(
            kind: .cylinder,
            displayName: "Cylinder",
            symbolName: "cylinder",
            accessibilityLabel: "Cylinder shape",
            defaultShape: .cylinder(defaultCylinderDimensions)
        )
    ]

    static func entry(for kind: DesignShapeKind) -> DesignShapeCatalogEntry {
        entries.first { $0.kind == kind } ?? entries[0]
    }
}
