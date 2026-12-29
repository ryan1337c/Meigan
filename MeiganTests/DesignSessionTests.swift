import Foundation
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignSessionTests {
    private func sampleDimensions() throws -> DesignDimensions {
        try #require(DesignDimensions(widthMeters: 1.0, depthMeters: 0.5, heightMeters: 0.75))
    }

    @Test func startsEmptyAndAllowsPlacement() {
        let session = DesignSession()
        #expect(session.items.isEmpty)
        #expect(session.count == 0)
        #expect(session.canPlace)
        #expect(!session.isAtLimit)
    }

    @Test func placesItemsUpToTheLimitAndRejectsOneMore() throws {
        let session = DesignSession()
        let dims = try sampleDimensions()

        for i in 0..<session.maxCount {
            let placed = session.place(
                dimensions: dims,
                basePosition: SIMD3<Float>(Float(i), 0, 0),
                yaw: 0.25,
                planeNormal: SIMD3<Float>(0, 1, 0)
            )
            #expect(placed != nil)
        }

        #expect(session.count == session.maxCount)
        #expect(session.isAtLimit)
        #expect(!session.canPlace)

        let oneMore = session.place(
            dimensions: dims,
            basePosition: SIMD3<Float>(Float(session.maxCount), 0, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        #expect(oneMore == nil)
        #expect(session.count == session.maxCount)
    }

    @Test func clearRemovesAllItemsAndReEnablesPlacement() throws {
        let session = DesignSession(maxCount: 2)
        let dims = try sampleDimensions()

        _ = session.place(dimensions: dims, basePosition: .zero, yaw: 0, planeNormal: SIMD3<Float>(0, 1, 0))
        _ = session.place(dimensions: dims, basePosition: SIMD3<Float>(1, 0, 0), yaw: 0, planeNormal: SIMD3<Float>(0, 1, 0))
        #expect(session.isAtLimit)

        session.clear()

        #expect(session.items.isEmpty)
        #expect(session.count == 0)
        #expect(session.canPlace)
        #expect(!session.isAtLimit)
    }

    @Test func removeDeletesItemByIDAndFreesSlotUnderLimit() throws {
        let session = DesignSession(maxCount: 2)
        let dims = try sampleDimensions()

        let first = try #require(session.place(dimensions: dims, basePosition: .zero, yaw: 0, planeNormal: SIMD3<Float>(0, 1, 0)))
        let second = try #require(session.place(dimensions: dims, basePosition: SIMD3<Float>(1, 0, 0), yaw: 0, planeNormal: SIMD3<Float>(0, 1, 0)))
        #expect(session.isAtLimit)

        let removed = session.remove(id: first.id)
        #expect(removed == first)
        #expect(session.count == 1)
        #expect(session.canPlace)
        #expect(session.item(withID: first.id) == nil)
        #expect(session.item(withID: second.id) == second)
        #expect(session.remove(id: UUID()) == nil)

        let replacement = session.place(dimensions: dims, basePosition: SIMD3<Float>(2, 0, 0), yaw: 0, planeNormal: SIMD3<Float>(0, 1, 0))
        #expect(replacement != nil)
        #expect(session.count == 2)
    }

    @Test func updatingSeveralItemsChangesAllOfThemOrNone() throws {
        let session = DesignSession()
        let dims = try sampleDimensions()
        let up = SIMD3<Float>(0, 1, 0)
        let first = try #require(session.place(dimensions: dims, basePosition: .zero, yaw: 0, planeNormal: up))
        let second = try #require(session.place(dimensions: dims, basePosition: [2, 0, 0], yaw: 0, planeNormal: up))
        let before = session.items

        let movedFirst = first.with(basePosition: [0, 0, 1])
        let movedSecond = second.with(basePosition: [2, 0, 1])
        let missing = DesignItem(dimensions: dims, basePosition: .zero, yaw: 0, planeNormal: up)

        #expect(!session.updateAll([movedFirst, missing]))
        #expect(session.items == before)

        #expect(session.updateAll([movedSecond, movedFirst]))
        #expect(session.items == [movedFirst, movedSecond])
    }

    @Test func updateMutatesItemInPlacePreservingID() throws {
        let session = DesignSession()
        let dims = try sampleDimensions()
        let updatedDims = try #require(DesignDimensions(widthMeters: 1.5, depthMeters: 0.8, heightMeters: 0.6))

        let item = try #require(session.place(dimensions: dims, basePosition: .zero, yaw: 0, planeNormal: SIMD3<Float>(0, 1, 0)))
        let updated = session.update(
            id: item.id,
            dimensions: updatedDims,
            basePosition: SIMD3<Float>(0.5, 0.7, -0.3),
            orientation: DesignOrientation.upright(yaw: .pi / 2),
            planeNormal: SIMD3<Float>(0, 1, 0)
        )

        #expect(updated?.id == item.id)
        #expect(updated?.shape.boundingDimensions == updatedDims)
        #expect(updated?.basePosition == SIMD3<Float>(0.5, 0.7, -0.3))
        #expect(abs((updated?.yaw ?? 0) - .pi / 2) < 1e-5)
        #expect(session.item(withID: item.id) == updated)
        #expect(session.count == 1)

        #expect(session.update(id: UUID(), dimensions: updatedDims, basePosition: .zero, orientation: DesignOrientation.upright(yaw: 0), planeNormal: SIMD3<Float>(0, 1, 0)) == nil)
    }
}
