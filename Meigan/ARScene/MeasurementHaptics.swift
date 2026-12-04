//
//  MeasurementHaptics.swift
//  Meigan
//
//  One long-lived, prepared haptics generator per kind so the first placement tap doesn't pay
//  for starting the haptic engine. Main thread only.
//

import QuartzCore
import UIKit

enum MeasurementHaptics {
    private static let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private static let notifier = UINotificationFeedbackGenerator()
    private static var lastPrepareTime: CFTimeInterval = 0
    /// A prepared generator goes idle after a couple of seconds; refresh a little before that.
    static let prepareRefreshInterval: CFTimeInterval = 1.5

    static func prepare() {
        mediumImpact.prepare()
        notifier.prepare()
        lastPrepareTime = CACurrentMediaTime()
    }

    /// Cheap enough to call every frame: it only prepares again once the interval has elapsed.
    static func prepareIfIdle() {
        guard CACurrentMediaTime() - lastPrepareTime >= prepareRefreshInterval else { return }
        prepare()
    }

    static func medium() {
        mediumImpact.impactOccurred()
        mediumImpact.prepare()
    }

    static func warning() {
        notifier.notificationOccurred(.warning)
        notifier.prepare()
    }
}
