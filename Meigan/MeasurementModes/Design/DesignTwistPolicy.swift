//
//  DesignTwistPolicy.swift
//  Meigan
//
//  When a two-finger twist may begin, and how far the selected item turns
//  for a given gesture rotation.
//

import Foundation

/// Finger location is ignored: a selected item can be rotated from anywhere on
/// screen, but a twist must not start with nothing selected and must not take
/// over an in-progress one-finger drag.
nonisolated enum DesignTwistPolicy {
    /// The box rotates this many times the two-finger gesture angle.
    static let rotationGain: Float = 1.5

    static func canBegin(hasSelection: Bool, isDragging: Bool) -> Bool {
        hasSelection && !isDragging
    }

    /// Maps a cumulative `UIRotationGestureRecognizer.rotation` onto the item's target yaw.
    static func targetYaw(startYaw: Float, gestureRotation: Float) -> Float {
        startYaw - gestureRotation * rotationGain
    }
}
