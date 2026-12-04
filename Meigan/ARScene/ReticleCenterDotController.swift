//
//  ReticleCenterDotController.swift
//  Meigan
//
//  2D crosshair dot overlaid on the AR view. Position comes from
//  `ARView.project` of the ring's world center so the dot cannot drift off
//  the rings. Hidden until the view has a real, stable size.
//

import RealityKit
import UIKit

final class ReticleCenterDotController {
    static let diameter: CGFloat = 6
    private static let stableFramesNeeded = 2

    private let view: UIView
    private var lastSize: CGSize = .zero
    private var settledFrameCount = 0

    init() {
        let dot = UIView(frame: CGRect(x: 0, y: 0, width: Self.diameter, height: Self.diameter))
        dot.backgroundColor = .white
        dot.layer.cornerRadius = Self.diameter / 2
        dot.isUserInteractionEnabled = false
        dot.isHidden = true
        dot.accessibilityIdentifier = "reticleCenterDot"
        view = dot
    }

    func attach(to arView: ARView) {
        if view.superview !== arView {
            view.removeFromSuperview()
            arView.addSubview(view)
        }
        arView.bringSubviewToFront(view)
    }

    func detach() {
        view.removeFromSuperview()
        lastSize = .zero
        settledFrameCount = 0
        view.isHidden = true
    }

    func hide() {
        view.isHidden = true
    }

    /// `true` once `size` has been large enough and unchanged for a couple of frames.
    func noteViewSize(_ size: CGSize) -> Bool {
        guard ReticleRayLock.isSettledViewSize(size) else {
            lastSize = size
            settledFrameCount = 0
            hide()
            return false
        }
        let changed = abs(size.width - lastSize.width) > 0.5
            || abs(size.height - lastSize.height) > 0.5
        lastSize = size
        if changed {
            settledFrameCount = 1
            hide()
            return false
        }
        settledFrameCount += 1
        return settledFrameCount >= Self.stableFramesNeeded
    }

    /// Places the dot at `projectedPoint`, or at the view center if projection failed.
    /// Hidden when `visible` is false.
    func update(projectedPoint: CGPoint?, in arView: ARView, visible: Bool) {
        guard visible else {
            hide()
            return
        }
        attach(to: arView)
        let point = projectedPoint ?? CGPoint(x: arView.bounds.midX, y: arView.bounds.midY)
        view.center = point
        view.isHidden = false
        arView.bringSubviewToFront(view)
    }
}
