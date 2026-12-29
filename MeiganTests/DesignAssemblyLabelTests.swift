//
//  DesignAssemblyLabelTests.swift
//  MeiganTests
//
//  The overall labels of a held Design Assembly stay right without help from the AR update loop,
//  which skips them during tracking guides and coaching.
//

import CoreGraphics
import Foundation
import RealityKit
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignAssemblyLabelTests {
    private struct Room {
        let coordinator: ARSceneView.Coordinator
        let renderer: DesignItemRenderer
        let table: [DesignItem]

        @MainActor var labels: [Entity] { renderer.assemblyOverlay?.labelEntities ?? [] }
        @MainActor var state: DesignCoordinatorState { coordinator.designCoordinatorState }
    }

    private func heldTable() throws -> Room {
        let coordinator = ARSceneView.Coordinator.forTesting()
        coordinator.appliedMeasurementModeRaw = ARFooterFeature.design.rawValue
        coordinator.setupDesignPinch()
        let renderer = DesignItemRenderer(in: ARView(frame: .zero))
        coordinator.designCoordinatorState.renderer = renderer
        coordinator.updateDesignPlacedBillboards(camWorld: [0, 1.5, 2], camUp: [0, 1, 0])

        let table = try DesignAssemblySamples.table(at: [0, 0, -1])
        try #require(coordinator.designCoordinatorState.session.place(table))
        table.forEach(renderer.addPlacedItem)
        coordinator.handleDesignSceneHold(hitItemID: table[0].id)
        return Room(coordinator: coordinator, renderer: renderer, table: table)
    }

    @Test func labelsAppearOnHoldAndGoWhenDeselected() throws {
        let room = try heldTable()
        #expect(room.labels.count == 3)
        room.coordinator.handleDesignSceneTap(hitItemID: nil)
        #expect(room.labels.isEmpty)
    }

    @Test func labelsGoWhenTheAssemblyIsCopied() throws {
        let room = try heldTable()
        room.coordinator.copyDesignSelection()
        #expect(room.labels.isEmpty)
    }

    @Test func labelsFollowAMove() throws {
        let room = try heldTable()
        try #require(room.labels.count == 3)
        let before = room.labels.map { $0.position(relativeTo: nil).x }
        let body = try #require(room.state.selectedDragBody())
        room.state.applyChanges(to: body.moved(by: [1, 0, 0]).parts)
        for (label, x) in zip(room.labels, before) {
            #expect(abs(label.position(relativeTo: nil).x - x - 1) < 0.05)
        }
    }

    @Test func labelsShowTheSizeAPinchReached() throws {
        let room = try heldTable()
        let bounds = try #require(room.state.selectedAssemblyBounds())
        #expect(room.state.pinchController?.begin() == true)
        room.state.pinchController?.update(scale: 1.5)
        let grown = DesignInputUnit.centimeters.formatForMesh3D(meters: bounds.meters(.width) * 1.5)
        #expect(room.labels.first?.name == grown)
    }
}
