//
//  SingleItemScaleSupport.swift
//  MeiganTests
//
//  Lets tests scale one Design Item without wrapping it in a `DesignRigidBody` themselves.
//

import Foundation
@testable import Meigan

struct DesignScaledItem: Equatable {
    let factor: Double
    let item: DesignItem
}

extension DesignAssemblyGeometry {
    static func scale(
        _ start: DesignItem,
        from reached: Double = 1,
        to requested: Double,
        fit: DesignAssemblyFit
    ) -> DesignScaledItem {
        let scaled = scale(DesignRigidBody(start), from: reached, to: requested, fit: fit)
        return DesignScaledItem(factor: scaled.factor, item: scaled.body.lead)
    }
}
