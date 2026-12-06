//
//  DesignOverlayRenderTests.swift
//  MeiganTests
//
//  Preview edges stay visible through a placed fill, and design models do not
//  drop a contact shadow. Safe to delete.
//

import RealityKit
import Testing
import UIKit
@testable import Meigan

@MainActor
struct DesignOverlayRenderTests {
    @Test func fillDoesNotWriteDepthSoPreviewEdgesStayVisible() {
        let fill = DesignItemRenderer.makeFillMaterial(tint: DesignItemRenderer.Style.normalFillColor)
        let edge = DesignItemRenderer.makeEdgeMaterial(tint: DesignItemRenderer.Style.coralEdgeColor)

        #expect(fill.writesDepth == false)
        #expect(fill.readsDepth == true)
        #expect(edge.writesDepth == true)
        #expect(edge.readsDepth == true)
    }

    @Test func placedAndPreviewModelsDoNotCastAGroundingShadow() {
        let mesh = MeshResource.generateBox(size: 1)
        let fill = DesignItemRenderer.makeFillMaterial(tint: .white)
        let edge = DesignItemRenderer.makeEdgeMaterial(tint: .red)
        let visual = DesignItemRenderer.makeItemVisual(
            unitBoxMesh: mesh,
            prohibitionMesh: nil,
            fillMaterial: fill,
            edgeMaterial: edge,
            prohibitionMaterial: fill
        )

        #expect(visual.fill.components[GroundingShadowComponent.self]?.castsShadow == false)
        #expect(visual.edges.count == 12)
        for edgeEntity in visual.edges {
            #expect(edgeEntity.components[GroundingShadowComponent.self]?.castsShadow == false)
        }
    }
}
