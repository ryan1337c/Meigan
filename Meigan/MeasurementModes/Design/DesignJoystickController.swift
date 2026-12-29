//
//  DesignJoystickController.swift
//  Meigan
//
//  Turns a held joystick push into continuous rotation of the selected Design Item: a display
//  link advances the pose by elapsed time, and `DesignRotationController` applies it (red while
//  blocked, reverted or settled on release).
//

import ARKit
import QuartzCore
import RealityKit
import simd

@MainActor
final class DesignJoystickController {
    /// Longest step applied at once, so a stall doesn't make the item jump.
    private static let maximumStep: TimeInterval = 0.1

    private weak var coordinator: ARSceneView.Coordinator?
    private var deflection: SIMD2<Float>?
    /// True from the first rotation of a push until the finger lifts.
    private var hasRotatedThisPush = false
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?
    /// Heading of the camera's right axis, kept for when the camera gives no usable one.
    private var screenRightYaw: Float?

    init(coordinator: ARSceneView.Coordinator) {
        self.coordinator = coordinator
    }

    var isRotating: Bool {
        hasRotatedThisPush && coordinator?.designCoordinatorState.rotationController?.isActive == true
    }

    /// True while a finger is on the joystick, even before it has pushed far enough to rotate.
    var isTouched: Bool { deflection != nil }

    /// Latest push from SwiftUI; `nil` releases the joystick.
    func setDeflection(_ newValue: SIMD2<Float>?) {
        guard newValue != deflection else { return }
        deflection = newValue
        guard newValue != nil else {
            release()
            return
        }
        startDisplayLinkIfNeeded()
    }

    /// Rotates by one time step of the current push.
    func advance(by elapsed: TimeInterval) {
        guard let deflection, DesignJoystickRotation.isRotating(deflection),
              let state = coordinator?.designCoordinatorState,
              let rotation = state.rotationController,
              beginIfNeeded(rotation, state: state),
              let orientation = rotation.currentOrientation
        else { return }
        let step = DesignJoystickRotation.increment(
            deflection: deflection,
            screenRight: horizontalScreenRight(fallbackYaw: state.lastPreviewYaw),
            elapsed: Float(min(elapsed, Self.maximumStep))
        )
        rotation.update(to: simd_normalize(step * orientation))
    }

    // MARK: - Private

    /// Starts rotating the selection. If the rotation was ended elsewhere (a new selection, a
    /// delete, a panel edit), the same push doesn't start another one.
    private func beginIfNeeded(_ rotation: DesignRotationController, state: DesignCoordinatorState) -> Bool {
        if hasRotatedThisPush { return rotation.isActive }
        guard state.manipulationHandler?.isDragging != true,
              state.pinchController?.isPinching != true,
              let selectedID = state.selectionController.selectedItemID,
              rotation.begin(itemID: selectedID)
        else { return false }
        hasRotatedThisPush = true
        return true
    }

    private func release() {
        stopDisplayLink()
        if isRotating {
            coordinator?.designCoordinatorState.rotationController?.finish(settlingTilt: true)
        }
        hasRotatedThisPush = false
        screenRightYaw = nil
    }

    private func horizontalScreenRight(fallbackYaw: Float) -> SIMD3<Float> {
        var yaw = screenRightYaw ?? fallbackYaw
        if let arView = coordinator?.arView, let frame = arView.session.currentFrame {
            yaw = DesignItem.previewYawAlignedToScreen(
                screenRightWorld: DesignMeasurementMode.screenRightWorld(in: arView, frame: frame),
                fallbackYaw: yaw
            )
        }
        screenRightYaw = yaw
        return simd_act(DesignOrientation.upright(yaw: yaw), SIMD3<Float>(1, 0, 0))
    }

    // MARK: - Display link

    private func startDisplayLinkIfNeeded() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
        lastTimestamp = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        // The link retains its target, so it has to be stopped once the scene is gone.
        guard coordinator != nil else {
            stopDisplayLink()
            return
        }
        let elapsed = lastTimestamp.map { link.timestamp - $0 } ?? link.duration
        lastTimestamp = link.timestamp
        advance(by: elapsed)
    }
}
