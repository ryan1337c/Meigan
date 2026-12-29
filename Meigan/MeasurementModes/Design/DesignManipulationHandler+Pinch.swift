//
//  DesignManipulationHandler+Pinch.swift
//  Meigan
//
//  Passes the two-finger pinch on the AR view to `DesignPinchController`.
//

import UIKit

extension DesignManipulationHandler {
    @objc func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        switch recognizer.state {
        case .began:
            // The fingers have already moved a little by now; measure from here so the size doesn't jump.
            recognizer.scale = 1
            pinchController?.begin()

        case .changed:
            // The recognizer keeps going on one finger, where its scale means nothing.
            guard recognizer.numberOfTouches >= 2 else {
                pinchController?.end()
                return
            }
            pinchController?.update(scale: Double(recognizer.scale))

        case .ended, .cancelled, .failed:
            pinchController?.end()

        default:
            break
        }
    }
}
