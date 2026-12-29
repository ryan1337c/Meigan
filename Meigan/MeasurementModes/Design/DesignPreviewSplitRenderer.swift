//
//  DesignPreviewSplitRenderer.swift
//  Meigan
//
//  Reusable entity pools and prism-mesh builder for Design Mode's blocked preview states:
//  - Whole-box coral-red dashed edges
//  - Exact vertical wall-plane split (sky-blue solid clear half + coral-red dashed blocked half)
//

import Foundation
import RealityKit
import UIKit
import simd

@MainActor
final class DesignPreviewSplitRenderer {
    private enum Style {
        static let dashLengthMeters = DesignEdgeStyle.dashLengthMeters
        static let gapLengthMeters = DesignEdgeStyle.gapLengthMeters
        static let maxDashSegments = 360
    }

    let root = Entity()

    private let unitBoxMesh: MeshResource
    private let skyBlueFillMaterial: UnlitMaterial
    private let skyBlueEdgeMaterial: UnlitMaterial
    private let coralFillMaterial: UnlitMaterial
    private let coralEdgeMaterial: UnlitMaterial

    private let clearPrismFill: ModelEntity
    private let blockedPrismFill: ModelEntity
    private var solidEdgePool: [ModelEntity] = []
    private var dashedEdgePool: [ModelEntity] = []

    private var lastSplitSignature: SplitSignature?
    /// Dashes sit in the part's local space, so moving the preview doesn't lay them out again.
    private var lastWholeBlocked: WholeBlockedLayout?

    private struct WholeBlockedLayout: Equatable {
        let shape: DesignShape
        let totalEdgeLength: Float
    }

    private struct SplitSignature: Equatable {
        let shape: DesignShape
        let clearPoly: [SIMD2<Float>]
        let blockedPolys: [[SIMD2<Float>]]
    }

    init(
        unitBoxMesh: MeshResource,
        skyBlueFillMaterial: UnlitMaterial,
        skyBlueEdgeMaterial: UnlitMaterial,
        coralFillMaterial: UnlitMaterial,
        coralEdgeMaterial: UnlitMaterial
    ) {
        self.unitBoxMesh = unitBoxMesh
        self.skyBlueFillMaterial = skyBlueFillMaterial
        self.skyBlueEdgeMaterial = skyBlueEdgeMaterial
        self.coralFillMaterial = coralFillMaterial
        self.coralEdgeMaterial = coralEdgeMaterial

        let clearFill = ModelEntity()
        DesignItemRenderer.suppressGroundingShadow(on: clearFill)
        clearFill.isEnabled = false
        let blockedFill = ModelEntity()
        DesignItemRenderer.suppressGroundingShadow(on: blockedFill)
        blockedFill.isEnabled = false

        self.clearPrismFill = clearFill
        self.blockedPrismFill = blockedFill

        root.addChild(clearFill)
        root.addChild(blockedFill)
        root.isEnabled = false
    }

    func hide() {
        root.isEnabled = false
        clearPrismFill.isEnabled = false
        blockedPrismFill.isEnabled = false
        disablePool(solidEdgePool, startingAt: 0)
        disablePool(dashedEdgePool, startingAt: 0)
        lastSplitSignature = nil
        lastWholeBlocked = nil
    }

    /// Shows coral-red dashed edges around the full preview shape (fill is handled by the main fill entity).
    /// `totalEdgeLength` covers every part of the preview, so they share one dash budget and spacing.
    func showWholeBlockedEdges(shape: DesignShape, totalEdgeLength: Float) {
        let layout = WholeBlockedLayout(shape: shape, totalEdgeLength: totalEdgeLength)
        guard layout != lastWholeBlocked else { return }
        lastWholeBlocked = layout
        root.isEnabled = true
        clearPrismFill.isEnabled = false
        blockedPrismFill.isEnabled = false
        lastSplitSignature = nil
        disablePool(solidEdgePool, startingAt: 0)

        let thickness = DesignEdgeStyle.thickness(for: shape)
        appendDashedEdges(shape.localEdgeSegments, thickness: thickness, totalLength: totalEdgeLength)
    }

    /// Renders the preview split along one or more `walls`: sky-blue solid clear prism +
    /// coral-red dashed blocked prisms for every past-wall region.
    /// Returns `false` if no valid split is produced (caller falls back to whole blocked).
    @discardableResult
    func showWallSplit(volume: DesignPlacementVolume, walls: [DesignWallPlane]) -> Bool {
        guard let split = DesignCollisionGeometry.splitFootprint(volume: volume, byWalls: walls),
              split.clearPolygon.count >= 3,
              !split.blockedPolygons.isEmpty
        else {
            return false
        }

        root.isEnabled = true
        lastWholeBlocked = nil
        let shape = volume.shape
        let h = shape.localBounds.extents.y
        let thickness = DesignEdgeStyle.thickness(for: shape)

        let signature = SplitSignature(
            shape: shape,
            clearPoly: split.clearPolygon,
            blockedPolys: split.blockedPolygons
        )
        if signature != lastSplitSignature {
            lastSplitSignature = signature
            if let clearMesh = Self.generatePrismsMesh(footprints: [split.clearPolygon], height: h) {
                clearPrismFill.model = ModelComponent(mesh: clearMesh, materials: [skyBlueFillMaterial])
                clearPrismFill.isEnabled = true
            } else {
                clearPrismFill.isEnabled = false
            }
            if let blockedMesh = Self.generatePrismsMesh(footprints: split.blockedPolygons, height: h) {
                blockedPrismFill.model = ModelComponent(mesh: blockedMesh, materials: [coralFillMaterial])
                blockedPrismFill.isEnabled = true
            } else {
                blockedPrismFill.isEnabled = false
            }
        } else {
            clearPrismFill.isEnabled = true
            blockedPrismFill.isEnabled = true
        }

        let originalLocalFootprint: [SIMD2<Float>] = shape.hasCurvedWall
            ? Self.localFootprint(for: volume)
            : []

        // Solid sky-blue edges for the clear prism
        var solidCursor = 0
        for segment in Self.prismEdges(
            footprint: split.clearPolygon,
            height: h,
            omitOriginalVerticals: shape.hasCurvedWall ? originalLocalFootprint : nil
        ) {
            appendSolidEdge(from: segment.start, to: segment.end, thickness: thickness, cursor: &solidCursor)
        }
        disablePool(solidEdgePool, startingAt: solidCursor)

        // Dashed coral-red edges for every blocked prism
        var blockedEdges: [DesignEdgeSegment] = []
        for poly in split.blockedPolygons {
            blockedEdges.append(contentsOf: Self.prismEdges(
                footprint: poly,
                height: h,
                omitOriginalVerticals: shape.hasCurvedWall ? originalLocalFootprint : nil
            ))
        }
        let blockedLength = blockedEdges.reduce(Float(0)) { $0 + simd_distance($1.start, $1.end) }
        appendDashedEdges(blockedEdges, thickness: thickness, totalLength: blockedLength)

        return true
    }

    // MARK: - Pooled edge placement

    private func appendSolidEdge(from a: SIMD3<Float>, to b: SIMD3<Float>, thickness: Float, cursor: inout Int) {
        let delta = b - a
        let len = simd_length(delta)
        guard len > 1e-5 else { return }

        let entity = solidEdgeEntity(at: cursor)
        cursor += 1
        entity.position = (a + b) * 0.5
        entity.orientation = ARSceneView.Coordinator.quatAligningPositiveY(to: delta / len)
        entity.scale = SIMD3<Float>(thickness, len + thickness, thickness)
        entity.isEnabled = true
    }

    /// Distributes dashes across all `segments`, scaling dash/gap stride up when `totalLength` is
    /// large so trailing edges never truncate at `maxDashSegments`.
    private func appendDashedEdges(_ segments: [DesignEdgeSegment], thickness: Float, totalLength: Float) {
        let baseStride = Style.dashLengthMeters + Style.gapLengthMeters
        let scale = max(1.0, (totalLength / Float(Style.maxDashSegments)) / baseStride)
        let dashLen = Style.dashLengthMeters * scale
        let gapLen = Style.gapLengthMeters * scale

        var cursor = 0
        for segment in segments {
            appendDashedEdge(
                from: segment.start,
                to: segment.end,
                thickness: thickness,
                dashLen: dashLen,
                gapLen: gapLen,
                cursor: &cursor
            )
        }
        disablePool(dashedEdgePool, startingAt: cursor)
    }

    private func appendDashedEdge(
        from a: SIMD3<Float>,
        to b: SIMD3<Float>,
        thickness: Float,
        dashLen: Float,
        gapLen: Float,
        cursor: inout Int
    ) {
        let delta = b - a
        let len = simd_length(delta)
        guard len > 1e-5 else { return }

        let dir = delta / len
        let orientation = ARSceneView.Coordinator.quatAligningPositiveY(to: dir)
        var t: Float = 0
        while t < len, cursor < Style.maxDashSegments {
            let segLen = min(dashLen, len - t)
            if segLen < 0.001 { break }
            let entity = dashedEdgeEntity(at: cursor)
            cursor += 1
            entity.position = a + dir * (t + segLen * 0.5)
            entity.orientation = orientation
            entity.scale = SIMD3<Float>(thickness, segLen, thickness)
            entity.isEnabled = true
            t += segLen + gapLen
        }
    }

    private func solidEdgeEntity(at index: Int) -> ModelEntity {
        while solidEdgePool.count <= index {
            let entity = ModelEntity(mesh: unitBoxMesh, materials: [skyBlueEdgeMaterial])
            DesignItemRenderer.suppressGroundingShadow(on: entity)
            entity.isEnabled = false
            root.addChild(entity)
            solidEdgePool.append(entity)
        }
        return solidEdgePool[index]
    }

    private func dashedEdgeEntity(at index: Int) -> ModelEntity {
        while dashedEdgePool.count <= index {
            let entity = ModelEntity(mesh: unitBoxMesh, materials: [coralEdgeMaterial])
            DesignItemRenderer.suppressGroundingShadow(on: entity)
            entity.isEnabled = false
            root.addChild(entity)
            dashedEdgePool.append(entity)
        }
        return dashedEdgePool[index]
    }

    private func disablePool(_ pool: [ModelEntity], startingAt index: Int) {
        guard index < pool.count else { return }
        for i in index..<pool.count {
            pool[i].isEnabled = false
        }
    }

    // MARK: - Prism geometry

    private static func localFootprint(for volume: DesignPlacementVolume) -> [SIMD2<Float>] {
        let baseXZ = SIMD2<Float>(volume.basePosition.x, volume.basePosition.z)
        let axisX2 = SIMD2<Float>(volume.axisX.x, volume.axisX.z)
        let axisZ2 = SIMD2<Float>(volume.axisZ.x, volume.axisZ.z)
        return volume.shape.footprint(at: volume.pose).vertices.map { worldPoint in
            let rel = worldPoint - baseXZ
            return SIMD2<Float>(simd_dot(rel, axisX2), simd_dot(rel, axisZ2))
        }
    }

    private static func prismEdges(
        footprint: [SIMD2<Float>],
        height: Float,
        omitOriginalVerticals: [SIMD2<Float>]? = nil
    ) -> [DesignEdgeSegment] {
        let n = footprint.count
        var edges: [DesignEdgeSegment] = []
        edges.reserveCapacity(n * 3)
        for i in 0..<n {
            let a = footprint[i]
            let b = footprint[(i + 1) % n]
            let aBot = SIMD3<Float>(a.x, 0, a.y)
            let bBot = SIMD3<Float>(b.x, 0, b.y)
            let aTop = SIMD3<Float>(a.x, height, a.y)
            let bTop = SIMD3<Float>(b.x, height, b.y)
            edges.append(DesignEdgeSegment(start: aBot, end: bBot))
            edges.append(DesignEdgeSegment(start: aTop, end: bTop))

            let isOriginalCurvedVertex = omitOriginalVerticals.map { originals in
                originals.contains { simd_distance_squared($0, a) < 1e-8 }
            } ?? false
            if !isOriginalCurvedVertex {
                edges.append(DesignEdgeSegment(start: aBot, end: aTop))
            }
        }
        return edges
    }

    /// Generates one merged mesh containing closed right prisms extruded from `y = 0` to `y = height`.
    private static func generatePrismsMesh(footprints: [[SIMD2<Float>]], height: Float) -> MeshResource? {
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []

        for footprint in footprints {
            let n = footprint.count
            guard n >= 3 else { continue }
            let base = UInt32(positions.count)

            for p in footprint {
                positions.append(SIMD3<Float>(p.x, 0, p.y))       // base ..< base+n: bottom
            }
            for p in footprint {
                positions.append(SIMD3<Float>(p.x, height, p.y))  // base+n ..< base+2n: top
            }

            // Bottom cap (-Y outward) and top cap (+Y outward)
            for i in 1..<(n - 1) {
                indices.append(contentsOf: [base, base + UInt32(i), base + UInt32(i + 1)])
                indices.append(contentsOf: [base + UInt32(n), base + UInt32(n + i + 1), base + UInt32(n + i)])
            }

            // Side walls (outward normals)
            for i in 0..<n {
                let next = (i + 1) % n
                let b0 = base + UInt32(i)
                let b1 = base + UInt32(next)
                let t0 = base + UInt32(n + i)
                let t1 = base + UInt32(n + next)
                indices.append(contentsOf: [b0, t0, t1, b0, t1, b1])
            }
        }

        guard !positions.isEmpty, !indices.isEmpty else { return nil }
        var descriptor = MeshDescriptor(name: "DesignSplitPrism")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [descriptor])
    }
}
