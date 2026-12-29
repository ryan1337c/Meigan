//
//  DesignModeState+Deletion.swift
//  Meigan
//
//  Deleting the selection: one Design Item goes at once, a Design Assembly asks first.
//

import Foundation

/// Asks the scene to delete exactly these items, and nothing if the selection is no longer them.
nonisolated struct DesignDeleteRequest: Equatable, Sendable {
    let itemIDs: Set<UUID>
    /// Applied once per value.
    let token: Int

    /// What VoiceOver says once the items are gone.
    var announcement: String {
        itemIDs.count == 1 ? "Design item deleted" : "\(itemIDs.count) items deleted"
    }
}

nonisolated extension DesignModeState {
    /// True while something is selected, whether one item or an assembly.
    var canDeleteSelection: Bool { hasSelection }

    /// Question to put to the user, or `nil` while nothing is waiting for an answer.
    var deletionPrompt: String? {
        assemblyAwaitingDeletion.map { "Delete \($0.count) items?" }
    }

    /// Deletes the selected item, or asks first when an assembly is selected.
    /// Returns `true` when the deletion went ahead.
    @discardableResult
    mutating func requestDeletion() -> Bool {
        if let selectedAssembly {
            assemblyAwaitingDeletion = selectedAssembly.itemIDs
            return false
        }
        guard let activeEditItemID else { return false }
        sendDeleteRequest(for: [activeEditItemID])
        return true
    }

    /// Deletes the assembly the prompt asked about. Returns `false` if it is no longer selected.
    @discardableResult
    mutating func confirmAssemblyDeletion() -> Bool {
        guard let itemIDs = assemblyAwaitingDeletion else { return false }
        assemblyAwaitingDeletion = nil
        guard selectedAssembly?.itemIDs == itemIDs else { return false }
        sendDeleteRequest(for: itemIDs)
        return true
    }

    mutating func cancelAssemblyDeletion() {
        assemblyAwaitingDeletion = nil
    }

    /// The prompt is about one particular assembly, so it closes when that is no longer selected.
    mutating func closeDeletionPromptIfOutdated(by status: DesignSceneStatus) {
        if status.selectedAssembly?.itemIDs != assemblyAwaitingDeletion {
            assemblyAwaitingDeletion = nil
        }
    }

    private mutating func sendDeleteRequest(for itemIDs: Set<UUID>) {
        deleteRequest = DesignDeleteRequest(itemIDs: itemIDs, token: (deleteRequest?.token ?? 0) + 1)
    }
}
