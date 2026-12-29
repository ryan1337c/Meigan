//
//  DesignAssemblyDimension.swift
//  Meigan
//
//  The overall dimensions of a Design Assembly, and why one of them can't be changed.
//

import Foundation

nonisolated enum DesignAssemblyDimension: CaseIterable, Hashable, Sendable {
    case width
    case depth
    case height

    /// `nil` for parameters an assembly doesn't have, such as a diameter.
    init?(_ parameterID: DesignShapeParameterID) {
        guard let match = Self.allCases.first(where: { $0.parameterID == parameterID }) else { return nil }
        self = match
    }

    /// The panel field that shows and edits this dimension.
    var parameterID: DesignShapeParameterID {
        switch self {
        case .width: return .width
        case .depth: return .depth
        case .height: return .height
        }
    }

    fileprivate var comparative: String {
        switch self {
        case .width: return "wider"
        case .depth: return "deeper"
        case .height: return "taller"
        }
    }
}

/// Why one of an assembly's dimensions can't be changed.
nonisolated enum DesignAssemblyResizeBlock: Error, Equatable, Sendable {
    /// A part of this shape would have to stretch, but can't without also changing another way.
    case cannotStretch(DesignShapeKind, DesignAssemblyDimension)
    case tiltedPart
    /// A part that would have to stretch doesn't line up with the assembly's axes.
    case turnedPart
    /// The highest part wouldn't move, so the overall height couldn't follow the request.
    case tallestPartStaysPut
    case partsWouldSeparate

    /// Short explanation shown beside the disabled control.
    var message: String {
        switch self {
        case .cannotStretch(let kind, let dimension):
            let name = DesignShapeCatalog.entry(for: kind).displayName.lowercased()
            return "A \(name) can't get \(dimension.comparative) on its own"
        case .tiltedPart:
            return "A tilted part can't get taller on its own"
        case .turnedPart:
            return "A part that must stretch is at another angle"
        case .tallestPartStaysPut:
            return "The tallest part is only attached at its side"
        case .partsWouldSeparate:
            return "Parts would come apart or overlap"
        }
    }
}
