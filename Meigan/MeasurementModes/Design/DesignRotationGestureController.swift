//
//  DesignRotationGestureController.swift
//  Meigan
//
//  Two-finger rotation for the selected Design Item: a twist recognizer (yaw) and a
//  two-finger pan (trackball tilt) recognized together, arbitrated per gesture by
//  `DesignRotationGestureArbiter`, and applied through `DesignRotationController`.
//

import Foundation
import RealityKit
import UIKit
import simd

@MainActor
final class DesignRotationGestureController: NSObject, UIGestureRecognizerDelegate {
    private weak var coordinator: ARSceneView.Coordinator?
    private weak var view: UIView?
    private let isDragging: () -> Bool

    private let twistRecognizer = UIRotationGestureRecognizer()
    private let tiltRecognizer = UIPanGestureRecognizer()

    private var arbiter = DesignRotationGestureArbiter()
    /// Cumulative motion so far; held when one recognizer ends before the other.
    private var lastTwist: Float = 0
    private var lastSlide = SIMD2<Float>(0, 0)
    private var twistBaseline: Float = 0
    private var slideBaseline = SIMD2<Float>(0, 0)

    private(set) var isActive = false

    init(coordinator: ARSceneView.Coordinator, view: UIView, isDragging: @escaping () -> Bool) {
        self.coordinator = coordinator
        self.view = view
        self.isDragging = isDragging
        super.init()

        twistRecognizer.addTarget(self, action: #selector(handleGesture(_:)))
        tiltRecognizer.addTarget(self, action: #selector(handleGesture(_:)))
        tiltRecognizer.minimumNumberOfTouches = 2
        tiltRecognizer.maximumNumberOfTouches = 2
        for recognizer in [twistRecognizer, tiltRecognizer] as [UIGestureRecognizer] {
            recognizer.cancelsTouchesInView = false
            recognizer.delegate = self
            view.addGestureRecognizer(recognizer)
        }
    }

    /// Stops tracking the current gesture (the rotation controller decides what to keep).
    func cancel() {
        isActive = false
        resetTracking()
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let coordinator, coordinator.isDesignMode else { return false }
        return DesignTwistPolicy.canBegin(
            hasSelection: coordinator.designCoordinatorState.selectionController.selectedItemID != nil,
            isDragging: isDragging()
        )
    }

    /// Twist and tilt run together so the arbiter can pick one; nothing else runs alongside.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        let mine: [UIGestureRecognizer] = [twistRecognizer, tiltRecognizer]
        return mine.contains(gestureRecognizer) && mine.contains(otherGestureRecognizer)
    }

    // MARK: - Handling

    @objc private func handleGesture(_ recognizer: UIGestureRecognizer) {
        guard let coordinator, coordinator.isDesignMode else { return }
        let rotation = coordinator.designCoordinatorState.rotationController

        switch recognizer.state {
        case .began:
            guard !isActive else { break }
            guard !isDragging(),
                  let selectedID = coordinator.designCoordinatorState.selectionController.selectedItemID,
                  rotation?.begin(itemID: selectedID) == true
            else { return }
            isActive = true
            resetTracking()
            applyCurrentMotion(rotation)

        case .changed:
            guard isActive else { return }
            applyCurrentMotion(rotation)

        case .ended, .cancelled, .failed:
            guard isActive, !isRecognizing(twistRecognizer), !isRecognizing(tiltRecognizer) else { return }
            isActive = false
            rotation?.finish()

        default:
            break
        }
    }

    private func applyCurrentMotion(_ rotation: DesignRotationController?) {
        guard let rotation, let start = rotation.startOrientation else { return }
        if isRecognizing(twistRecognizer) {
            lastTwist = Float(twistRecognizer.rotation)
        }
        if isRecognizing(tiltRecognizer) {
            let translation = tiltRecognizer.translation(in: view)
            lastSlide = SIMD2<Float>(Float(translation.x), Float(translation.y))
        }
        let twist = lastTwist
        let slide = lastSlide
        let previous = arbiter.mode
        let mode = arbiter.update(twistRadians: twist, slidePoints: slide)
        if previous == .undecided, mode != .undecided {
            // Measure from the lock-in point so leaving the dead zone does not jump.
            twistBaseline = twist
            slideBaseline = slide
        }

        switch mode {
        case .undecided:
            return
        case .twist:
            rotation.update(to: DesignTwistPolicy.orientation(from: start, gestureRotation: twist - twistBaseline))
        case .tilt:
            rotation.update(to: DesignTiltPolicy.orientation(from: start, slidePoints: slide - slideBaseline))
        }
    }

    private func resetTracking() {
        arbiter = DesignRotationGestureArbiter()
        lastTwist = 0
        lastSlide = .zero
        twistBaseline = 0
        slideBaseline = .zero
    }

    private func isRecognizing(_ recognizer: UIGestureRecognizer) -> Bool {
        recognizer.state == .began || recognizer.state == .changed
    }
}
