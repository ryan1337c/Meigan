//
//  DesignAssemblyGeometry+ItemResize.swift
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
            changing: [item],
            lengthMeters: abs(target - start),
            isShrinking: target < start,
            checksAlongTheWay: !(item.isUpright && item.shape.containsItsSmallerSizes),
            fit: fit,
            candidate: { resized($0).map { [$0] } }
        )
        return fraction == 0 ? item : resized(fraction) ?? item
    }

    /// Furthest fraction (0...1) of a size change at which every item fits. `candidate` gives the
    /// items at a fraction, in the same order as `items`, or `nil` where the change is invalid.
    static func furthestFraction(
        changing items: [DesignItem],
        lengthMeters: Double,
        isShrinking: Bool,
        checksAlongTheWay: Bool,
        fit: DesignAssemblyFit,
        candidate: (Double) -> [DesignItem]?
    ) -> Double {
        // An item already overlapping something (e.g. after a scan update) may go on as long as
        // no overlap deepens; once clear, it stays clear.
        let startDepths = items.map { fit.isClear($0) ? nil : fit.overlapDepths($0) }
        var shallowest = startDepths

        let result = reachableFraction(lengthMeters: lengthMeters, checksAlongTheWay: checksAlongTheWay) { fraction in
            guard let changed = candidate(fraction) else { return false }
            var depths = shallowest
            for (index, item) in changed.enumerated() {
                if fit.isClear(item) {
                    depths[index] = nil
                    continue
                }
                guard let allowed = shallowest[index] else { return false }
                let current = fit.overlapDepths(item)
                guard zip(current, allowed).allSatisfy({ $0 <= $1 + overlapNoiseMeters }) else { return false }
                depths[index] = zip(current, allowed).map { min($0, $1) }
            }
            shallowest = depths
            return true
        }

        // Shrinking is always welcome; growing out of an overlap must at least help.
        let wasClear = startDepths.allSatisfy { $0 == nil }
        let reducesOverlap = zip(shallowest, startDepths).contains { now, before in
            guard let before else { return false }
            guard let now else { return true }
            return zip(now, before).contains { $0 < $1 - overlapNoiseMeters }
        }
        return wasClear || isShrinking || reducesOverlap ? result : 0
    }
}
