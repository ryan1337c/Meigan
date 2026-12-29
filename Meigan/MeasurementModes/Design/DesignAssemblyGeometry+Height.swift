//
//  DesignAssemblyGeometry+Height.swift
//  Meigan
//
//  Changing a Design Assembly's overall height: parts on its support grow, parts resting on
//  those ride along, and parts attached only at the sides stay put.
//

import Foundation
import simd

/// Why one of an assembly's dimensions can't be changed.
nonisolated enum DesignAssemblyResizeBlock: Error, Equatable, Sendable {
    /// A floor part of this shape has no height of its own.
    case cannotGrowTaller(DesignShapeKind)
    case tiltedPart
    /// The highest part wouldn't move, so the overall height couldn't follow the request.
    case tallestPartStaysPut
    case partsWouldSeparate

    /// Short explanation shown beside the disabled control.
    var message: String {
        switch self {
        case .cannotGrowTaller(let kind):
            return "A \(DesignShapeCatalog.entry(for: kind).displayName.lowercased()) can't get taller on its own"
        case .tiltedPart:
            return "A tilted part can't get taller on its own"
        case .tallestPartStaysPut:
            return "The tallest part is only attached at its side"
        case .partsWouldSeparate:
            return "Parts would come apart or overlap"
        }
    }
}

nonisolated extension DesignAssemblyGeometry {
    /// Changes the overall height of `parts` to `meters`, or as close to it as fits. Returns every
    /// part, in the same order; they are unchanged if the height can't change at all.
    static func resizeHeight(
        of parts: [DesignItem],
        contacts: DesignAssemblyContacts,
        to meters: Double,
        fit: DesignAssemblyFit
    ) -> [DesignItem] {
        guard meters.isFinite, let change = try? DesignAssemblyHeightChange(parts: parts, contacts: contacts) else { return parts }
        let amount = change.clamped(meters - change.overallHeight)
        guard amount != 0 else { return parts }

        /// Furthest fraction of `amount` that is fine for the parts at `indices`.
        func furthest(_ indices: [Int], ofWhole whole: Double, checksAlongTheWay: Bool) -> Double {
            furthestFraction(
                changing: indices.map { parts[$0] },
                lengthMeters: abs(whole),
                isShrinking: whole < 0,
                checksAlongTheWay: checksAlongTheWay,
                fit: fit,
                candidate: { fraction in
                    change.parts(changedBy: whole * fraction, checkingOnlyRidingParts: checksAlongTheWay)
                        .map { all in indices.map { all[$0] } }
                }
            )
        }

        // An upright part covers all its smaller sizes, so only the end of its growth needs checking.
        // A part that rides along could pass right through something, so its whole way is checked.
        let direct = furthest(change.changedIndices, ofWhole: amount, checksAlongTheWay: false)
        guard direct > 0 else { return parts }
        let reachable = amount * direct
        let swept = change.ridingIndices.isEmpty ? 1 : furthest(change.ridingIndices, ofWhole: reachable, checksAlongTheWay: true)
        guard swept > 0 else { return parts }
        return change.parts(changedBy: reachable * swept) ?? parts
    }

    /// Why the height of `parts` can't be changed, or `nil` if it can.
    static func heightBlock(of parts: [DesignItem], contacts: DesignAssemblyContacts) -> DesignAssemblyResizeBlock? {
        do {
            let change = try DesignAssemblyHeightChange(parts: parts, contacts: contacts)
            return change.isPossible ? nil : .partsWouldSeparate
        } catch {
            return error as? DesignAssemblyResizeBlock
        }
    }
}

/// How each part takes part in a height change, worked out from the assembly as it is now.
private nonisolated struct DesignAssemblyHeightChange {
    private enum Role: Equatable {
        case grows(DesignShapeParameterDescriptor, from: Double)
        case rides
        case stays
    }

    /// Parts this close to the lowest point stand on the support. Half the thinnest possible
    /// part (1 cm), so a part stacked on another never does.
    private static let restingToleranceMeters: Float = 0.005
    /// A change smaller than this only takes up slack between parts that count as touching.
    private static let smallestRealChangeMeters = Double(DesignAssemblyConnections.connectionToleranceMeters) + 0.0005
    /// Tops this close together are level.
    private static let levelToleranceMeters: Float = 0.0001

    let overallHeight: Double
    private let start: [DesignItem]
    private let roles: [Role]
    private let limits: ClosedRange<Double>
    private let contactGuard: DesignAssemblyContactGuard

    init(parts: [DesignItem], contacts: DesignAssemblyContacts) throws {
        let extents = parts.map(Self.verticalExtent)
        guard let floorY = extents.map(\.lowerBound).min(),
              let bounds = parts.first.flatMap({ DesignAssemblyBounds(items: parts, touchedItemID: $0.id) })
        else { throw DesignAssemblyResizeBlock.partsWouldSeparate }

        let floorIDs = Set(zip(parts, extents).filter { $1.lowerBound <= floorY + Self.restingToleranceMeters }.map(\.0.id))
        let ridingIDs = contacts.parts(restingOn: floorIDs)
        roles = try parts.map { part in
            if floorIDs.contains(part.id) { return try Self.growingRole(for: part) }
            return ridingIDs.contains(part.id) ? .rides : .stays
        }

        let tops = zip(roles, extents)
        let movingTop = tops.filter { $0.0 != .stays }.map(\.1.upperBound).max() ?? floorY
        let stayingTop = tops.filter { $0.0 == .stays }.map(\.1.upperBound).max() ?? floorY
        guard stayingTop <= movingTop + Self.levelToleranceMeters else { throw DesignAssemblyResizeBlock.tallestPartStaysPut }

        // Below the highest part that stays put, the overall height would stop following.
        var lower = min(0, Double(stayingTop - movingTop))
        var upper = Double.infinity
        for case .grows(let parameter, let height) in roles {
            lower = max(lower, min(0, parameter.min - height))
            upper = min(upper, max(0, parameter.max - height))
        }
        limits = lower...upper
        overallHeight = bounds.heightMeters
        start = parts
        contactGuard = DesignAssemblyContactGuard(parts: parts, contacts: contacts)
    }

    var changedIndices: [Int] { roles.indices.filter { roles[$0] != .stays } }
    var ridingIndices: [Int] { roles.indices.filter { roles[$0] == .rides } }

    /// True if the parts allow a real change in at least one direction.
    var isPossible: Bool {
        [Self.smallestRealChangeMeters, -Self.smallestRealChangeMeters].contains {
            limits.contains($0) && parts(changedBy: $0) != nil
        }
    }

    func clamped(_ amount: Double) -> Double {
        min(limits.upperBound, max(limits.lowerBound, amount))
    }

    /// Every part after changing the height by `amount`, or `nil` if touching parts would
    /// separate or overlap.
    func parts(changedBy amount: Double, checkingOnlyRidingParts: Bool = false) -> [DesignItem]? {
        var changed = start
        for (index, role) in roles.enumerated() {
            switch role {
            case .stays:
                continue
            case .rides:
                changed[index] = start[index].with(basePosition: start[index].basePosition + SIMD3<Float>(0, Float(amount), 0))
            case .grows(let parameter, let height):
                // At a limit, rounding could land just outside the range.
                let grown = min(parameter.max, max(parameter.min, height + amount))
                guard let shape = start[index].shape.updatingParameter(id: parameter.id, value: grown) else { return nil }
                changed[index] = start[index].with(shape: shape)
            }
        }
        return contactGuard.allows(changed, ignoringResizedParts: checkingOnlyRidingParts) ? changed : nil
    }

    private static func growingRole(for part: DesignItem) throws -> Role {
        guard let id = part.shape.heightOnlyParameter,
              let parameter = part.shape.parameterSchema.first(where: { $0.id == id }),
              let height = part.shape.parameterValue(for: id)
        else { throw DesignAssemblyResizeBlock.cannotGrowTaller(part.shape.kind) }
        guard part.isUpright else { throw DesignAssemblyResizeBlock.tiltedPart }
        return .grows(parameter, from: height)
    }

    /// Lowest and highest point, measured as the overall bounds are.
    private static func verticalExtent(of part: DesignItem) -> ClosedRange<Float> {
        guard let bounds = DesignAssemblyBounds(items: [part], touchedItemID: part.id) else {
            return part.lowestY...part.lowestY
        }
        return bounds.baseCenter.y...(bounds.baseCenter.y + bounds.extents.y)
    }
}
