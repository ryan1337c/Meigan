//
//  DesignAssemblyResizePlan+Across.swift
//  Meigan
//
//  Changing a Design Assembly's overall width or depth. Its middle stays where it is, so each edge
//  moves by half the change: wide parts stretch between the edges, and the others keep their
//  size and follow the edge they are nearest to, or stay in the middle.
//

import Foundation
import simd

nonisolated extension DesignAssemblyResizePlan {
    /// Part of the change by which each edge moves.
    private static let edgeShare = 0.5

    static func across(
        _ dimension: DesignAssemblyDimension,
        parts: [DesignItem],
        layout: DesignAssemblyLayout,
        contactGuard: DesignAssemblyContactGuard
    ) throws(DesignAssemblyResizeBlock) -> DesignAssemblyResizePlan {
        guard let bounds = DesignAssemblyBounds(items: parts, touchedItemID: layout.touchedItemID) else {
            throw .partsWouldSeparate
        }
        let axis = bounds.axis(of: dimension)
        let edges = bounds.interval(along: dimension)
        let places = layout.places(of: parts, across: dimension)

        var roles: [Role] = []
        var lower = -Double.infinity
        var upper = Double.infinity
        var coverTheirSmallerSizes = true
        for (part, place) in zip(parts, places) {
            guard let extent = DesignAssemblyBounds(items: [part], yaw: bounds.yaw)?.interval(along: dimension) else {
                throw .partsWouldSeparate
            }
            // Shrinking further than this would push a part that isn't at an edge out past it.
            let roomBelow = min(0, Double(edges.lowerBound - extent.lowerBound))
            let roomAbove = min(0, Double(extent.upperBound - edges.upperBound))

            switch place {
            case .spanning:
                let (parameter, localAxis) = try stretching(part, along: axis, dimension: dimension)
                guard let length = part.shape.parameterValue(for: parameter.id) else {
                    throw .cannotStretch(part.shape.kind, dimension)
                }
                let limits = parameter.changeLimits(from: length)
                lower = max(lower, limits.lowerBound)
                upper = min(upper, limits.upperBound)
                // A part on its side may taper along its own height, unlike along its width or depth.
                if localAxis == .y { coverTheirSmallerSizes = false }
                roles.append(.stretches(parameter, from: length))
            case .lowerSide:
                lower = max(lower, roomAbove)
                roles.append(.moves(share: -edgeShare))
            case .upperSide:
                lower = max(lower, roomBelow)
                roles.append(.moves(share: edgeShare))
            case .centred:
                lower = max(lower, max(roomBelow, roomAbove) / edgeShare)
                roles.append(.stays)
            }
        }
        return DesignAssemblyResizePlan(
            overallMeters: bounds.meters(dimension),
            axis: axis,
            start: parts,
            roles: roles,
            limits: lower...upper,
            smallestRealChangeMeters: smallestRealMoveMeters / edgeShare,
            keepsCentres: true,
            stretchedPartsCoverTheirSmallerSizes: coverTheirSmallerSizes,
            contactGuard: contactGuard
        )
    }

    /// The parameter that makes `part` longer along `axis` and changes nothing else.
    private static func stretching(
        _ part: DesignItem,
        along axis: SIMD3<Float>,
        dimension: DesignAssemblyDimension
    ) throws(DesignAssemblyResizeBlock) -> (DesignShapeParameterDescriptor, DesignLocalAxis) {
        let shape = part.shape
        let cannotStretch = DesignAssemblyResizeBlock.cannotStretch(shape.kind, dimension)
        // Turning a part with no such parameter wouldn't help, so its angle isn't the reason.
        let usableAxes: [DesignLocalAxis] = part.isUpright ? [.x, .z] : DesignLocalAxis.allCases
        guard usableAxes.contains(where: { shape.parameterStretching($0) != nil }) else { throw cannotStretch }

        let alignedCosine = cosf(DesignOrientation.uprightToleranceRadians)
        guard let localAxis = DesignLocalAxis.allCases.first(where: {
            abs(simd_dot(simd_act(part.orientation, $0.direction), axis)) >= alignedCosine
        }) else { throw .turnedPart }

        guard let id = shape.parameterStretching(localAxis),
              let parameter = shape.parameterSchema.first(where: { $0.id == id })
        else { throw cannotStretch }
        return (parameter, localAxis)
    }
}
