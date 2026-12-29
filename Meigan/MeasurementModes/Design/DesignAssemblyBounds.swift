//
//  DesignAssemblyBounds.swift
//  Meigan
//
//  Overall size of a Design Assembly: a level box around every part, turned to the touched
//  item's heading. Pure geometry with no RealityKit or ARKit dependency.
//

import Foundation
import simd

nonisolated struct DesignAssemblyBounds: Equatable, Sendable {
    let baseCenter: SIMD3<Float>
    let yaw: Float
    /// Overall width, height and depth along the assembly's own axes, in metres.
    let extents: SIMD3<Float>

    /// An overall dimension without the rounding noise of world coordinates (whole micrometres), so a
    /// size that was reached compares equal to the one asked for.
    func meters(_ dimension: DesignAssemblyDimension) -> Double {
        let micrometersPerMeter = 1_000_000.0
        return (Double(extent(along: dimension)) * micrometersPerMeter).rounded() / micrometersPerMeter
    }

    /// World direction in which `dimension` is measured.
    func axis(of dimension: DesignAssemblyDimension) -> SIMD3<Float> {
        let rotation = DesignOrientation.upright(yaw: yaw)
        switch dimension {
        case .width: return simd_act(rotation, SIMD3<Float>(1, 0, 0))
        case .depth: return simd_act(rotation, SIMD3<Float>(0, 0, 1))
        case .height: return SIMD3<Float>(0, 1, 0)
        }
    }

    /// Where the box begins and ends along `axis(of:)`.
    func interval(along dimension: DesignAssemblyDimension) -> ClosedRange<Float> {
        if dimension == .height { return baseCenter.y...(baseCenter.y + extents.y) }
        let middle = simd_dot(baseCenter, axis(of: dimension))
        let half = extent(along: dimension) / 2
        return (middle - half)...(middle + half)
    }

    /// `nil` if `touchedItemID` isn't one of `items`.
    init?(items: [DesignItem], touchedItemID: UUID) {
        guard let touched = items.first(where: { $0.id == touchedItemID }) else { return nil }
        self.init(items: items, yaw: touched.yaw)
    }

    /// A box around `items` turned to `yaw`; `nil` if there are none.
    init?(items: [DesignItem], yaw: Float) {
        guard !items.isEmpty else { return nil }
        let toAssembly = DesignOrientation.upright(yaw: -yaw)

        var lower = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var upper = -lower
        for item in items {
            for point in Self.outlinePoints(of: item, toAssembly: toAssembly) {
                lower = simd_min(lower, point)
                upper = simd_max(upper, point)
            }
        }

        let base = SIMD3<Float>((lower.x + upper.x) / 2, lower.y, (lower.z + upper.z) / 2)
        self.yaw = yaw
        self.extents = upper - lower
        self.baseCenter = simd_act(DesignOrientation.upright(yaw: yaw), base)
    }

    /// World-space width, depth and height edges, laid out like a cuboid's own labels.
    var labelSegments: [DesignEdgeSegment] {
        let rotation = DesignOrientation.upright(yaw: yaw)
        let halfWidth = extents.x / 2
        let halfDepth = extents.z / 2
        func corner(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> {
            baseCenter + simd_act(rotation, SIMD3<Float>(x, y, z))
        }
        let front = corner(halfWidth, 0, halfDepth)
        return [
            DesignEdgeSegment(start: corner(-halfWidth, 0, halfDepth), end: front, lengthMeters: Double(extents.x)),
            DesignEdgeSegment(start: front, end: corner(halfWidth, 0, -halfDepth), lengthMeters: Double(extents.z)),
            DesignEdgeSegment(start: front, end: corner(halfWidth, extents.y, halfDepth), lengthMeters: Double(extents.y))
        ]
    }

    // MARK: - Private

    private func extent(along dimension: DesignAssemblyDimension) -> Float {
        switch dimension {
        case .width: return extents.x
        case .depth: return extents.z
        case .height: return extents.y
        }
    }

    private static func outlinePoints(of item: DesignItem, toAssembly: simd_quatf) -> [SIMD3<Float>] {
        let bounds = item.shape.localBounds
        // Round shapes look the same at any heading, so an upright one spans its exact bounds
        // instead of the slightly smaller polygon its mesh approximates.
        if item.shape.hasCurvedWall && item.isUpright {
            let center = simd_act(toAssembly, item.centerPosition)
            return [center - bounds.halfExtents, center + bounds.halfExtents]
        }

        let localPoints: [SIMD3<Float>]
        switch item.shape.meshDescriptor {
        case .unitBox:
            localPoints = corners(of: bounds)
        case .indexedTriangles(let positions, _):
            localPoints = positions
        }
        let origin = simd_act(toAssembly, item.renderOrigin)
        let rotation = toAssembly * item.worldOrientation
        return localPoints.map { origin + simd_act(rotation, $0) }
    }

    private static func corners(of bounds: DesignLocalBounds) -> [SIMD3<Float>] {
        (0..<8).map { index in
            SIMD3<Float>(
                index & 1 == 0 ? bounds.min.x : bounds.max.x,
                index & 2 == 0 ? bounds.min.y : bounds.max.y,
                index & 4 == 0 ? bounds.min.z : bounds.max.z
            )
        }
    }
}

/// What the panel and VoiceOver say about a selected or copied Design Assembly.
nonisolated struct DesignAssemblySummary: Equatable, Sendable {
    let partCount: Int
    let widthMeters: Double
    let depthMeters: Double
    let heightMeters: Double
    /// The selected parts, so an action can check it still applies to the same assembly.
    var itemIDs: Set<UUID> = []
    /// Why a dimension can't be changed; those that can have no entry.
    var resizeBlocks: [DesignAssemblyDimension: DesignAssemblyResizeBlock] = [:]

    func meters(_ dimension: DesignAssemblyDimension) -> Double {
        switch dimension {
        case .width: return widthMeters
        case .depth: return depthMeters
        case .height: return heightMeters
        }
    }

    func announcement(unit: DesignInputUnit) -> String {
        "Selected \(spokenDescription(unit: unit))"
    }

    func spokenDescription(unit: DesignInputUnit) -> String {
        let size = [widthMeters, depthMeters, heightMeters]
            .map { unit.formatForMesh3D(meters: $0) }
            .joined(separator: " by ")
        return "assembly, \(partCount) parts, \(size)"
    }
}

nonisolated extension DesignAssemblySummary {
    init(
        itemIDs: Set<UUID>,
        bounds: DesignAssemblyBounds,
        resizeBlocks: [DesignAssemblyDimension: DesignAssemblyResizeBlock] = [:]
    ) {
        self.init(
            partCount: itemIDs.count,
            widthMeters: bounds.meters(.width),
            depthMeters: bounds.meters(.depth),
            heightMeters: bounds.meters(.height),
            itemIDs: itemIDs,
            resizeBlocks: resizeBlocks
        )
    }
}

/// Reuses the last bounds until a part changes, because the scene asks for them every frame.
nonisolated struct DesignAssemblyBoundsMemo {
    private var items: [DesignItem] = []
    private var touchedItemID: UUID?
    private var bounds: DesignAssemblyBounds?

    mutating func bounds(of items: [DesignItem], touchedItemID: UUID) -> DesignAssemblyBounds? {
        if items != self.items || touchedItemID != self.touchedItemID {
            self.items = items
            self.touchedItemID = touchedItemID
            bounds = DesignAssemblyBounds(items: items, touchedItemID: touchedItemID)
        }
        return bounds
    }
}
