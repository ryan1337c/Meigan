//
//  DesignAssemblyGeometry+Resize.swift
//  Meigan
//
//  Contact-limited resizing: an item grows until it touches what is in the way, then stops.
//

import Foundation
import simd

nonisolated extension DesignAssemblyGeometry {
    /// Overlap changes smaller than this are rounding noise.
    private static let overlapNoiseMeters: Float = 0.00001

    /// Resizes `item` towards `shape`, stopping each parameter at contact. The item keeps its
    /// contact height, and gets exactly `shape` if nothing is in the way.
    ///
    /// Parameters change one at a time, so one blocked parameter does not hold back the others.
    static func resize(_ item: DesignItem, to shape: DesignShape, fit: DesignAssemblyFit) -> DesignItem {
        guard shape.kind == item.shape.kind else { return item }
        return shape.parameterSchema.reduce(item) { current, parameter in
            guard let target = shape.parameterValue(for: parameter.id) else { return current }
            return resize(current, parameter: parameter.id, to: target, fit: fit)
        }
    }

    private static func resize(
        _ item: DesignItem,
        parameter: DesignShapeParameterID,
        to target: Double,
        fit: DesignAssemblyFit
    ) -> DesignItem {
        guard let start = item.shape.parameterValue(for: parameter), start != target else { return item }
        let contactY = item.lowestY

        func resized(_ fraction: Double) -> DesignItem? {
            // Exactly `target` at the end, so an unblocked request is stored unrounded.
            let value = fraction == 1 ? target : start + (target - start) * fraction
            return item.shape.updatingParameter(id: parameter, value: value).map {
                item.with(shape: $0).reoriented(to: item.orientation, contactY: contactY)
            }
        }
        let fraction = furthestFraction(
            changing: item,
            lengthMeters: abs(target - start),
            isShrinking: target < start,
            checksAlongTheWay: !(item.isUpright && item.shape.containsItsSmallerSizes),
            fit: fit,
            candidate: resized
        )
        return fraction == 0 ? item : resized(fraction) ?? item
    }

    /// Furthest fraction (0...1) of a size change that fits. `candidate` gives the item at a fraction,
    /// or `nil` where its size is invalid.
    static func furthestFraction(
        changing item: DesignItem,
        lengthMeters: Double,
        isShrinking: Bool,
        checksAlongTheWay: Bool,
        fit: DesignAssemblyFit,
        candidate: (Double) -> DesignItem?
    ) -> Double {
        func furthest(where isAllowed: (DesignItem) -> Bool) -> Double {
            reachableFraction(
                lengthMeters: lengthMeters,
                checksAlongTheWay: checksAlongTheWay,
                isAllowed: { candidate($0).map(isAllowed) ?? false }
            )
        }

        if fit.isClear(item) {
            return furthest(where: fit.isClear)
        }

        // Already overlapping (e.g. after a scan update): go on as long as no overlap deepens,
        // and once clear, stay clear.
        let startDepths = fit.overlapDepths(item)
        var shallowest = startDepths
        var isClear = false
        let result = furthest { candidate in
            if fit.isClear(candidate) {
                isClear = true
                return true
            }
            guard !isClear else { return false }
            let depths = fit.overlapDepths(candidate)
            guard zip(depths, shallowest).allSatisfy({ $0 <= $1 + overlapNoiseMeters }) else { return false }
            shallowest = zip(depths, shallowest).map { min($0, $1) }
            return true
        }
        let reducesOverlap = zip(shallowest, startDepths).contains { $0 < $1 - overlapNoiseMeters }
        // Shrinking is always welcome; growing must at least help.
        return isClear || isShrinking || reducesOverlap ? result : 0
    }
}
