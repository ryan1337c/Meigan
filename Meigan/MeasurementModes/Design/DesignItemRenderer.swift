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

    final class RenderedItem {
        let root: Entity
        let fill: ModelEntity
        var edges: [ModelEntity]
        var activeEdgeCount: Int
        var usesCustomFillMesh: Bool = false
        /// True while `edges[0]` shows a merged all-edges mesh instead of a unit-box edge.
        var usesMergedEdgeMesh: Bool = false
        var appliedFillShape: DesignShape? = nil
        /// Local edge poses on the box (before any LiDAR display offset).
        var edgeRestLocal: [Transform] = []
        let prohibitionIcon: Entity

        init(root: Entity, fill: ModelEntity, edges: [ModelEntity], prohibitionIcon: Entity) {
            self.root = root
            self.fill = fill
            self.edges = edges
            self.activeEdgeCount = edges.count
            self.prohibitionIcon = prohibitionIcon
        }
    }

    struct PlacedEntry {
        var item: DesignItem
        let visual: RenderedItem
        var labelEntities: [Entity]
    }

    let unitBoxMesh: MeshResource
    let mergedEdgeMeshes = DesignMergedEdgeMeshCache()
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
    private var lastPreviewShape: DesignShape?
    private var lastPreviewUsingCoralFill = false
    var placedEntries: [PlacedEntry] = []
    var entityItemIDMap: [ObjectIdentifier: UUID] = [:]
    var selectedItemIDs: Set<UUID> = []
    var isSelectedBlockedTint = false
    var assemblyOverlay: AssemblyOverlay?
    /// Last camera used to billboard labels, so a freshly selected item can be oriented immediately.
    var lastLabelCameraWorld: SIMD3<Float>?
    var lastLabelCameraUp: SIMD3<Float>?
    /// Side-panel unit used to format dimension labels. Rebuilt only when this changes.
    var labelUnit: DesignInputUnit = .centimeters
    /// User toggle: hides the whole preview root (fill, edges, split pieces, prohibition icon).
    private(set) var isPreviewHidden = false

    init(in arView: ARView) {
        let unitBox = MeshResource.generateBox(size: SIMD3<Float>(repeating: 1))
        let iconMesh = Self.generateProhibitionIconMesh(radius: 1.0, strokeWidth: 0.16)
        let skyFill = Self.makeFillMaterial(tint: Style.normalFillColor)
        let skyEdge = Self.makeEdgeMaterial(tint: Style.normalEdgeColor)
        let selFill = Self.makeFillMaterial(tint: Style.selectedFillColor)
        let selEdge = Self.makeEdgeMaterial(tint: Style.selectedEdgeColor)
        let redFill = Self.makeFillMaterial(tint: Style.coralFillColor)
        let redEdge = Self.makeEdgeMaterial(tint: Style.coralEdgeColor)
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
        let shape = volume.shape
        if lastPreviewShape != shape {
            applyShape(shape, to: previewItem, edgeMaterial: normalEdgeMaterial)
            lastPreviewShape = shape
        }

        previewItem.root.position = volume.renderOrigin
        previewItem.root.orientation = volume.orientation
        previewItem.root.isEnabled = !isPreviewHidden
        applyOverlayEdgeClearance(to: previewItem, cameraWorld: cameraWorld)

        switch fitResult {
        case .valid:
            setPreviewFillMaterial(coral: false)
            previewItem.fill.isEnabled = true
            setEdgesEnabled(true, on: previewItem)
            previewSplitRenderer.hide()
            previewItem.prohibitionIcon.isEnabled = false

        case .blockedWhole:
            applyWholeBlockedPreview(shape: shape, volume: volume, cameraWorld: cameraWorld, cameraUp: cameraUp)

        case .blockedByWalls(let walls):
            if previewSplitRenderer.showWallSplit(volume: volume, walls: walls) {
                previewItem.fill.isEnabled = false
                setEdgesEnabled(false, on: previewItem)
                showProhibitionIcon(volume: volume, cameraWorld: cameraWorld, cameraUp: cameraUp)
            } else {
                applyWholeBlockedPreview(shape: shape, volume: volume, cameraWorld: cameraWorld, cameraUp: cameraUp)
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
        shape: DesignShape,
        volume: DesignPlacementVolume,
        cameraWorld: SIMD3<Float>,
        cameraUp: SIMD3<Float>
    ) {
        setPreviewFillMaterial(coral: true)
        previewItem.fill.isEnabled = true
        setEdgesEnabled(false, on: previewItem)
        previewSplitRenderer.showWholeBlockedEdges(shape: shape)
        showProhibitionIcon(volume: volume, cameraWorld: cameraWorld, cameraUp: cameraUp)
    }

    private func setPreviewFillMaterial(coral: Bool) {
        guard coral != lastPreviewUsingCoralFill else { return }
        lastPreviewUsingCoralFill = coral
        previewItem.fill.model?.materials = [coral ? coralFillMaterial : normalFillMaterial]
    }

    private func setEdgesEnabled(_ enabled: Bool, on visual: RenderedItem) {
        for (index, edge) in visual.edges.enumerated() {
            edge.isEnabled = enabled && index < visual.activeEdgeCount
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
            parentOrientation: volume.orientation,
            cameraWorld: cameraWorld,
            cameraUp: cameraUp
        )
    }

    // MARK: - Placed items

    func addPlacedItem(_ item: DesignItem) {
        let visual = Self.makeItemVisual(
            unitBoxMesh: unitBoxMesh,
            prohibitionMesh: prohibitionMesh,
            fillMaterial: normalFillMaterial,
            edgeMaterial: normalEdgeMaterial,
            prohibitionMaterial: prohibitionMaterial
        )
        applyShape(item.shape, to: visual, edgeMaterial: normalEdgeMaterial)
        visual.root.position = item.renderOrigin
        visual.root.orientation = item.worldOrientation
        visual.root.isEnabled = true
        placedContainer.addChild(visual.root)
        attachPlacedItemMetadata(to: visual, for: item)

        let labels = makeEdgeLabelEntities(for: item)
        Self.attachEdgeLabels(labels, to: visual, of: item)
        Self.setLabelsEnabled(labels, showsOwnLabels(item.id))
        placedEntries.append(PlacedEntry(item: item, visual: visual, labelEntities: labels))
    }

    /// Updates dimension-label text when the Design side-panel unit changes. No-op if unchanged.
    func setLabelUnit(_ unit: DesignInputUnit) {
        guard unit != labelUnit else { return }
        labelUnit = unit
        rebuildLabels()
        rebuildAssemblyLabels()
    }

    /// Rebuilds placed edge label meshes for the current `labelUnit`.
    func rebuildLabels() {
        for idx in placedEntries.indices {
            for oldLabel in placedEntries[idx].labelEntities {
                oldLabel.removeFromParent()
            }
            let item = placedEntries[idx].item
            let rebuilt = makeEdgeLabelEntities(for: item)
            Self.attachEdgeLabels(rebuilt, to: placedEntries[idx].visual, of: item)
            Self.setLabelsEnabled(rebuilt, showsOwnLabels(item.id))
            placedEntries[idx].labelEntities = rebuilt
            applyAccessibilityComponent(
                to: placedEntries[idx].visual.fill,
                item: item,
                isSelected: selectedItemIDs.contains(item.id)
            )
        }
    }

    /// Billboards the selected item's edge labels to face the camera. Unselected
    /// labels stay disabled and are not updated. Positions use the live visual pose
    /// so a drag, twist, or level change is picked up even if `entry.item` were briefly stale.
    func updatePlacedBillboards(cameraWorld: SIMD3<Float>, cameraUp: SIMD3<Float>) {
        lastLabelCameraWorld = cameraWorld
        lastLabelCameraUp = cameraUp
        updateAssemblyBillboards(cameraWorld: cameraWorld, cameraUp: cameraUp)
        guard !placedEntries.isEmpty else { return }
        for entry in placedEntries {
            applyOverlayEdgeClearance(to: entry.visual, cameraWorld: cameraWorld)
            guard showsOwnLabels(entry.item.id) else { continue }
            Self.updateLabelBillboards(entry, cameraWorld: cameraWorld, cameraUp: cameraUp)
        }
    }

    static func updateLabelBillboards(
        _ entry: PlacedEntry,
        cameraWorld: SIMD3<Float>,
        cameraUp: SIMD3<Float>
    ) {
        DesignLabelStyle.updateBillboards(
            labels: entry.labelEntities,
            segments: worldEdgeLabelSegments(for: entry),
            cameraWorld: cameraWorld,
            cameraUp: cameraUp
        )
    }

    static func setLabelsEnabled(_ labels: [Entity], _ enabled: Bool) {
        for label in labels where label.isEnabled != enabled {
            label.isEnabled = enabled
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
        selectedItemIDs = []
        isSelectedBlockedTint = false
        setAssemblyBounds(nil)
    }

    // MARK: - Geometry & materials

    /// Ghost fill. It must not write depth: a placed fill that does hides any preview
    /// edge passing through it, and it also punches the camera image out of the
    /// footprint so the base reads as a solid dark disc.
    static func makeFillMaterial(tint: UIColor) -> UnlitMaterial {
        makeTranslucentMaterial(tint: tint, writesDepth: false)
    }

    /// Wireframe edge. Still reads the scene depth, so real furniture occludes it.
    static func makeEdgeMaterial(tint: UIColor) -> UnlitMaterial {
        makeTranslucentMaterial(tint: tint, writesDepth: true)
    }

    /// RealityKit draws a contact shadow under every model. Design shapes opt out,
    /// the same way Flatten fills do.
    static func suppressGroundingShadow(on entity: ModelEntity) {
        if #available(iOS 18.0, *) {
            entity.components.set(GroundingShadowComponent(castsShadow: false))
        }
    }

    private static func makeTranslucentMaterial(tint: UIColor, writesDepth: Bool) -> UnlitMaterial {
        var mat = UnlitMaterial()
        mat.color = .init(tint: tint)
        mat.blending = .transparent(opacity: .init(floatLiteral: 1.0))
        if #available(iOS 18.0, *) {
            mat.writesDepth = writesDepth
        }
        return mat
    }

    private static func makeProhibitionMaterial() -> UnlitMaterial {
        var mat = makeTranslucentMaterial(tint: Style.prohibitionColor, writesDepth: false)
        if #available(iOS 18.0, *) {
            mat.faceCulling = .none
        }
        return mat
    }

    static func makeItemVisual(
        unitBoxMesh: MeshResource,
        prohibitionMesh: MeshResource?,
        fillMaterial: UnlitMaterial,
        edgeMaterial: UnlitMaterial,
        prohibitionMaterial: UnlitMaterial
    ) -> RenderedItem {
        let root = Entity()
        let fill = ModelEntity(mesh: unitBoxMesh, materials: [fillMaterial])
        suppressGroundingShadow(on: fill)
        root.addChild(fill)

        var edges: [ModelEntity] = []
        edges.reserveCapacity(12)
        for _ in 0..<12 {
            let edge = ModelEntity(mesh: unitBoxMesh, materials: [edgeMaterial])
            suppressGroundingShadow(on: edge)
            root.addChild(edge)
            edges.append(edge)
        }

        let iconRoot = Entity()
        if let prohibitionMesh {
            let iconModel = ModelEntity(mesh: prohibitionMesh, materials: [prohibitionMaterial])
            suppressGroundingShadow(on: iconModel)
            iconRoot.addChild(iconModel)
        }
        iconRoot.isEnabled = false
        root.addChild(iconRoot)

        return RenderedItem(root: root, fill: fill, edges: edges, prohibitionIcon: iconRoot)
    }

    func makeEdgeLabelEntities(for item: DesignItem) -> [Entity] {
        makeEdgeLabelEntities(for: item.shape.localLabelSegments)
    }

    func makeEdgeLabelEntities(for segments: [DesignEdgeSegment]) -> [Entity] {
        segments.map { seg in
            let text = labelUnit.formatForMesh3D(meters: seg.lengthMeters)
            return ARSceneView.Coordinator.makeMeasurementLabelStack(displayText: text)
        }
    }

    private static func billboardProhibitionIcon(
        _ icon: Entity,
        atWorldPosition centerWorld: SIMD3<Float>,
        parentOrientation: simd_quatf,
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
        icon.orientation = simd_mul(simd_inverse(parentOrientation), worldRot)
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
