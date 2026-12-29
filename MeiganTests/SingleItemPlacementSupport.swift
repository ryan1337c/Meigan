//
//  SingleItemPlacementSupport.swift
//  MeiganTests
//
//  Lets tests place one Design Item from its size and pose.
//

import Foundation
import simd
@testable import Meigan

extension DesignSession {
    @discardableResult
    func place(shape: DesignShape, basePosition: SIMD3<Float>, yaw: Float, planeNormal: SIMD3<Float>) -> DesignItem? {
        let item = DesignItem(shape: shape, basePosition: basePosition, yaw: yaw, planeNormal: planeNormal)
        return place([item]) ? item : nil
    }

    @discardableResult
    func place(
        dimensions: DesignDimensions, basePosition: SIMD3<Float>, yaw: Float, planeNormal: SIMD3<Float>
    ) -> DesignItem? {
        place(shape: .box(dimensions), basePosition: basePosition, yaw: yaw, planeNormal: planeNormal)
    }
}
