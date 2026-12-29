//
//  DesignAssemblyGeometry+AssemblyResize.swift
//  Meigan
//
//  Changing one overall dimension of a Design Assembly: some parts stretch, others move, and
//  the change stops where something is in the way or touching parts would separate or overlap.
//  `DesignAssemblyResizePlan` decides which part does what.
//

import Foundation
import simd

nonisolated extension DesignAssemblyGeometry {
    /// Changes one overall dimension of `parts` to `meters`, or as close to it as fits. Returns every
    /// part, in the same order; they are unchanged if the dimension can't change at all.
    static func resize(
        _ dimension: DesignAssemblyDimension,
        of parts: [DesignItem],
        contacts: DesignAssemblyContacts,
        layout: DesignAssemblyLayout,
        to meters: Double,
        fit: DesignAssemblyFit
    ) -> [DesignItem] {
        let contactGuard = DesignAssemblyContactGuard(parts: parts, contacts: contacts)
        guard meters.isFinite else { return parts }
        let plan: DesignAssemblyResizePlan
        do throws(DesignAssemblyResizeBlock) {
            plan = try DesignAssemblyResizePlan.make(
                dimension, parts: parts, contacts: contacts, layout: layout, contactGuard: contactGuard
            )
        } catch {
            // The panel already shows the reason, from `resizeBlocks`.
            return parts
        }
        let amount = plan.clamped(meters - plan.overallMeters)
        guard amount != 0 else { return parts }

        /// Furthest fraction of `amount` that is fine for the parts at `indices`.
        func furthest(
            _ indices: [Int], ofWhole whole: Double, checksAlongTheWay: Bool, checkingOnlyMovingParts: Bool
        ) -> Double {
            furthestFraction(
                changing: indices.map { parts[$0] },
                lengthMeters: abs(whole),
                isShrinking: whole < 0,
                checksAlongTheWay: checksAlongTheWay,
                fit: fit,
                candidate: { fraction in
                    plan.parts(changedBy: whole * fraction, checkingOnlyMovingParts: checkingOnlyMovingParts)
                        .map { all in indices.map { all[$0] } }
                }
            )
        }

        // A stretching part normally covers all its smaller sizes, so only the end of its growth needs
        // checking. A part that moves could pass right through something, so its whole way is checked.
        let direct = furthest(
            plan.changedIndices, ofWhole: amount,
            checksAlongTheWay: !plan.stretchedPartsCoverTheirSmallerSizes, checkingOnlyMovingParts: false
        )
        guard direct > 0 else { return parts }
        let reachable = amount * direct
        let swept = plan.movingIndices.isEmpty ? 1 : furthest(
            plan.movingIndices, ofWhole: reachable, checksAlongTheWay: true, checkingOnlyMovingParts: true
        )
        guard swept > 0 else { return parts }
        return plan.parts(changedBy: reachable * swept) ?? parts
    }

    /// Why each dimension of `parts` can't be changed. A dimension that can has no entry.
    static func resizeBlocks(
        of parts: [DesignItem],
        contacts: DesignAssemblyContacts,
        layout: DesignAssemblyLayout
    ) -> [DesignAssemblyDimension: DesignAssemblyResizeBlock] {
        let contactGuard = DesignAssemblyContactGuard(parts: parts, contacts: contacts)
        var blocks: [DesignAssemblyDimension: DesignAssemblyResizeBlock] = [:]
        for dimension in DesignAssemblyDimension.allCases {
            do throws(DesignAssemblyResizeBlock) {
                let plan = try DesignAssemblyResizePlan.make(
                    dimension, parts: parts, contacts: contacts, layout: layout, contactGuard: contactGuard
                )
                if !plan.isPossible { blocks[dimension] = .partsWouldSeparate }
            } catch {
                blocks[dimension] = error
            }
        }
        return blocks
    }
}
