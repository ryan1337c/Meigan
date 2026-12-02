//
//  DesignItemRenderer.swift
//  Meigan
//
//  RealityKit renderer for Design Mode: live ghost preview (valid sky-blue, whole coral-red
//  dashed, or wall-plane blue/red split with centered prohibition icon), placed Design Items,
//  and billboarded W/D/H edge labels.
//

import Foundation
import RealityKit
import UIKit
import simd

/// Manages RealityKit entities for the live Design preview and all placed Design Items.
@MainActor
final class DesignItemRenderer {
    enum Style {
        static let normalFillColor = UIColor(red: 0.35, green: 0.72, blue: 0.98, alpha: 0.24)
        static let normalEdgeColor = UIColor(red: 0.48, green: 0.84, blue: 1.0, alpha: 0.96)
        static let selectedFillColor = UIColor(red: 0.45, green: 0.82, blue: 1.0, alpha: 0.32)
        static let selectedEdgeColor = UIColor(red: 0.88, green: 0.98, blue: 1.0, alpha: 1.0)
        static let coralFillColor = UIColor(red: 1.0, green: 0.42, blue: 0.38, alpha: 0.28)
        static let coralEdgeColor = UIColor(red: 1.0, green: 0.36, blue: 0.32, alpha: 0.96)
        static let prohibitionColor = UIColor(white: 1.0, alpha: 0.88)

        static let selectedEdgeMultiplier = DesignEdgeStyle.selectedMultiplier
        static let prohibitionMinRadiusMeters: Float = 0.025
        static let prohibitionMaxRadiusMeters: Float = 0.14
    }

    struct RenderedItem {
        let root: Entity
        let fill: ModelEntity
        let edges: [ModelEntity]
        let prohibitionIcon: Entity
    }

    struct PlacedEntry {
        var item: DesignItem
        let visual: RenderedItem
        var labelEntities: [Entity]
    }

    private let unitBoxMesh: MeshResource
    private let prohibitionMesh: MeshResource?
    let normalFillMaterial: UnlitMaterial
    let normalEdgeMaterial: UnlitMaterial
    let selectedFillMaterial: UnlitMaterial
    let selectedEdgeMaterial: UnlitMaterial
    let coralFillMaterial: UnlitMaterial
    let coralEdgeMaterial: UnlitMaterial
    private let prohibitionMaterial: UnlitMaterial

    private let rootAnchor: AnchorEntity
    private let placedContainer: Entity
    let labelsContainer: Entity

    private let previewItem: RenderedItem
    private let previewSplitRenderer: DesignPreviewSplitRenderer
    private var lastPreviewDimensions: DesignDimensions?
    private var lastPreviewUsingCoralFill = false
    var placedEntries: [PlacedEntry] = []
    var entityItemIDMap: [ObjectIdentifier: UUID] = [:]
    var selectedItemID: UUID?
    var isSelectedBlockedTint = false
    /// User toggle: hides the whole preview root (fill, edges, split pieces, prohibition icon).
    private(set) var isPreviewHidden = false

    init(in arView: ARView) {
        let unitBox = MeshResource.generateBox(size: SIMD3<Float>(repeating: 1))
        let iconMesh = Self.generateProhibitionIconMesh(radius: 1.0, strokeWidth: 0.16)
        let skyFill = Self.makeTranslucentMaterial(tint: Style.normalFillColor)
        let skyEdge = Self.makeTranslucentMaterial(tint: Style.normalEdgeColor)
        let selFill = Self.makeTranslucentMaterial(tint: Style.selectedFillColor)
        let selEdge = Self.makeTranslucentMaterial(tint: Style.selectedEdgeColor)
        let redFill = Self.makeTranslucentMaterial(tint: Style.coralFillColor)
        let redEdge = Self.makeTranslucentMaterial(tint: Style.coralEdgeColor)
        let iconMat = Self.makeProhibitionMaterial()

        let anchor = AnchorEntity(world: .zero)
        let placed = Entity()
        let labels = Entity()
        anchor.addChild(placed)
        anchor.addChild(labels)

        let preview = Self.makeItemVisual(
            unitBoxMesh: unitBox,
            prohibitionMesh: iconMesh,
            fillMaterial: skyFill,
            edgeMaterial: skyEdge,
            prohibitionMaterial: iconMat
        )
        let splitRenderer = DesignPreviewSplitRenderer(
            unitBoxMesh: unitBox,
            skyBlueFillMaterial: skyFill,
            skyBlueEdgeMaterial: skyEdge,
            coralFillMaterial: redFill,
            coralEdgeMaterial: redEdge
        )
        preview.root.addChild(splitRenderer.root)
        preview.root.isEnabled = false
        anchor.addChild(preview.root)

        arView.scene.addAnchor(anchor)

        self.unitBoxMesh = unitBox
        self.prohibitionMesh = iconMesh
        self.normalFillMaterial = skyFill
        self.normalEdgeMaterial = skyEdge
        self.selectedFillMaterial = selFill
        self.selectedEdgeMaterial = selEdge
        self.coralFillMaterial = redFill
        self.coralEdgeMaterial = redEdge
        self.prohibitionMaterial = iconMat
        self.rootAnchor = anchor
        self.placedContainer = placed
        self.labelsContainer = labels
        self.previewItem = preview
        self.previewSplitRenderer = splitRenderer
    }

    // MARK: - Live preview

    func updatePreview(
        volume: DesignPlacementVolume,
        fitResult: DesignFitResult,
        cameraWorld: SIMD3<Float>,
        cameraUp: SIMD3<Float>
    ) {
        let dimensions = volume.dimensions
        if lastPreviewDimensions != dimensions {
            Self.applyDimensions(dimensions, to: previewItem)
            lastPreviewDimensions = dimensions
        }

        previewItem.root.position = volume.basePosition
        previewItem.root.orientation = simd_quatf(angle: volume.yaw, axis: SIMD3<Float>(0, 1, 0))
        previewItem.root.isEnabled = !isPreviewHidden

        switch fitResult {
        case .valid:
            setPreviewFillMaterial(coral: false)
            previewItem.fill.isEnabled = true
            setEdgesEnabled(true, on: previewItem)
            previewSplitRenderer.hide()
            previewItem.prohibitionIcon.isEnabled = false

        case .blockedWhole:
            applyWholeBlockedPreview(dimensions: dimensions, volume: volume, cameraWorld: cameraWorld, cameraUp: cameraUp)

        case .blockedByWalls(let walls):
            if previewSplitRenderer.showWallSplit(volume: volume, walls: walls) {
                previewItem.fill.isEnabled = false
                setEdgesEnabled(false, on: previewItem)
                showProhibitionIcon(volume: volume, cameraWorld: cameraWorld, cameraUp: cameraUp)
            } else {
                applyWholeBlockedPreview(dimensions: dimensions, volume: volume, cameraWorld: cameraWorld, cameraUp: cameraUp)
            }
        }
    }

    /// Toggles preview visibility without rebuilding; `updatePreview` keeps state current while hidden.
    func setPreviewHidden(_ hidden: Bool) {
        guard hidden != isPreviewHidden else { return }
        isPreviewHidden = hidden
        if hidden {
            previewItem.root.isEnabled = false
        }
    }

    func hidePreview() {
        previewItem.root.isEnabled = false
        previewSplitRenderer.hide()
    }

    private func applyWholeBlockedPreview(
        dimensions: DesignDimensions,
        volume: DesignPlacementVolume,
        cameraWorld: SIMD3<Float>,
        cameraUp: SIMD3<Float>
    ) {
        setPreviewFillMaterial(coral: true)
        previewItem.fill.isEnabled = true
        setEdgesEnabled(false, on: previewItem)
        previewSplitRenderer.showWholeBlockedEdges(dimensions: dimensions)
        showProhibitionIcon(volume: volume, cameraWorld: cameraWorld, cameraUp: cameraUp)
    }

    private func setPreviewFillMaterial(coral: Bool) {
        guard coral != lastPreviewUsingCoralFill else { return }
        lastPreviewUsingCoralFill = coral
        previewItem.fill.model?.materials = [coral ? coralFillMaterial : normalFillMaterial]
    }

    private func setEdgesEnabled(_ enabled: Bool, on visual: RenderedItem) {
        for edge in visual.edges {
            edge.isEnabled = enabled
        }
    }

    private func showProhibitionIcon(
        volume: DesignPlacementVolume,
        cameraWorld: SIMD3<Float>,
        cameraUp: SIMD3<Float>
    ) {
        previewItem.prohibitionIcon.isEnabled = true
        Self.billboardProhibitionIcon(
            previewItem.prohibitionIcon,
            atWorldPosition: volume.center,
            parentYaw: volume.yaw,
            cameraWorld: cameraWorld,
            cameraUp: cameraUp
        )
    }

    // MARK: - Placed items

    func addPlacedItem(_ item: DesignItem, unit: MeasurementUnit) {
        let visual = Self.makeItemVisual(
            unitBoxMesh: unitBoxMesh,
            prohibitionMesh: prohibitionMesh,
            fillMaterial: normalFillMaterial,
            edgeMaterial: normalEdgeMaterial,
            prohibitionMaterial: prohibitionMaterial
        )
        Self.applyDimensions(item.dimensions, to: visual)
        visual.root.position = item.basePosition
        visual.root.orientation = item.worldOrientation
        visual.root.isEnabled = true
        placedContainer.addChild(visual.root)
        attachPlacedItemMetadata(to: visual, for: item, unit: unit)

        let labels = Self.makeEdgeLabelEntities(for: item, unit: unit)
        Self.attachEdgeLabels(labels, to: visual, of: item)
        placedEntries.append(PlacedEntry(item: item, visual: visual, labelEntities: labels))
    }

    /// Rebuilds all placed edge label meshes when Settings' `MeasurementUnit` changes.
    func rebuildLabels(unit: MeasurementUnit) {
        for idx in placedEntries.indices {
            for oldLabel in placedEntries[idx].labelEntities {
                oldLabel.removeFromParent()
            }
            let item = placedEntries[idx].item
            let rebuilt = Self.makeEdgeLabelEntities(for: item, unit: unit)
            Self.attachEdgeLabels(rebuilt, to: placedEntries[idx].visual, of: item)
            placedEntries[idx].labelEntities = rebuilt
            applyAccessibilityComponent(
                to: placedEntries[idx].visual.fill,
                item: item,
                unit: unit,
                isSelected: item.id == selectedItemID
            )
        }
    }

    /// Billboards every placed item's 3 edge labels to face the camera.
    /// Positions are derived from the live visual pose so a drag, twist, or level change
    /// is picked up even if `entry.item` were briefly stale; the labels themselves are
    /// children of the item and already follow its transform.
    func updatePlacedBillboards(cameraWorld: SIMD3<Float>, cameraUp: SIMD3<Float>) {
        guard !placedEntries.isEmpty else { return }
        for entry in placedEntries {
            let segments = Self.worldEdgeLabelSegments(for: entry)
            guard entry.labelEntities.count == segments.count else { continue }
            for (labelRoot, seg) in zip(entry.labelEntities, segments) {
                let labelPos = ARSceneView.Coordinator.measurementLabelWorldPosition(
                    segmentFrom: seg.start,
                    segmentTo: seg.end,
                    cameraWorld: cameraWorld
                )
                labelRoot.setPosition(labelPos, relativeTo: nil)
                let s = ARSceneView.Coordinator.measurementLabelUniformScaleForFixedScreenSize(
                    cameraWorld: cameraWorld,
                    labelWorldPosition: labelPos
                )
                labelRoot.scale = SIMD3<Float>(repeating: s)
                labelRoot.setOrientation(
                    ARSceneView.Coordinator.measurementLabelViewAlignedQuaternion(
                        labelPosition: labelPos,
                        segmentFrom: seg.start,
                        segmentTo: seg.end,
                        cameraWorld: cameraWorld,
                        cameraUpWorld: cameraUp
                    ),
                    relativeTo: nil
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
        entityItemIDMap.removeAll()
        selectedItemID = nil
        isSelectedBlockedTint = false
    }

    // MARK: - Geometry & materials

    private static func makeTranslucentMaterial(tint: UIColor) -> UnlitMaterial {
        var mat = UnlitMaterial()
        mat.color = .init(tint: tint)
        mat.blending = .transparent(opacity: .init(floatLiteral: 1.0))
        return mat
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
        fillMaterial: UnlitMaterial,
        edgeMaterial: UnlitMaterial,
        prohibitionMaterial: UnlitMaterial
    ) -> RenderedItem {
        let root = Entity()
        let fill = ModelEntity(mesh: unitBoxMesh, materials: [fillMaterial])
        root.addChild(fill)

        var edges: [ModelEntity] = []
        edges.reserveCapacity(12)
        for _ in 0..<12 {
            let edge = ModelEntity(mesh: unitBoxMesh, materials: [edgeMaterial])
            root.addChild(edge)
            edges.append(edge)
        }

        let iconRoot = Entity()
        if let prohibitionMesh {
            let iconModel = ModelEntity(mesh: prohibitionMesh, materials: [prohibitionMaterial])
            iconRoot.addChild(iconModel)
        }
        iconRoot.isEnabled = false
        root.addChild(iconRoot)

        return RenderedItem(root: root, fill: fill, edges: edges, prohibitionIcon: iconRoot)
    }

    /// Positions and scales the fill box, 12 edges, and centered prohibition icon for `dimensions`
    /// with the local origin at the center of the base (`Y = 0`) and extending upward to `Y = height`.
    static func applyDimensions(
        _ dimensions: DesignDimensions,
        to visual: RenderedItem,
        edgeMultiplier: Float = 1.0
    ) {
        let w = Float(dimensions.widthMeters)
        let d = Float(dimensions.depthMeters)
        let h = Float(dimensions.heightMeters)
        let halfW = w * 0.5
        let halfD = d * 0.5
        let halfH = h * 0.5

        visual.fill.position = SIMD3<Float>(0, halfH, 0)
        visual.fill.scale = SIMD3<Float>(w, h, d)

        let minDim = min(w, min(d, h))
        let t = DesignEdgeStyle.thickness(for: dimensions, multiplier: edgeMultiplier)

        let xScale = SIMD3<Float>(w + t, t, t)
        let xPositions: [SIMD3<Float>] = [
            SIMD3<Float>(0, 0, halfD), SIMD3<Float>(0, 0, -halfD),
            SIMD3<Float>(0, h, halfD), SIMD3<Float>(0, h, -halfD)
        ]
        let zScale = SIMD3<Float>(t, t, d + t)
        let zPositions: [SIMD3<Float>] = [
            SIMD3<Float>(-halfW, 0, 0), SIMD3<Float>(halfW, 0, 0),
            SIMD3<Float>(-halfW, h, 0), SIMD3<Float>(halfW, h, 0)
        ]
        let yScale = SIMD3<Float>(t, h + t, t)
        let yPositions: [SIMD3<Float>] = [
            SIMD3<Float>(-halfW, halfH, halfD), SIMD3<Float>(halfW, halfH, halfD),
            SIMD3<Float>(-halfW, halfH, -halfD), SIMD3<Float>(halfW, halfH, -halfD)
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

    static func makeEdgeLabelEntities(for item: DesignItem, unit: MeasurementUnit) -> [Entity] {
        item.localEdgeLabelSegments.all.map { seg in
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
        xAxis = simd_length(xAxis) < 1e-5 ? SIMD3<Float>(1, 0, 0) : simd_normalize(xAxis)
        let yAxis = simd_normalize(simd_cross(zAxis, xAxis))
        let worldRot = simd_quatf(simd_float3x3(columns: (xAxis, yAxis, zAxis)))
        let parentRot = simd_quatf(angle: parentYaw, axis: SIMD3<Float>(0, 1, 0))
        icon.orientation = simd_mul(simd_inverse(parentRot), worldRot)
    }

    /// Flat circle-slash mesh in local XY (unit radius, CCW facing `+Z`).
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
