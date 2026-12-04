//
//  LidarSweepBanner.swift
//  Meigan
//
//  Dismissible, non-blocking instruction capsule for the LiDAR room-sweep prompt.
//  Matches `OverlayGuideBanner` (dark instruction capsule) plus a trailing close button.
//

import SwiftUI

struct LidarSweepBanner: View {
    var message: String = LidarSweepGuide.message
    var onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(message)
                .font(.callout.weight(.semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.white.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)

            Button(action: onDismiss) {
                Image(systemName: "xmark.circle.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.88))
                    .padding(4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 9)
        .background(
            Capsule()
                .fill(Color.black.opacity(0.42))
        )
        .overlay {
            Capsule()
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }
}
