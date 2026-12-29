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
    var usesCoralFill = false

    init(visual: DesignItemRenderer.RenderedItem, splitRenderer: DesignPreviewSplitRenderer) {
        self.visual = visual
        self.splitRenderer = splitRenderer
        visual.root.addChild(splitRenderer.root)
        visual.root.isEnabled = false
    }

    func hide() {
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
            update(part, volume: volume, fitResult: fitResult, cameraWorld: cameraWorld, cameraUp: cameraUp)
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

    private func update(
        _ part: DesignPreviewPart,
        volume: DesignPlacementVolume,
        fitResult: DesignFitResult,
        cameraWorld: SIMD3<Float>,
        cameraUp: SIMD3<Float>
    ) {
        let visual = part.visual
        if part.shape != volume.shape {
            applyShape(volume.shape, to: visual, edgeMaterial: normalEdgeMaterial)
            part.shape = volume.shape
        }

        visual.root.position = volume.renderOrigin
        visual.root.orientation = volume.orientation
        visual.root.isEnabled = !isPreviewHidden
        applyOverlayEdgeClearance(to: visual, cameraWorld: cameraWorld)

        switch fitResult {
        case .valid:
            setFillMaterial(coral: false, on: part)
            visual.fill.isEnabled = true
            setEdgesEnabled(true, on: visual)
            part.splitRenderer.hide()
            visual.prohibitionIcon.isEnabled = false

        case .blockedWhole:
            showWholeBlocked(part, volume: volume, cameraWorld: cameraWorld, cameraUp: cameraUp)

        case .blockedByWalls(let walls):
            if part.splitRenderer.showWallSplit(volume: volume, walls: walls) {
                visual.fill.isEnabled = false
                setEdgesEnabled(false, on: visual)
                showProhibitionIcon(on: visual, volume: volume, cameraWorld: cameraWorld, cameraUp: cameraUp)
            } else {
                showWholeBlocked(part, volume: volume, cameraWorld: cameraWorld, cameraUp: cameraUp)
            }
        }
    }

    private func showWholeBlocked(
        _ part: DesignPreviewPart,
        volume: DesignPlacementVolume,
        cameraWorld: SIMD3<Float>,
        cameraUp: SIMD3<Float>
    ) {
        setFillMaterial(coral: true, on: part)
        part.visual.fill.isEnabled = true
        setEdgesEnabled(false, on: part.visual)
        part.splitRenderer.showWholeBlockedEdges(shape: volume.shape)
        showProhibitionIcon(on: part.visual, volume: volume, cameraWorld: cameraWorld, cameraUp: cameraUp)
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

    private func showProhibitionIcon(
        on visual: RenderedItem,
        volume: DesignPlacementVolume,
        cameraWorld: SIMD3<Float>,
        cameraUp: SIMD3<Float>
    ) {
        visual.prohibitionIcon.isEnabled = true
        Self.billboardProhibitionIcon(
            visual.prohibitionIcon,
            atWorldPosition: volume.center,
            parentOrientation: volume.orientation,
            cameraWorld: cameraWorld,
            cameraUp: cameraUp
        )
    }
}
