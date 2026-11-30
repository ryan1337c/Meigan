//
//  DesignItemRenderer.swift
//  Meigan
//
//  RealityKit renderer for Design Mode: live ghost preview, placed Design Items,
//  billboarded W/D/H edge labels, and the Pass 2b `.normal`/`.invalidFit` visual-state hook.
//

import Foundation
import RealityKit
import UIKit
import simd

/// Visual fit state for a rendered Design Item (Pass 2 always uses `.normal`; Pass 2b toggles `.invalidFit`).
nonisolated enum DesignItemVisualState: Equatable, Sendable {
    case normal
    case invalidFit
}

/// Manages RealityKit entities for the live Design preview and all placed Design Items.
@MainActor
final class DesignItemRenderer {
    private enum Style {
        static let normalFillColor = UIColor(red: 0.35, green: 0.72, blue: 0.98, alpha: 0.24)
        static let normalEdgeColor = UIColor(red: 0.48, green: 0.84, blue: 1.0, alpha: 0.96)
        static let invalidFillColor = UIColor(red: 0.35, green: 0.72, blue: 0.98, alpha: 0.10)
        static let invalidEdgeColor = UIColor(red: 0.48, green: 0.84, blue: 1.0, alpha: 0.38)
        static let prohibitionColor = UIColor(white: 1.0, alpha: 0.72)

        static let maxEdgeThicknessMeters: Float = 0.004
        static let minEdgeThicknessMeters: Float = 0.0012
        static let prohibitionMinRadiusMeters: Float = 0.025
        static let prohibitionMaxRadiusMeters: Float = 0.14
    }

    private struct RenderedItem {
        let root: Entity
        let fill: ModelEntity
        let edges: [ModelEntity]
        let prohibitionIcon: Entity
        var visualState: DesignItemVisualState = .normal
    }

    private struct PlacedEntry {
        let item: DesignItem
        var visual: RenderedItem
        var labelEntities: [Entity]
    }

    private let unitBoxMesh: MeshResource
    private let prohibitionMesh: MeshResource?
    private let rootAnchor: AnchorEntity
    private let placedContainer: Entity
    private let labelsContainer: Entity

    private var previewItem: RenderedItem
    private var lastPreviewDimensions: DesignDimensions?
    private var placedEntries: [PlacedEntry] = []

    init(in arView: ARView) {
        self.unitBoxMesh = MeshResource.generateBox(size: SIMD3<Float>(repeating: 1))
        self.prohibitionMesh = Self.generateProhibitionIconMesh(radius: 1.0, strokeWidth: 0.16)

        let anchor = AnchorEntity(world: .zero)
        let placed = Entity()
        let labels = Entity()
        anchor.addChild(placed)
        anchor.addChild(labels)

        let preview = Self.makeItemVisual(
            unitBoxMesh: unitBoxMesh,
            prohibitionMesh: prohibitionMesh,
            visualState: .normal
        )
        preview.root.isEnabled = false
        anchor.addChild(preview.root)

        arView.scene.addAnchor(anchor)

        self.rootAnchor = anchor
        self.placedContainer = placed
        self.labelsContainer = labels
        self.previewItem = preview
    }

    // MARK: - Live preview

    func updatePreview(
        dimensions: DesignDimensions,
        basePosition: SIMD3<Float>,
        yaw: Float,
        visualState: DesignItemVisualState = .normal,
        cameraWorld: SIMD3<Float>,
        cameraUp: SIMD3<Float>
    ) {
        if lastPreviewDimensions != dimensions {
            Self.applyDimensions(dimensions, to: previewItem)
            lastPreviewDimensions = dimensions
        }
        if previewItem.visualState != visualState {
            Self.applyVisualState(visualState, to: &previewItem)
        }
        previewItem.root.position = basePosition
        previewItem.root.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        previewItem.root.isEnabled = true

        if visualState == .invalidFit {
            let centerWorld = basePosition + SIMD3<Float>(0, Float(dimensions.heightMeters) * 0.5, 0)
            Self.billboardProhibitionIcon(
                previewItem.prohibitionIcon,
                atWorldPosition: centerWorld,
                parentYaw: yaw,
                cameraWorld: cameraWorld,
                cameraUp: cameraUp
            )
        }
    }

    func hidePreview() {
        previewItem.root.isEnabled = false
    }

    // MARK: - Placed items

    func addPlacedItem(
        _ item: DesignItem,
        unit: MeasurementUnit,
        visualState: DesignItemVisualState = .normal
    ) {
        let visual = Self.makeItemVisual(
            unitBoxMesh: unitBoxMesh,
            prohibitionMesh: prohibitionMesh,
            visualState: visualState
        )
        Self.applyDimensions(item.dimensions, to: visual)
        visual.root.position = item.basePosition
        visual.root.orientation = item.worldOrientation
        visual.root.isEnabled = true
        placedContainer.addChild(visual.root)

        let labels = Self.makeEdgeLabelEntities(for: item, unit: unit)
        for label in labels {
            labelsContainer.addChild(label)
        }

        placedEntries.append(PlacedEntry(item: item, visual: visual, labelEntities: labels))
    }

    /// Pass 2b hook: updates a placed item's `.normal` / `.invalidFit` visual state in place.
    func setVisualState(_ visualState: DesignItemVisualState, for itemID: UUID) {
        guard let idx = placedEntries.firstIndex(where: { $0.item.id == itemID }) else { return }
        guard placedEntries[idx].visual.visualState != visualState else { return }
        Self.applyVisualState(visualState, to: &placedEntries[idx].visual)
    }

    /// Rebuilds all placed edge label meshes when Settings' `MeasurementUnit` changes.
    func rebuildLabels(unit: MeasurementUnit) {
        for idx in placedEntries.indices {
            for oldLabel in placedEntries[idx].labelEntities {
                oldLabel.removeFromParent()
            }
            let rebuilt = Self.makeEdgeLabelEntities(for: placedEntries[idx].item, unit: unit)
            for label in rebuilt {
                labelsContainer.addChild(label)
            }
            placedEntries[idx].labelEntities = rebuilt
        }
    }

    /// Billboards every placed item's 3 edge labels (and prohibition icon if `.invalidFit`).
    func updatePlacedBillboards(cameraWorld: SIMD3<Float>, cameraUp: SIMD3<Float>) {
        guard !placedEntries.isEmpty else { return }
        for entry in placedEntries {
            let segments = entry.item.edgeLabelSegments.all
            guard entry.labelEntities.count == segments.count else { continue }
            for (labelRoot, seg) in zip(entry.labelEntities, segments) {
                let labelPos = ARSceneView.Coordinator.measurementLabelWorldPosition(
                    segmentFrom: seg.start,
                    segmentTo: seg.end,
                    cameraWorld: cameraWorld
                )
                labelRoot.position = labelPos
                let s = ARSceneView.Coordinator.measurementLabelUniformScaleForFixedScreenSize(
                    cameraWorld: cameraWorld,
                    labelWorldPosition: labelPos
                )
                labelRoot.scale = SIMD3<Float>(repeating: s)
                labelRoot.orientation = ARSceneView.Coordinator.measurementLabelViewAlignedQuaternion(
                    labelPosition: labelPos,
                    segmentFrom: seg.start,
                    segmentTo: seg.end,
                    cameraWorld: cameraWorld,
                    cameraUpWorld: cameraUp
                )
            }
            if entry.visual.visualState == .invalidFit {
                Self.billboardProhibitionIcon(
                    entry.visual.prohibitionIcon,
                    atWorldPosition: entry.item.centerPosition,
                    parentYaw: entry.item.yaw,
                    cameraWorld: cameraWorld,
                    cameraUp: cameraUp
                )
            }
        }
    }

    func clearAll() {
        hidePreview()
        for entry in placedEntries {
            entry.visual.root.removeFromParent()
            for label in entry.labelEntities {
                label.removeFromParent()
            }
        }
        placedEntries.removeAll()
    }

    // MARK: - Item geometry & materials

    private static func makeTranslucentMaterial(tint: UIColor) -> UnlitMaterial {
        var mat = UnlitMaterial()
        mat.color = .init(tint: tint)
        mat.blending = .transparent(opacity: .init(floatLiteral: 1.0))
        return mat
    }

    private static func makeFillMaterial(for state: DesignItemVisualState) -> UnlitMaterial {
        makeTranslucentMaterial(tint: state == .normal ? Style.normalFillColor : Style.invalidFillColor)
    }

    private static func makeEdgeMaterial(for state: DesignItemVisualState) -> UnlitMaterial {
        makeTranslucentMaterial(tint: state == .normal ? Style.normalEdgeColor : Style.invalidEdgeColor)
    }

    private static func makeProhibitionMaterial() -> UnlitMaterial {
        var mat = makeTranslucentMaterial(tint: Style.prohibitionColor)
        if #available(iOS 18.0, *) {
            mat.faceCulling = .none
        }
        return mat
    }

    private static func makeItemVisual(
        unitBoxMesh: MeshResource,
        prohibitionMesh: MeshResource?,
        visualState: DesignItemVisualState
    ) -> RenderedItem {
        let root = Entity()
        let fill = ModelEntity(mesh: unitBoxMesh, materials: [makeFillMaterial(for: visualState)])
        root.addChild(fill)

        let edgeMat = makeEdgeMaterial(for: visualState)
        var edges: [ModelEntity] = []
        edges.reserveCapacity(12)
        for _ in 0..<12 {
            let edge = ModelEntity(mesh: unitBoxMesh, materials: [edgeMat])
            root.addChild(edge)
            edges.append(edge)
        }

        let iconRoot = Entity()
        if let prohibitionMesh {
            let iconModel = ModelEntity(mesh: prohibitionMesh, materials: [makeProhibitionMaterial()])
            iconRoot.addChild(iconModel)
        }
        iconRoot.isEnabled = (visualState == .invalidFit)
        root.addChild(iconRoot)

        return RenderedItem(
            root: root,
            fill: fill,
            edges: edges,
            prohibitionIcon: iconRoot,
            visualState: visualState
        )
    }

    private static func applyVisualState(_ state: DesignItemVisualState, to visual: inout RenderedItem) {
        visual.visualState = state
        visual.fill.model?.materials = [makeFillMaterial(for: state)]
        let edgeMat = makeEdgeMaterial(for: state)
        for edge in visual.edges {
            edge.model?.materials = [edgeMat]
        }
        visual.prohibitionIcon.isEnabled = (state == .invalidFit)
    }

    /// Positions and scales the fill box, 12 edges, and centered prohibition icon for `dimensions`
    /// with the local origin at the center of the base (`Y = 0`) and extending upward to `Y = height`.
    private static func applyDimensions(_ dimensions: DesignDimensions, to visual: RenderedItem) {
        let w = Float(dimensions.widthMeters)
        let d = Float(dimensions.depthMeters)
        let h = Float(dimensions.heightMeters)
        let halfW = w * 0.5
        let halfD = d * 0.5
        let halfH = h * 0.5

        visual.fill.position = SIMD3<Float>(0, halfH, 0)
        visual.fill.scale = SIMD3<Float>(w, h, d)

        let minDim = min(w, min(d, h))
        let t = min(Style.maxEdgeThicknessMeters, max(Style.minEdgeThicknessMeters, minDim * 0.12))

        // 4 X-axis edges (width)
        let xScale = SIMD3<Float>(w + t, t, t)
        let xPositions: [SIMD3<Float>] = [
            SIMD3<Float>(0, 0, halfD),
            SIMD3<Float>(0, 0, -halfD),
            SIMD3<Float>(0, h, halfD),
            SIMD3<Float>(0, h, -halfD)
        ]

        // 4 Z-axis edges (depth)
        let zScale = SIMD3<Float>(t, t, d + t)
        let zPositions: [SIMD3<Float>] = [
            SIMD3<Float>(-halfW, 0, 0),
            SIMD3<Float>(halfW, 0, 0),
            SIMD3<Float>(-halfW, h, 0),
            SIMD3<Float>(halfW, h, 0)
        ]

        // 4 Y-axis edges (height)
        let yScale = SIMD3<Float>(t, h + t, t)
        let yPositions: [SIMD3<Float>] = [
            SIMD3<Float>(-halfW, halfH, halfD),
            SIMD3<Float>(halfW, halfH, halfD),
            SIMD3<Float>(-halfW, halfH, -halfD),
            SIMD3<Float>(halfW, halfH, -halfD)
        ]

        for i in 0..<4 {
            visual.edges[i].position = xPositions[i]
            visual.edges[i].scale = xScale

            visual.edges[4 + i].position = zPositions[i]
            visual.edges[4 + i].scale = zScale

            visual.edges[8 + i].position = yPositions[i]
            visual.edges[8 + i].scale = yScale
        }

        let iconRadius = min(
            Style.prohibitionMaxRadiusMeters,
            max(Style.prohibitionMinRadiusMeters, minDim * 0.22)
        )
        visual.prohibitionIcon.position = SIMD3<Float>(0, halfH, 0)
        visual.prohibitionIcon.scale = SIMD3<Float>(repeating: iconRadius)
    }

    private static func makeEdgeLabelEntities(for item: DesignItem, unit: MeasurementUnit) -> [Entity] {
        item.edgeLabelSegments.all.map { seg in
            let text = MeasurementUnit.formatDistanceForMesh3D(meters: Float(seg.lengthMeters), unit: unit)
            return ARSceneView.Coordinator.makeMeasurementLabelStack(displayText: text)
        }
    }

    private static func billboardProhibitionIcon(
        _ icon: Entity,
        atWorldPosition centerWorld: SIMD3<Float>,
        parentYaw: Float,
        cameraWorld: SIMD3<Float>,
        cameraUp: SIMD3<Float>
    ) {
        let toCam = cameraWorld - centerWorld
        let len = simd_length(toCam)
        guard len > 1e-5 else { return }
        let zAxis = toCam / len
        var xAxis = simd_cross(cameraUp, zAxis)
        if simd_length(xAxis) < 1e-5 {
            xAxis = SIMD3<Float>(1, 0, 0)
        } else {
            xAxis = simd_normalize(xAxis)
        }
        let yAxis = simd_normalize(simd_cross(zAxis, xAxis))
        let worldRot = simd_quatf(simd_float3x3(columns: (xAxis, yAxis, zAxis)))
        let parentRot = simd_quatf(angle: parentYaw, axis: SIMD3<Float>(0, 1, 0))
        icon.orientation = simd_mul(simd_inverse(parentRot), worldRot)
    }

    /// Flat circle-slash mesh in the local XY plane (unit radius), used when `.invalidFit` is active.
    private static func generateProhibitionIconMesh(radius: Float, strokeWidth: Float, segments: Int = 36) -> MeshResource? {
        let outerR = radius
        let innerR = max(0.05, radius - strokeWidth)
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []

        for i in 0...segments {
            let a = Float(i) / Float(segments) * 2.0 * .pi
            let c = cosf(a)
            let s = sinf(a)
            positions.append(SIMD3<Float>(outerR * c, outerR * s, 0))
            positions.append(SIMD3<Float>(innerR * c, innerR * s, 0))
        }
        for i in 0..<segments {
            let o0 = UInt32(i * 2)
            let i0 = UInt32(i * 2 + 1)
            let o1 = UInt32((i + 1) * 2)
            let i1 = UInt32((i + 1) * 2 + 1)
            indices.append(contentsOf: [o0, o1, i0, i0, o1, i1])
        }

        // Diagonal slash across the circle at -45° (CCW winding facing +Z)
        let halfLen = innerR + strokeWidth * 0.35
        let halfW = strokeWidth * 0.5
        let dir = simd_normalize(SIMD3<Float>(1, -1, 0))
        let perp = SIMD3<Float>(dir.y, -dir.x, 0)
        let base = UInt32(positions.count)
        positions.append(contentsOf: [
            -dir * halfLen - perp * halfW,
             dir * halfLen - perp * halfW,
             dir * halfLen + perp * halfW,
            -dir * halfLen + perp * halfW
        ])
        indices.append(contentsOf: [base, base + 2, base + 1, base, base + 3, base + 2])

        var descriptor = MeshDescriptor(name: "DesignProhibitionIcon")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [descriptor])
    }
}
