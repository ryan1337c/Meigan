//
//  MeasurementOverlayMaterials.swift
//  Meigan
//
//  Materials shared by every measurement line, marker and label so none is rebuilt per placement
//  and RealityKit reuses one compiled pipeline per material.
//

import RealityKit
import UIKit

enum MeasurementOverlayMaterials {
    static let committedLine: UnlitMaterial = unlit(.white)
    static let marker: UnlitMaterial = unlit(.white)
    static let dottedLine: UnlitMaterial = unlit(UIColor.white.withAlphaComponent(0.95))
    static let labelText: UnlitMaterial = unlit(.black)
    static let pillBorder: UnlitMaterial = unlit(UIColor(white: 0.82, alpha: 1))
    static let pillInner: UnlitMaterial = unlit(.white)

    private static func unlit(_ color: UIColor) -> UnlitMaterial {
        var material = UnlitMaterial()
        material.color = .init(tint: color)
        return material
    }
}
