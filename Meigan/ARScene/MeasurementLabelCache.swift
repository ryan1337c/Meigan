//
//  MeasurementLabelCache.swift
//  Meigan
//
//  Caches the expensive parts of a 3D readout label: the extruded text mesh (CoreText layout and
//  tessellation) per display string, with its centering offset, and the two pill capsule meshes.
//  Unit switches and new lengths just produce new strings, so results are always current.
//  Main thread only.
//

import CoreText
import RealityKit
import simd

enum MeasurementLabelCache {
    struct Text {
        let mesh: MeshResource
        /// Local position that centers the text on the pill (small +z lifts it above the pill).
        let offset: SIMD3<Float>
    }

    private static var texts: [String: Text] = [:]
    private static let maxCachedTexts = 96
    static let textLift: Float = 0.001

    static let outerPillMesh: MeshResource = MeasurementLabelStyle.capsuleMesh(
        width: MeasurementLabelStyle.pillWidth,
        height: MeasurementLabelStyle.pillHeight
    )
    static let innerPillMesh: MeshResource = MeasurementLabelStyle.capsuleMesh(
        width: MeasurementLabelStyle.pillWidth - 2 * MeasurementLabelStyle.pillBorderWidth,
        height: MeasurementLabelStyle.pillHeight - 2 * MeasurementLabelStyle.pillBorderWidth
    )

    static func text(for displayText: String) -> Text {
        let key = MeasurementLabelStyle.meshDisplayText(displayText)
        if let hit = texts[key] { return hit }
        let mesh = MeshResource.generateText(
            key,
            extrusionDepth: 0.0005,
            font: MeasurementLabelStyle.meshFontForGenerateText(),
            containerFrame: MeasurementLabelStyle.textFrame,
            alignment: .center,
            lineBreakMode: .byClipping
        )
        let bounds = mesh.bounds
        let span = bounds.max - bounds.min
        let offset: SIMD3<Float>
        if simd_length(span) > 1e-6 {
            let c = (bounds.min + bounds.max) * 0.5
            offset = SIMD3<Float>(-c.x, -c.y, -c.z + textLift)
        } else {
            offset = SIMD3<Float>(0, 0, textLift)
        }
        if texts.count >= maxCachedTexts { texts.removeAll(keepingCapacity: true) }
        let entry = Text(mesh: mesh, offset: offset)
        texts[key] = entry
        return entry
    }

    /// Loads the font, builds the pill meshes and a few typical readouts ahead of the first placement.
    static func warm(sampleTexts: [String]) {
        _ = MeasurementLabelStyle.meshFontForGenerateText()
        _ = outerPillMesh
        _ = innerPillMesh
        for sample in sampleTexts { _ = text(for: sample) }
    }

    static var cachedTextCount: Int { texts.count }
}
