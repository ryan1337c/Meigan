//
//  DeleteAssemblyDialog.swift
//  Meigan
//
//  Confirmation shown before every part of the selected Design Assembly is deleted.
//

import SwiftUI

struct DeleteAssemblyDialog: View {
    /// States how many items will go, such as "Delete 5 items?".
    let title: String
    let onDelete: () -> Void
    let onCancel: () -> Void

    var body: some View {
        DialogScrim(onTapOutside: onCancel) {
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title)
                    .foregroundColor(.red)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
            }

            Text("Every part of this assembly will be removed. This cannot be undone.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 10) {
                Button(role: .destructive, action: onDelete) {
                    Text("Delete")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)

                Button(action: onCancel) {
                    Text("Cancel")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
            }
        }
        // The AR controls behind the scrim stay on screen, so keep VoiceOver inside the dialog.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onCancel)
    }
}
