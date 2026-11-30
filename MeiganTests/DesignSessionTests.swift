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

    @Test func placesItemsUpToMaxCountAndRejectsEleventh() throws {
        let session = DesignSession(maxCount: 10)
        let dims = try sampleDimensions()

        for i in 0..<10 {
            let placed = session.place(
                dimensions: dims,
                basePosition: SIMD3<Float>(Float(i), 0, 0),
                yaw: 0.25,
                planeNormal: SIMD3<Float>(0, 1, 0)
            )
            #expect(placed != nil)
        }

        #expect(session.count == 10)
        #expect(session.isAtLimit)
        #expect(!session.canPlace)

        let eleventh = session.place(
            dimensions: dims,
            basePosition: SIMD3<Float>(10, 0, 0),
            yaw: 0,
            planeNormal: SIMD3<Float>(0, 1, 0)
        )
        #expect(eleventh == nil)
        #expect(session.count == 10)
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
}
