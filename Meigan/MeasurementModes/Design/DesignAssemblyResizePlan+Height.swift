//
//  DesignAssemblyResizePlan+Height.swift
//  Meigan
//
//  Changing a Design Assembly's overall height: parts on its support grow, parts resting on
//  those ride along, and parts attached only at the sides stay put.
//

import Foundation
import simd

nonisolated extension DesignAssemblyResizePlan {
    /// Parts this close to the lowest point stand on the support. Half the thinnest possible
    /// part (1 cm), so a part stacked on another never does.
    private static let restingToleranceMeters: Float = 0.005
    /// Tops this close together are level.
    private static let levelToleranceMeters: Float = 0.0001

    static func height(
        parts: [DesignItem],
        contacts: DesignAssemblyContacts,
        contactGuard: DesignAssemblyContactGuard
    ) throws -> DesignAssemblyResizePlan {
        let extents = parts.map(verticalExtent)
        guard let floorY = extents.map(\.lowerBound).min(),
              let bounds = parts.first.flatMap({ DesignAssemblyBounds(items: parts, touchedItemID: $0.id) })
        else { throw DesignAssemblyResizeBlock.partsWouldSeparate }

        let floorIDs = Set(zip(parts, extents).filter { $1.lowerBound <= floorY + restingToleranceMeters }.map(\.0.id))
        let ridingIDs = contacts.parts(restingOn: floorIDs)
        let roles: [Role] = try parts.map { part in
            if floorIDs.contains(part.id) { return try growingRole(for: part) }
            return ridingIDs.contains(part.id) ? .moves(share: 1) : .stays
        }

        let tops = zip(roles, extents)
        let movingTop = tops.filter { $0.0 != .stays }.map(\.1.upperBound).max() ?? floorY
        let stayingTop = tops.filter { $0.0 == .stays }.map(\.1.upperBound).max() ?? floorY
        guard stayingTop <= movingTop + levelToleranceMeters else { throw DesignAssemblyResizeBlock.tallestPartStaysPut }

        // Below the highest part that stays put, the overall height would stop following.
        var lower = min(0, Double(stayingTop - movingTop))
        var upper = Double.infinity
        for case .stretches(let parameter, let height) in roles {
            let limits = parameter.changeLimits(from: height)
            lower = max(lower, limits.lowerBound)
            upper = min(upper, limits.upperBound)
        }
        return DesignAssemblyResizePlan(
            overallMeters: bounds.meters(.height),
            axis: SIMD3<Float>(0, 1, 0),
            start: parts,
            roles: roles,
            limits: lower...upper,
            smallestRealChangeMeters: smallestRealMoveMeters,
            keepsCentres: false,
            stretchedPartsCoverTheirSmallerSizes: true,
            contactGuard: contactGuard
        )
    }

    private static func growingRole(for part: DesignItem) throws -> Role {
        guard let id = part.shape.parameterStretching(.y),
              let parameter = part.shape.parameterSchema.first(where: { $0.id == id }),
              let height = part.shape.parameterValue(for: id)
        else { throw DesignAssemblyResizeBlock.cannotStretch(part.shape.kind, .height) }
        guard part.isUpright else { throw DesignAssemblyResizeBlock.tiltedPart }
        return .stretches(parameter, from: height)
    }

    /// Lowest and highest point, measured as the overall bounds are.
    private static func verticalExtent(of part: DesignItem) -> ClosedRange<Float> {
        DesignAssemblyBounds(items: [part], touchedItemID: part.id)?.interval(along: .height) ?? part.lowestY...part.lowestY
    }
}
