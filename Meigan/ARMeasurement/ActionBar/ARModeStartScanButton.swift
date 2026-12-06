//
//  ARModeStartScanButton.swift
//  Meigan
//
//  Flatten's "Start Scan" capsule, shown inside the action bar (phones) or above the footer (large screens).
//

import SwiftUI

struct ARModeStartScanButton: View {
    let isReady: Bool
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Start Scan", systemImage: "viewfinder")
                .font(.headline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .foregroundColor(.white)
        .background(isReady ? Color(red: 0.38, green: 0.58, blue: 0.92) : Color.white.opacity(0.22))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.white.opacity(isReady ? 0 : 0.35), lineWidth: 1)
        )
        .disabled(!isReady || isBusy)
        .opacity(isReady && !isBusy ? 1 : 0.72)
    }
}
