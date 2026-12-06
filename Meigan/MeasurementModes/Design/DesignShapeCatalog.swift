//
//  DesignShapeCatalog.swift
//  Meigan
//
//  Ordered catalog of user-selectable Design Shapes for the Design Mode picker.
//  Adding a future shape (e.g. L-shape) requires a `DesignShapeDefinition`,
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
    static let defaultBoxDimensions = DesignDimensions.defaultDimensions

    static let defaultCylinderDimensions = DesignCylinderDimensions.defaultDimensions

    /// Picker order. Symbols are all available on iOS 16.
    static let entries: [DesignShapeCatalogEntry] = [
        entry(.box, "Cuboid", "cube", .box(defaultBoxDimensions)),
        entry(.cylinder, "Cylinder", "cylinder", .cylinder(defaultCylinderDimensions)),
        entry(.sphere, "Sphere", "globe", .sphere(.defaultDimensions)),
        entry(.cone, "Cone", "cone", .cone(.defaultDimensions)),
        entry(.squarePyramid, "Square Pyramid", "pyramid", .pyramid(.defaultSquare)),
        entry(.triangularPyramid, "Triangular Pyramid", "triangle", .pyramid(.defaultTriangular)),
        entry(.triangularPrism, "Triangular Prism", "tent", .triangularPrism(.defaultDimensions)),
        entry(.torus, "Torus", "circle.circle", .torus(.defaultDimensions))
    ]

    private static func entry(
        _ kind: DesignShapeKind,
        _ name: String,
        _ symbol: String,
        _ shape: DesignShape
    ) -> DesignShapeCatalogEntry {
        DesignShapeCatalogEntry(
            kind: kind,
            displayName: name,
            symbolName: symbol,
            accessibilityLabel: "\(name) shape",
            defaultShape: shape
        )
    }

    static func entry(for kind: DesignShapeKind) -> DesignShapeCatalogEntry {
        entries.first { $0.kind == kind } ?? entries[0]
    }
}
