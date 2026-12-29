//
//  DesignAssemblyLevel.swift
//  Meigan
//
//  Which way is up for a Design Assembly as a whole. Its touched part may lean on purpose, such as
//  a chair's back, so the assembly's tilt is read from a part that stands square instead.
//

import Foundation
import simd

nonisolated struct DesignAssemblyLevel: Equatable, Sendable {
    /// The part with a local axis closest to vertical. It may lie on its side or upside down.
    let partID: UUID
    /// Turns that part's own axes so that the one closest to vertical becomes `+Y`.
    private let uprightAxes: simd_quatf

    /// `nil` if there are no parts.
    init?(parts: [DesignItem]) {
        let candidates = parts.flatMap { part in
            Self.axesPointingUp.map { axes in
                (partID: part.id, axes: axes, height: simd_act(part.orientation * axes, SIMD3<Float>(0, 1, 0)).y)
            }
        }
        guard let best = candidates.max(by: { $0.height < $1.height }) else { return nil }
        partID = best.partID
        uprightAxes = best.axes
    }

    /// `orientation` of the part with its tilt on nearby 15° steps, keeping its heading. Measured as
    /// if it stood upright: pitch and roll of a part on its side also contain its heading.
    func settledTilt(_ orientation: simd_quatf) -> simd_quatf {
        simd_normalize(DesignOrientation.settledTilt(orientation * uprightAxes) * uprightAxes.inverse)
    }

    /// One turn for each direction of a part's axes, bringing it to `+Y`.
    private static let axesPointingUp: [simd_quatf] = {
        let x = SIMD3<Float>(1, 0, 0), z = SIMD3<Float>(0, 0, 1)
        return [
            simd_quatf(angle: 0, axis: x), simd_quatf(angle: .pi, axis: x),
            simd_quatf(angle: .pi / 2, axis: x), simd_quatf(angle: -.pi / 2, axis: x),
            simd_quatf(angle: .pi / 2, axis: z), simd_quatf(angle: -.pi / 2, axis: z)
        ]
    }()
}
