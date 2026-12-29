//
//  DesignRigidBody.swift
//  Meigan
//
//  What a drag, a rotation or a pinch works on: one Design Item, or a whole Design Assembly as a
//  rigid body. Every move is one translation shared by all parts, so their relative positions
//  never change.
//  Pure geometry with no RealityKit or ARKit dependency.
//

import Foundation
import simd

nonisolated struct DesignRigidBody: Equatable, Sendable {
    /// Parts this close to the lowest point count as resting on the support. A part stacked on
    /// another never does.
    static let restingToleranceMeters = Float(DesignDimensions.halfMinMeters)

    /// Never empty. The first part is the lead: its base position stands for the whole body.
    let parts: [DesignItem]

    init(_ item: DesignItem) {
        parts = [item]
    }

    /// `nil` if `leadID` isn't one of `parts`.
    init?(parts: [DesignItem], leadID: UUID) {
        guard let lead = parts.first(where: { $0.id == leadID }) else { return nil }
        self.parts = [lead] + parts.filter { $0.id != leadID }
    }

    private init(movedParts: [DesignItem]) {
        parts = movedParts
    }

    var lead: DesignItem { parts[0] }
    var basePosition: SIMD3<Float> { lead.basePosition }
    var baseXZ: SIMD2<Float> { SIMD2<Float>(basePosition.x, basePosition.z) }
    var planeNormal: SIMD3<Float> { lead.planeNormal }
    var volumes: [DesignPlacementVolume] { parts.map(DesignPlacementVolume.init(item:)) }

    /// World height the body rests at: the lowest point of any part.
    var lowestY: Float {
        parts.dropFirst().reduce(lead.lowestY) { min($0, $1.lowestY) }
    }

    /// Middle of the body's base at the height it rests at, which stays put while it is scaled:
    /// an item's own base centre, or the middle of an assembly's overall bounds.
    var baseCenter: SIMD3<Float> {
        let bounds = parts.count == 1 ? nil : DesignAssemblyBounds(items: parts, touchedItemID: lead.id)
        let center = bounds?.baseCenter ?? basePosition
        return SIMD3<Float>(center.x, lowestY, center.z)
    }

    /// Highest level a grab can be anchored at.
    var highestGrabY: Float {
        parts.reduce(-.greatestFiniteMagnitude) { max($0, $1.lowestY + $1.shape.localBounds.extents.y) }
    }

    /// Outlines of the parts standing on the support, which decide what the body rests on.
    /// Parts held up by others, such as a tabletop, don't count.
    var supportFootprint: DesignContactFootprint {
        let restingY = lowestY + Self.restingToleranceMeters
        return DesignContactFootprint(
            outlines: parts.filter { $0.lowestY <= restingY }.map { $0.shape.footprint(at: $0.pose) }
        )
    }

    /// `supportFootprint` with the body moved so its base is at `xz`.
    func supportFootprint(at xz: SIMD2<Float>) -> DesignContactFootprint {
        supportFootprint.movedBy(xz - baseXZ)
    }

    /// Outlines to try clearing a support with when dropping off it: the resting parts first, then
    /// for an assembly everything, since an overhanging part may not fit over what was left.
    var dropOutlines: [DesignXZPolygon] {
        let resting = supportFootprint.enclosingOutline
        guard parts.count > 1 else { return [resting] }
        let everything = DesignContactFootprint(outlines: parts.map { $0.shape.footprint(at: $0.pose) })
        return [resting, everything.enclosingOutline]
    }

    /// The body with every part changed, or `nil` if `change` rejects any of them.
    func replacingParts(_ change: (DesignItem) -> DesignItem?) -> DesignRigidBody? {
        let changed = parts.compactMap(change)
        return changed.count == parts.count ? DesignRigidBody(movedParts: changed) : nil
    }

    func moved(by offset: SIMD3<Float>) -> DesignRigidBody {
        DesignRigidBody(movedParts: parts.map { $0.with(basePosition: $0.basePosition + offset) })
    }

    /// Moves the lead's base to `newBase` and every other part by the same amount.
    func moved(to newBase: SIMD3<Float>, planeNormal: SIMD3<Float>) -> DesignRigidBody {
        let offset = newBase - basePosition
        let others = parts.dropFirst().map {
            $0.with(basePosition: $0.basePosition + offset, planeNormal: planeNormal)
        }
        return DesignRigidBody(movedParts: [lead.with(basePosition: newBase, planeNormal: planeNormal)] + others)
    }

    /// The body with its base at `xz` and its lowest point on a support at `surfaceY`.
    func resting(at xz: SIMD2<Float>, onSurfaceY surfaceY: Float, normal: SIMD3<Float>) -> DesignRigidBody {
        let baseY = basePosition.y + (surfaceY - lowestY)
        return moved(to: SIMD3<Float>(xz.x, baseY, xz.y), planeNormal: normal)
    }

    /// True when every part passes `isValid`.
    func isClear(_ isValid: (DesignPlacementVolume) -> Bool) -> Bool {
        volumes.allSatisfy(isValid)
    }

    /// Deepest overlap of any part with a wall or placed item (0 when clear).
    func penetrationDepth(walls: [DesignWallPlane], placedItems: [DesignItem]) -> Float {
        volumes.reduce(0) {
            max($0, DesignWallCollision.penetrationDepth(volume: $1, walls: walls, placedItems: placedItems))
        }
    }
}
