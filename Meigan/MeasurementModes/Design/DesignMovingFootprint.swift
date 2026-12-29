//
//  DesignMovingFootprint.swift
//  Meigan
//
//  The outline a dragged body puts on its support. One item has a single outline; an assembly
//  has one for each part it stands on, so the space between table legs carries no weight.
//

import Foundation
import simd

nonisolated protocol DesignMovingFootprint {
    /// Separate convex outlines, never empty.
    var outlines: [DesignXZPolygon] { get }
    func movedBy(_ delta: SIMD2<Float>) -> Self
}

nonisolated extension DesignMovingFootprint {
    /// Centre of the outlines, weighted by area.
    var centroid: SIMD2<Float> {
        let outlines = outlines
        guard outlines.count > 1 else { return outlines.first?.centroid ?? .zero }
        let totalArea = outlines.reduce(Float(0)) { $0 + $1.area }
        guard totalArea > 1e-8 else { return outlines[0].centroid }
        return outlines.reduce(SIMD2<Float>.zero) { $0 + $1.centroid * $1.area } / totalArea
    }

    /// One convex outline around everything.
    var enclosingOutline: DesignXZPolygon {
        let outlines = outlines
        guard outlines.count > 1 else { return outlines.first ?? DesignXZPolygon(vertices: []) }
        return DesignXZPolygon(vertices: DesignPolygonGeometry.convexHull(outlines.flatMap(\.vertices)))
    }
}

nonisolated extension DesignXZPolygon: DesignMovingFootprint {
    var outlines: [DesignXZPolygon] { [self] }
}

/// Outlines of the parts of a body that rest on its support.
nonisolated struct DesignContactFootprint: DesignMovingFootprint, Equatable, Sendable {
    let outlines: [DesignXZPolygon]

    func movedBy(_ delta: SIMD2<Float>) -> DesignContactFootprint {
        DesignContactFootprint(outlines: outlines.map { $0.movedBy(delta) })
    }
}
