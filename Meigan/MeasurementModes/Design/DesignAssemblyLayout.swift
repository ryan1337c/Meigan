//
//  DesignAssemblyLayout.swift
//  Meigan
//
//  Which parts of a Design Assembly span its width and depth, and which side the others are on.
//  Worked out on the hold and after a tilt, not at every resize, so making a table narrower and
//  then wider again gives back the same table. Pure geometry with no RealityKit or ARKit dependency.
//

import Foundation
import simd

nonisolated struct DesignAssemblyLayout: Equatable, Sendable {
    /// Where a part sits between the assembly's two edges.
    enum Place: Equatable, Sendable {
        /// Wider than half the assembly.
        case spanning
        case lowerSide
        case upperSide
        case centred
    }

    /// Difference from exactly half that is only rounding.
    private static let halfToleranceMeters: Float = 0.0001
    /// How far off the middle a part may be and still count as centred. Parts are placed by hand, so
    /// a pedestal is never exactly in the middle; small assemblies get proportionally less.
    private static let centredToleranceMeters: Float = 0.02
    private static let centredToleranceFraction: Float = 0.05
    /// Orientations closer than this are the same (about 0.5°).
    private static let sameTiltCosine = cosf(DesignOrientation.uprightToleranceRadians / 2)

    /// The assembly's axes follow this part.
    let touchedItemID: UUID
    private let width: [UUID: Place]
    private let depth: [UUID: Place]
    /// Each part's orientation relative to the assembly's heading.
    private let tilts: [UUID: simd_quatf]

    init(parts: [DesignItem], touchedItemID: UUID) {
        self.touchedItemID = touchedItemID
        width = Self.places(of: parts, across: .width, touchedItemID: touchedItemID)
        depth = Self.places(of: parts, across: .depth, touchedItemID: touchedItemID)
        tilts = Self.tilts(of: parts, touchedItemID: touchedItemID)
    }

    /// This layout, or a new one if `parts` have been tilted since, which changes what the
    /// assembly's width and depth are. Turning it level changes neither.
    func current(for parts: [DesignItem]) -> DesignAssemblyLayout {
        hasSameTilt(parts) ? self : DesignAssemblyLayout(parts: parts, touchedItemID: touchedItemID)
    }

    /// The place of each part, in order.
    func places(of parts: [DesignItem], across dimension: DesignAssemblyDimension) -> [Place] {
        let layout = current(for: parts)
        let places = dimension == .width ? layout.width : layout.depth
        return parts.map { places[$0.id] ?? .centred }
    }

    // MARK: - Private

    private func hasSameTilt(_ parts: [DesignItem]) -> Bool {
        let current = Self.tilts(of: parts, touchedItemID: touchedItemID)
        return parts.allSatisfy { part in
            guard let now = current[part.id], let before = tilts[part.id] else { return false }
            return abs(simd_dot(now, before)) >= Self.sameTiltCosine
        }
    }

    private static func tilts(of parts: [DesignItem], touchedItemID: UUID) -> [UUID: simd_quatf] {
        let heading = parts.first { $0.id == touchedItemID }?.yaw ?? 0
        let toAssembly = DesignOrientation.upright(yaw: -heading)
        return Dictionary(uniqueKeysWithValues: parts.map { ($0.id, toAssembly * $0.orientation) })
    }

    private static func places(
        of parts: [DesignItem],
        across dimension: DesignAssemblyDimension,
        touchedItemID: UUID
    ) -> [UUID: Place] {
        guard let bounds = DesignAssemblyBounds(items: parts, touchedItemID: touchedItemID) else { return [:] }
        let edges = bounds.interval(along: dimension)
        let overall = edges.upperBound - edges.lowerBound
        let middle = (edges.lowerBound + edges.upperBound) / 2
        let centredTolerance = min(centredToleranceMeters, overall * centredToleranceFraction)

        return Dictionary(uniqueKeysWithValues: parts.map { part in
            guard let extent = DesignAssemblyBounds(items: [part], yaw: bounds.yaw)?.interval(along: dimension) else {
                return (part.id, .centred)
            }
            let offset = (extent.lowerBound + extent.upperBound) / 2 - middle
            if extent.upperBound - extent.lowerBound > overall / 2 + halfToleranceMeters { return (part.id, .spanning) }
            if abs(offset) <= centredTolerance { return (part.id, .centred) }
            return (part.id, offset < 0 ? .lowerSide : .upperSide)
        })
    }
}
