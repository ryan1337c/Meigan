//
//  DesignAssemblySummary.swift
//  Meigan
//
//  A Design Assembly as the panel shows it and VoiceOver reads it.
//

import Foundation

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
