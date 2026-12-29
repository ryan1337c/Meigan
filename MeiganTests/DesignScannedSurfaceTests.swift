//
//  DesignScannedSurfaceTests.swift
//  MeiganTests
//
//  Contact with scanned surfaces: items reach the ones above them, and are never blocked by
//  the uneven one they stand on.
//

import Foundation
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignScannedSurfaceTests {
    private let up = SIMD3<Float>(0, 1, 0)
    private let undersideY: Float = 0.5
    private let tolerance: Float = 0.0005

    private func room(undersideY: Float? = 0.5, floorBump: Float = 0.014) -> ScannedRoom {
        var room = ScannedRoom()
        room.addUnevenFloor(bump: floorBump)
        if let undersideY { room.addSurface { _ in undersideY } }
        return room
    }

    // MARK: - Surfaces above

    @Test(arguments: ScannedRoomShape.allCases)
    func growingReachesTheSurfaceAbove(shape: ScannedRoomShape) {
        let grown = DesignAssemblyGeometry.resize(shape.item(), to: shape.shape(size: 2), fit: room().fit)
        #expect(abs(undersideY - grown.highestY) <= tolerance)
        #expect(abs(grown.lowestY) < 1e-4)
    }

    @Test func pinchingReachesTheSurfaceAbove() throws {
        for shape in ScannedRoomShape.allCases {
            let scaled = DesignAssemblyGeometry.scale(DesignRigidBody(shape.item()), to: 5, fit: room().fit)
            #expect(abs(undersideY - scaled.body.lead.highestY) <= tolerance, "\(shape)")
        }
        // A ball on a round pedestal.
        let pedestal = item(try cylinder(0.1, 0.2), at: .zero)
        let ball = item(try sphere(0.1), at: SIMD3(0, 0.2, 0))
        let body = try #require(DesignRigidBody(parts: [pedestal, ball], leadID: pedestal.id))
        let scaled = DesignAssemblyGeometry.scale(body, to: 5, fit: room().fit)
        #expect(abs(undersideY - scaled.body.parts[1].highestY) <= tolerance)
    }

    @Test func assemblyHeightReachesTheSurfaceAbove() throws {
        let leg = item(try cylinder(0.1, 0.3), at: .zero)
        let top = item(try cylinder(0.4, 0.03), at: SIMD3(0, 0.3, 0))
        let parts = [leg, top]
        let resized = DesignAssemblyGeometry.resize(
            .height, of: parts, contacts: DesignAssemblyContacts(parts: parts),
            layout: DesignAssemblyLayout(parts: parts, touchedItemID: leg.id), to: 2, fit: room().fit
        )
        #expect(abs(undersideY - resized[1].highestY) <= tolerance)
        #expect(resized[1].shape == top.shape)
    }

    @Test func draggingGoesUnderASurfaceTheItemFitsUnder() throws {
        for (undersideY, fits) in [(Float(0.305), true), (Float(0.29), false)] {
            var room = ScannedRoom()
            room.addUnevenFloor(bump: 0.014)
            room.addSurface(center: SIMD2(0, 0), halfSize: 0.3) { _ in undersideY }
            let dragged = drag(item(try cylinder(0.1, 0.3), at: SIMD3(0.5, 0, 0)), toX: 0, in: room)
            #expect(abs(dragged.lowestY) < 1e-4)
            if fits {
                #expect(abs(dragged.basePosition.x) < 0.001)
            } else {
                #expect(dragged.basePosition.x >= 0.34)
            }
        }
    }

    @Test(arguments: ScannedRoomShape.allCases)
    func aPoseIsAllowedRightUpToTheSurfaceAbove(shape: ScannedRoomShape) {
        // Rotating and previewing check one pose at a time.
        let item = shape.item()
        let template = DesignPlacementTemplate(copying: item)
        for heading: Float in [0, 0.5, 2] {
            let previewed = template.items(on: .zero, heading: heading, planeNormal: up)[0]
            #expect(room(undersideY: previewed.highestY + 0.001).isClear(previewed))
            #expect(!room(undersideY: previewed.highestY - 0.001).isClear(previewed))
        }
        for degrees: Float in [30, 60] {
            let turn = simd_quatf(angle: degrees * .pi / 180, axis: SIMD3(1, 0, 0))
            let turned = item.reoriented(to: turn * item.orientation, contactY: 0)
            #expect(room(undersideY: turned.highestY + 0.001).isClear(turned))
            // A turned sphere's lowest point is found by sampling, so its height is slightly rough.
            #expect(!room(undersideY: turned.highestY - 0.003).isClear(turned))
        }
    }

    // MARK: - The surface below

    @Test(arguments: ScannedRoomShape.allCases)
    func anUnevenFloorNeverBlocksWhatStandsOnIt(shape: ScannedRoomShape) {
        let room = room(undersideY: nil)
        let item = shape.item()
        #expect(room.isClear(item))
        let target = shape.shape(size: 0.7)
        #expect(DesignAssemblyGeometry.resize(item, to: target, fit: room.fit).shape == target)
        #expect(DesignAssemblyGeometry.scale(DesignRigidBody(item), to: 2.5, fit: room.fit).factor == 2.5)
        #expect(abs(drag(item, toX: -0.3, in: room).basePosition.x + 0.3) < 0.001)
    }

    @Test func aFloorThatRisesUnderACurvedSideStillDoesNotBlock() throws {
        // 2 cm high at 9 cm out, where the underside of the ball is only about 1 cm up.
        var room = ScannedRoom()
        room.addSurface { point in min(0.02, simd_length(point) * 0.22) }
        let ball = item(try sphere(0.5), at: .zero)
        #expect(room.isClear(ball))
        // The same with a surface just above it.
        room.addSurface { _ in 0.502 }
        #expect(room.isClear(ball))
    }

    // MARK: - Still blocked

    @Test func scannedObjectsStillBlockWhatReachesIntoThem() throws {
        var table = ScannedRoom()
        table.addUnevenFloor(bump: 0.014)
        table.addSurface { _ in 0.15 }
        for shape in ScannedRoomShape.allCases {
            #expect(!table.isClear(shape.item()), "\(shape)")
        }
        // A thin board leaning through the table, whose raised copy meets different triangles.
        for degrees: Float in [10, 20, 45, 80] {
            let board = item(.box(try #require(DesignDimensions(widthMeters: 1, depthMeters: 0.1, heightMeters: 0.016))), at: .zero)
                .reoriented(to: simd_quatf(angle: degrees * .pi / 180, axis: SIMD3(0, 0, 1)), contactY: 0)
            #expect(!table.isClear(board), "\(degrees)°")
        }
    }

    @Test(arguments: ScannedRoomShape.allCases)
    func aScannedWallStillStopsItemsAtTheirSides(shape: ScannedRoomShape) {
        let item = shape.item()
        let furthest = item.shape.collisionVolume(at: item.pose).convexParts.flatMap(\.vertices).map(\.x).max() ?? 0
        for (offset, isClear) in [(Float(0.001), true), (Float(-0.004), false)] {
            var room = ScannedRoom()
            room.addWall(x: furthest + offset)
            #expect(room.isClear(item) == isClear)
        }
    }

    @Test func aScannedWallStopsABoardLyingFlatThatIsLowerThanTheMargin() throws {
        // 1 cm thick once laid on its side.
        let board = item(.box(try #require(DesignDimensions(widthMeters: 0.2, depthMeters: 0.01, heightMeters: 0.4))), at: .zero)
            .reoriented(to: simd_quatf(angle: .pi / 2, axis: SIMD3(1, 0, 0)), contactY: 0)
        #expect(board.highestY < 0.011)
        for (x, isClear) in [(Float(0.101), true), (Float(0.09), false)] {
            var room = ScannedRoom()
            room.addWall(x: x)
            #expect(room.isClear(board) == isClear)
        }
    }

    // MARK: - Helpers

    private func item(_ shape: DesignShape, at base: SIMD3<Float>) -> DesignItem {
        DesignItem(shape: shape, basePosition: base, yaw: 0, planeNormal: up)
    }

    private func cylinder(_ diameter: Double, _ height: Double) throws -> DesignShape {
        .cylinder(try #require(DesignCylinderDimensions(diameterMeters: diameter, heightMeters: height)))
    }

    private func sphere(_ diameter: Double) throws -> DesignShape {
        .sphere(try #require(DesignSphereDimensions(diameterMeters: diameter)))
    }

    /// Slides `start` along the floor in small steps, as a finger does.
    private func drag(_ start: DesignItem, toX x: Float, in room: ScannedRoom) -> DesignItem {
        let floor = DesignSupportSurface(
            id: .plane(UUID()), heightY: 0, normal: up,
            footprint: DesignXZPolygon.rectangle(centerX: 0, centerZ: 0, width: 10, depth: 10, yaw: 0)
        )
        var engine = DesignDragEngine()
        var item = engine.begin(item: start, planeHit: start.basePosition, worldSupports: [floor])
        let frames = 60
        for frame in 1...frames {
            let targetX = start.basePosition.x + (x - start.basePosition.x) * Float(frame) / Float(frames)
            let camera = SIMD3<Float>(targetX, 1.4, 1.5)
            let target = DesignDragTarget(
                rayOrigin: camera,
                rayDirection: simd_normalize(SIMD3(targetX, 0, start.basePosition.z) - camera),
                grabOffsetXZ: engine.grabOffsetXZ,
                fallbackXZ: SIMD2(targetX, start.basePosition.z)
            )
            let result = engine.step(
                item: item, target: target, now: 1 + Double(frame) / 60, worldSupports: [floor], walls: [], otherItems: [],
                isRoughlyValid: { _, _ in true },
                isFullyValid: { volume, _ in room.isClear(volume) }
            )
            item = item.with(basePosition: result.basePosition, planeNormal: result.planeNormal)
        }
        return item
    }
}
