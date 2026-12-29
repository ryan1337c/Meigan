//
//  ScannedRoom.swift
//  MeiganTests
//
//  Surfaces made of small triangles, like the ones LiDAR scanning produces, checked the way the
//  LiDAR checker does. ARKit's own mesh anchors can't be created in a test.
//

import Foundation
import simd
@testable import Meigan

@MainActor
struct ScannedRoom {
    /// About the size of ARKit's scanned triangles.
    private static let defaultCellMeters: Float = 0.04

    private let cellMeters: Float
    private(set) var meshes: [DesignMeshTriangles] = []
    private var vertices: [SIMD3<Float>] = []

    init(cellMeters: Float = defaultCellMeters) {
        self.cellMeters = cellMeters
    }

    /// Horizontal surface centred on `center`; `height` gives its height at each corner.
    mutating func addSurface(
        center: SIMD2<Float> = .zero,
        halfSize: Float = 0.6,
        height: (SIMD2<Float>) -> Float
    ) {
        add(center: center, halfSize: halfSize) { SIMD3($0.x, height($0), $0.y) }
    }

    /// Vertical surface facing along x, standing on the floor.
    mutating func addWall(x: Float, halfSize: Float = 0.6) {
        add(center: SIMD2(halfSize, 0), halfSize: halfSize) { SIMD3(x, $0.x, $0.y) }
    }

    /// Floor at height 0 with bumps of up to `bump`.
    mutating func addUnevenFloor(bump: Float) {
        let size = cellMeters
        addSurface { point in
            let cell = SIMD2<Int>(Int((point.x / size).rounded()), Int((point.y / size).rounded()))
            return (cell.x + cell.y).isMultiple(of: 2) ? bump : 0
        }
    }

    func isClear(_ volume: DesignPlacementVolume, placedItems: [DesignItem] = []) -> Bool {
        guard DesignCollisionGeometry.evaluateWallsAndPlacedItems(volume: volume, walls: [], placedItems: placedItems).isValid
        else { return false }
        return DesignSceneMeshCheck(volume: volume, placedItems: placedItems)?.firstHit(in: meshes) == nil
    }

    /// True if the item's own collision volume meets a triangle, ignoring every rule about supports.
    func touches(_ item: DesignItem) -> Bool {
        let volume = item.shape.collisionVolume(at: item.pose)
        return stride(from: 0, to: vertices.count, by: 3).contains {
            DesignCollisionGeometry.volumeIntersectsTriangle(volume, vertices[$0], vertices[$0 + 1], vertices[$0 + 2])
        }
    }

    func isClear(_ item: DesignItem) -> Bool { isClear(DesignPlacementVolume(item: item)) }

    var fit: DesignAssemblyFit {
        DesignAssemblyFit(isClear: { item in MainActor.assumeIsolated { isClear(item) } }, overlapDepths: { _ in [] })
    }

    private mutating func add(center: SIMD2<Float>, halfSize: Float, corner: (SIMD2<Float>) -> SIMD3<Float>) {
        let count = Int((2 * halfSize / cellMeters).rounded(.up))
        func point(_ i: Int, _ j: Int) -> SIMD3<Float> {
            corner(center + SIMD2(Float(i), Float(j)) * cellMeters - halfSize)
        }
        var vertices: [SIMD3<Float>] = []
        for i in 0..<count {
            for j in 0..<count {
                let (a, b, c, d) = (point(i, j), point(i + 1, j), point(i + 1, j + 1), point(i, j + 1))
                vertices += [a, b, c, a, c, d]
            }
        }
        self.vertices += vertices
        meshes.append(DesignMeshTriangles(vertices: vertices, sourceFaceCount: vertices.count / 3))
    }
}

/// Every kind of Design Item that used to stop short of a surface above it, plus the upright box
/// that didn't.
enum ScannedRoomShape: String, CaseIterable {
    case uprightBox, cylinder, cone, pyramid, prism, sphere, tiltedBox, tiltedCylinder, standingRing

    /// Standing on the floor at the origin, between 20 and 30 cm tall.
    @MainActor
    func item() -> DesignItem {
        DesignItem(shape: shape(size: 0.2), basePosition: .zero, yaw: 0.3, planeNormal: SIMD3(0, 1, 0))
            .reoriented(to: orientation, contactY: 0)
    }

    /// The same shape with the dimension that makes it taller set to `size` metres.
    @MainActor
    func shape(size: Double) -> DesignShape {
        switch self {
        case .uprightBox, .tiltedBox:
            return .box(DesignDimensions(widthMeters: 0.1, depthMeters: 0.1, heightMeters: size)!)
        case .cylinder, .tiltedCylinder:
            return .cylinder(DesignCylinderDimensions(diameterMeters: 0.1, heightMeters: size)!)
        case .cone:
            return DesignShapeCatalog.entry(for: .cone).defaultShape.with(.height, size)
        case .pyramid:
            return DesignShapeCatalog.entry(for: .squarePyramid).defaultShape.with(.height, size)
        case .prism:
            return .triangularPrism(DesignTriangularPrismDimensions(widthMeters: 0.1, heightMeters: size, lengthMeters: 0.1)!)
        case .sphere:
            return .sphere(DesignSphereDimensions(diameterMeters: size)!)
        case .standingRing:
            return .torus(DesignTorusDimensions(outerDiameterMeters: size, tubeDiameterMeters: 0.04)!)
        }
    }

    private var orientation: simd_quatf {
        switch self {
        case .tiltedBox, .tiltedCylinder: return DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 20, 15, 25))
        case .standingRing: return DesignOrientation.quaternion(from: DesignEulerAngles(degrees: 90, 0, 0))
        default: return DesignOrientation.upright(yaw: 0.3)
        }
    }
}

private extension DesignShape {
    func with(_ parameter: DesignShapeParameterID, _ value: Double) -> DesignShape {
        updatingParameter(id: parameter, value: value)!
    }
}

extension DesignItem {
    /// Height of the highest point of the item's collision volume.
    var highestY: Float {
        shape.collisionVolume(at: pose).convexParts.flatMap(\.vertices).map(\.y).max() ?? lowestY
    }
}
