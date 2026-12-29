//
//  DesignAssemblyChangeTests.swift
//  MeiganTests
//
//  The selection as one draggable body, and changes that reach every part or none.
//

import Foundation
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignAssemblyChangeTests {
    private func place(
        _ w: Double, _ d: Double, _ h: Double,
        at base: SIMD3<Float>,
        in state: DesignCoordinatorState
    ) throws -> DesignItem {
        let dimensions = try #require(DesignDimensions(widthMeters: w, depthMeters: d, heightMeters: h))
        return try #require(
            state.session.place(dimensions: dimensions, basePosition: base, yaw: 0, planeNormal: [0, 1, 0])
        )
    }

    @Test func aHeldAssemblyIsDraggedAsOneAndItsPartsAreNotObstacles() throws {
        let state = DesignCoordinatorState()
        let leg = try place(0.05, 0.05, 0.7, at: [0, 0, 0], in: state)
        let top = try place(1, 1, 0.04, at: [0, 0.7, 0], in: state)
        let chair = try place(0.4, 0.4, 0.5, at: [2, 0, 0], in: state)
        #expect(state.selectedDragBody() == nil)

        state.selectionController.selectAssembly(touching: top.id, in: state.session.items)
        let body = try #require(state.selectedDragBody())
        #expect(body.lead == top)
        #expect(Set(body.parts.map(\.id)) == [leg.id, top.id])
        #expect(state.unselectedItems == [chair])

        state.selectionController.select(chair.id)
        #expect(state.selectedDragBody() == DesignDragBody(chair))
        #expect(state.unselectedItems == [leg, top])
    }

    @Test func pushingAgainstAnItemAddsItOnlyAtTheNextHold() throws {
        let state = DesignCoordinatorState()
        let leg = try place(0.05, 0.05, 0.7, at: [0, 0, 0], in: state)
        let top = try place(1, 1, 0.04, at: [0, 0.7, 0], in: state)
        let cabinet = try place(0.5, 0.5, 1, at: [2, 0, 0], in: state)
        state.selectionController.selectAssembly(touching: top.id, in: state.session.items)

        let body = try #require(state.selectedDragBody())
        // Top edge flush against the cabinet's side at x = 1.75.
        #expect(state.applyChanges(to: body.moved(by: [1.25, 0, 0]).parts))
        #expect(state.selectionController.selectedItemIDs == [leg.id, top.id])
        #expect(state.unselectedItems == [cabinet])

        state.selectionController.selectAssembly(touching: top.id, in: state.session.items)
        #expect(state.selectionController.selectedItemIDs == [leg.id, top.id, cabinet.id])
    }

    @Test func aChangeReachesEveryPartOrNone() throws {
        let state = DesignCoordinatorState()
        let leg = try place(0.05, 0.05, 0.7, at: [0, 0, 0], in: state)
        let top = try place(1, 1, 0.04, at: [0, 0.7, 0], in: state)
        state.selectionController.selectAssembly(touching: top.id, in: state.session.items)
        let moved = try #require(state.selectedDragBody()).moved(by: [0, 0, 1])

        #expect(state.applyChanges(to: moved.parts))
        #expect(state.session.item(withID: leg.id)?.basePosition == [0, 0, 1])
        #expect(state.session.item(withID: top.id)?.basePosition == [0, 0.7, 1])

        // A part that is gone stops the rest from moving without it.
        state.session.remove(id: leg.id)
        let remaining = state.session.items
        #expect(!state.applyChanges(to: moved.moved(by: [0, 0, 1]).parts))
        #expect(state.session.items == remaining)
        #expect(state.selectedDragBody() == nil)
    }
}
