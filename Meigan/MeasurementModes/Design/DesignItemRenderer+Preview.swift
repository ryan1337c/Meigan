//
//  DesignItemRenderer+Preview.swift
//  Meigan
//
//  The live ghost preview: one reusable visual per part being placed, so moving the preview
//  every frame only changes transforms and materials.
//

import RealityKit
import simd

/// Entities for one part of the live preview, with what they last showed.
@MainActor
final class DesignPreviewPart {
    let visual: DesignItemRenderer.RenderedItem
    let splitRenderer: DesignPreviewSplitRenderer
    var shape: DesignShape?
    /// Combined length of the shape's edges, for spacing dashes evenly across all parts.
    var edgeLength: Float = 0
    var usesCoralFill = false

    init(visual: DesignItemRenderer.RenderedItem, splitRenderer: DesignPreviewSplitRenderer) {
        self.visual = visual
        self.splitRenderer = splitRenderer
        visual.root.addChild(splitRenderer.root)
        visual.root.isEnabled = false
    }

    func hide() {
        guard visual.root.isEnabled || splitRenderer.root.isEnabled else { return }
        visual.root.isEnabled = false
        splitRenderer.hide()
    }
}

extension DesignItemRenderer {
    func updatePreview(
        volumes: [DesignPlacementVolume],
        fitResult: DesignFitResult,
        cameraWorld: SIMD3<Float>,
        cameraUp: SIMD3<Float>
    ) {
        while previewParts.count < volumes.count {
            previewParts.append(makePreviewPart())
        }
        for (part, volume) in zip(previewParts, volumes) {
            show(volume, on: part, cameraWorld: cameraWorld)
        }
        let edgeLength = previewParts.prefix(volumes.count).reduce(0) { $0 + $1.edgeLength }
        for (part, volume) in zip(previewParts, volumes) {
            showFit(fitResult, volume: volume, on: part, totalEdgeLength: edgeLength)
        }
        if !fitResult.isValid {
            showProhibitionIcon(volumes: volumes, cameraWorld: cameraWorld, cameraUp: cameraUp)
        }
        for unused in previewParts.dropFirst(volumes.count) {
            unused.hide()
        }
    }

    func hidePreview() {
        for part in previewParts {
            part.hide()
        }
    }

    func makePreviewPart() -> DesignPreviewPart {
        let part = DesignPreviewPart(
            visual: Self.makeItemVisual(
                unitBoxMesh: unitBoxMesh,
                prohibitionMesh: prohibitionMesh,
                fillMaterial: normalFillMaterial,
                edgeMaterial: normalEdgeMaterial,
                prohibitionMaterial: prohibitionMaterial
            ),
            splitRenderer: DesignPreviewSplitRenderer(
                unitBoxMesh: unitBoxMesh,
                skyBlueFillMaterial: normalFillMaterial,
                skyBlueEdgeMaterial: normalEdgeMaterial,
                coralFillMaterial: coralFillMaterial,
                coralEdgeMaterial: coralEdgeMaterial
            )
        )
        rootAnchor.addChild(part.visual.root)
        return part
    }

    // MARK: - Private

    private func show(_ volume: DesignPlacementVolume, on part: DesignPreviewPart, cameraWorld: SIMD3<Float>) {
        let visual = part.visual
        if part.shape != volume.shape {
            applyShape(volume.shape, to: visual, edgeMaterial: normalEdgeMaterial)
            part.shape = volume.shape
            part.edgeLength = volume.shape.localEdgeSegments.reduce(0) { $0 + simd_distance($1.start, $1.end) }
        }

        visual.root.position = volume.renderOrigin
        visual.root.orientation = volume.orientation
        visual.root.isEnabled = !isPreviewHidden
        applyOverlayEdgeClearance(to: visual, cameraWorld: cameraWorld)
    }

    /// Everything but the prohibition icon, which is shared by all parts.
    private func showFit(
        _ fitResult: DesignFitResult,
        volume: DesignPlacementVolume,
        on part: DesignPreviewPart,
        totalEdgeLength: Float
    ) {
        let visual = part.visual
        visual.prohibitionIcon.isEnabled = false

        switch fitResult {
        case .valid:
            setFillMaterial(coral: false, on: part)
            visual.fill.isEnabled = true
            setEdgesEnabled(true, on: visual)
            part.splitRenderer.hide()

        case .blockedWhole:
            showWholeBlocked(part, shape: volume.shape, totalEdgeLength: totalEdgeLength)

        case .blockedByWalls(let walls):
            if part.splitRenderer.showWallSplit(volume: volume, walls: walls) {
                visual.fill.isEnabled = false
                setEdgesEnabled(false, on: visual)
            } else {
                showWholeBlocked(part, shape: volume.shape, totalEdgeLength: totalEdgeLength)
            }
        }
    }

    private func showWholeBlocked(_ part: DesignPreviewPart, shape: DesignShape, totalEdgeLength: Float) {
        setFillMaterial(coral: true, on: part)
        part.visual.fill.isEnabled = true
        setEdgesEnabled(false, on: part.visual)
        part.splitRenderer.showWholeBlockedEdges(shape: shape, totalEdgeLength: totalEdgeLength)
    }

    private func setFillMaterial(coral: Bool, on part: DesignPreviewPart) {
        guard coral != part.usesCoralFill else { return }
        part.usesCoralFill = coral
        part.visual.fill.model?.materials = [coral ? coralFillMaterial : normalFillMaterial]
    }

    private func setEdgesEnabled(_ enabled: Bool, on visual: RenderedItem) {
        for (index, edge) in visual.edges.enumerated() {
            edge.isEnabled = enabled && index < visual.activeEdgeCount
        }
    }

    /// One icon for the whole preview, on its largest part.
    private func showProhibitionIcon(
        volumes: [DesignPlacementVolume],
        cameraWorld: SIMD3<Float>,
        cameraUp: SIMD3<Float>
    ) {
        func size(_ volume: DesignPlacementVolume) -> Float {
            volume.halfWidth * volume.halfHeight * volume.halfDepth
        }
        guard let (part, volume) = zip(previewParts, volumes).max(by: { size($0.1) < size($1.1) }) else { return }
        part.visual.prohibitionIcon.isEnabled = true
        Self.billboardProhibitionIcon(
            part.visual.prohibitionIcon,
            atWorldPosition: volume.center,
            parentOrientation: volume.orientation,
            cameraWorld: cameraWorld,
            cameraUp: cameraUp
        )
    }
}
