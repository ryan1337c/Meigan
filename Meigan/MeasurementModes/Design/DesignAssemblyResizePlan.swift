//
//  DesignAssemblyResizePlan.swift
//  Meigan
//
//  How each part of a Design Assembly takes part in changing one overall dimension, worked out
//  from the assembly as it is now. The rules for choosing the roles are in the `+Height` and
//  `+Across` extensions.
//

import Foundation
import simd

nonisolated struct DesignAssemblyResizePlan {
    enum Role: Equatable {
        /// Gets longer or shorter by the whole change.
        case stretches(DesignShapeParameterDescriptor, from: Double)
        /// Moves by this share of the change, keeping its size.
        case moves(share: Double)
        case stays
    }

    /// A change smaller than this only takes up slack between parts that count as touching.
    static let smallestRealMoveMeters = Double(DesignAssemblyConnections.connectionToleranceMeters) + 0.0005

    let overallMeters: Double
    /// World direction in which the dimension grows.
    let axis: SIMD3<Float>
    let start: [DesignItem]
    let roles: [Role]
    /// How far the dimension may change before a part reaches a size limit or the overall size stops following.
    let limits: ClosedRange<Double>
    /// Smallest change that moves touching parts further than the slack allowed between them.
    let smallestRealChangeMeters: Double
    /// True if stretching parts keep their centre; false if they keep their base.
    let keepsCentres: Bool
    /// False if a larger stretched part may miss something a smaller one hits.
    let stretchedPartsCoverTheirSmallerSizes: Bool
    let contactGuard: DesignAssemblyContactGuard

    static func make(
        _ dimension: DesignAssemblyDimension,
        parts: [DesignItem],
        contacts: DesignAssemblyContacts,
        layout: DesignAssemblyLayout,
        contactGuard: DesignAssemblyContactGuard
    ) throws(DesignAssemblyResizeBlock) -> DesignAssemblyResizePlan {
        switch dimension {
        case .height:
            return try height(parts: parts, contacts: contacts, contactGuard: contactGuard)
        case .width, .depth:
            return try across(dimension, parts: parts, layout: layout, contactGuard: contactGuard)
        }
    }

    var changedIndices: [Int] { roles.indices.filter { roles[$0] != .stays } }

    var movingIndices: [Int] {
        roles.indices.filter {
            if case .moves = roles[$0] { return true }
            return false
        }
    }

    /// True if the parts allow a real change in at least one direction.
    var isPossible: Bool {
        [smallestRealChangeMeters, -smallestRealChangeMeters].contains {
            limits.contains($0) && parts(changedBy: $0) != nil
        }
    }

    func clamped(_ amount: Double) -> Double {
        min(limits.upperBound, max(limits.lowerBound, amount))
    }

    /// Every part after changing the dimension by `amount`, or `nil` if touching parts would
    /// separate or overlap.
    func parts(changedBy amount: Double, checkingOnlyMovingParts: Bool = false) -> [DesignItem]? {
        var changed = start
        for (index, role) in roles.enumerated() {
            switch role {
            case .stays:
                continue
            case .moves(let share):
                changed[index] = start[index].with(basePosition: start[index].basePosition + axis * Float(amount * share))
            case .stretches(let parameter, let length):
                // At a limit, rounding could land just outside the range.
                let stretched = min(parameter.max, max(parameter.min, length + amount))
                guard let shape = start[index].shape.updatingParameter(id: parameter.id, value: stretched) else { return nil }
                changed[index] = start[index].with(shape: shape, basePosition: basePosition(of: start[index], resizedTo: shape))
            }
        }
        return contactGuard.allows(changed, ignoringResizedParts: checkingOnlyMovingParts) ? changed : nil
    }

    /// A part lying on its side changes its own height, which would otherwise move its centre.
    private func basePosition(of part: DesignItem, resizedTo shape: DesignShape) -> SIMD3<Float> {
        guard keepsCentres else { return part.basePosition }
        return part.basePosition + part.shape.localBounds.center - shape.localBounds.center
    }
}

nonisolated extension DesignShapeParameterDescriptor {
    /// How much a part measuring `length` may change before it reaches a limit. Always contains 0.
    func changeLimits(from length: Double) -> ClosedRange<Double> {
        Swift.min(0, min - length)...Swift.max(0, max - length)
    }
}
