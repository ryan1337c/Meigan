//
//  DesignItemLabelTests.swift
//  MeiganTests
//
//  An item's own dimension labels show only while it is the whole selection, and always give its
//  current size in the current unit, whatever changed while they were hidden.
//

import CoreGraphics
import Foundation
import RealityKit
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignItemLabelTests {
    private let up = SIMD3<Float>(0, 1, 0)

    private func renderer(showing items: [DesignItem]) -> DesignItemRenderer {
        let renderer = DesignItemRenderer(in: ARView(frame: .zero))
        items.forEach(renderer.addPlacedItem)
        return renderer
    }

    /// Text of the labels visible on `item`, in width, depth, height order.
    private func shownLabels(_ item: DesignItem, in renderer: DesignItemRenderer) throws -> [String] {
        let entry = try #require(renderer.placedEntries.first { $0.item.id == item.id })
        return entry.labelEntities.filter { $0.isEnabled && $0.parent === entry.visual.root }.map(\.name)
    }

    private func resized(_ item: DesignItem, _ w: Double, _ d: Double, _ h: Double) throws -> DesignItem {
        item.with(shape: .box(try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))))
    }

    @Test func onlyAnItemSelectedAloneShowsItsLabels() throws {
        let first = try DesignAssemblySamples.box(0.3, 0.2, 0.1, at: .zero)
        let second = try DesignAssemblySamples.box(0.6, 0.5, 0.4, at: [1, 0, 0])
        let renderer = renderer(showing: [first, second])
        #expect(try shownLabels(first, in: renderer).isEmpty)

        renderer.setSelectedItems([first.id])
        #expect(try shownLabels(first, in: renderer) == ["30.0 cm", "20.0 cm", "10.0 cm"])
        #expect(try shownLabels(second, in: renderer).isEmpty)

        renderer.setSelectedItems([first.id, second.id])
        #expect(try shownLabels(first, in: renderer).isEmpty)
        #expect(try shownLabels(second, in: renderer).isEmpty)

        renderer.setSelectedItems([second.id])
        #expect(try shownLabels(second, in: renderer) == ["60.0 cm", "50.0 cm", "40.0 cm"])
        renderer.setSelectedItems([])
        #expect(try shownLabels(second, in: renderer).isEmpty)
    }

    @Test func aPartResizedWithItsAssemblyShowsTheNewSizeOnceSelectedAlone() throws {
        let leg = try DesignAssemblySamples.box(0.1, 0.1, 0.4, at: .zero)
        let top = try DesignAssemblySamples.box(0.6, 0.4, 0.05, at: [0, 0.4, 0])
        let renderer = renderer(showing: [leg, top])
        renderer.setSelectedItems([leg.id, top.id])
        renderer.updatePlacedItem(try resized(leg, 0.2, 0.2, 0.8))
        renderer.updatePlacedItem(try resized(top, 1.2, 0.8, 0.1))
        #expect(try shownLabels(leg, in: renderer).isEmpty)

        renderer.setSelectedItems([leg.id])
        #expect(try shownLabels(leg, in: renderer) == ["20.0 cm", "20.0 cm", "80.0 cm"])
    }

    @Test func labelsFollowTheSelectedItemsSizeAndTheUnit() throws {
        let item = try DesignAssemblySamples.box(0.3, 0.2, 0.1, at: .zero)
        let other = try DesignAssemblySamples.box(0.5, 0.5, 0.5, at: [1, 0, 0])
        let renderer = renderer(showing: [item, other])
        renderer.setSelectedItems([item.id])
        renderer.updatePlacedItem(try resized(item, 0.4, 0.2, 0.1))
        #expect(try shownLabels(item, in: renderer) == ["40.0 cm", "20.0 cm", "10.0 cm"])

        renderer.setLabelUnit(.meters)
        #expect(try shownLabels(item, in: renderer) == ["0.40 m", "0.20 m", "0.10 m"])
        renderer.setSelectedItems([other.id])
        #expect(try shownLabels(other, in: renderer) == ["0.50 m", "0.50 m", "0.50 m"])
    }
}
