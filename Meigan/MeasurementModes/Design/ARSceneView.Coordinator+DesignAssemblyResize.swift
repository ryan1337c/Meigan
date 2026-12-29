//
//  ARSceneView.Coordinator+DesignAssemblyResize.swift
//  Meigan
//
//  Applies the panel's size requests to the selected Design Assembly.
//

import Foundation
import simd

/// Reuses the last answer until the parts change relative to each other, because the scene status is
/// built every frame, also while the assembly is dragged.
nonisolated struct DesignAssemblyResizeBlocksMemo {
    /// Parts that moved this equally have only been moved together.
    private static let sameMoveMeters: Float = 0.00001

    private var parts: [DesignItem] = []
    private var contacts: DesignAssemblyContacts?
    private var layout: DesignAssemblyLayout?
    private var blocks: [DesignAssemblyDimension: DesignAssemblyResizeBlock] = [:]

    mutating func blocks(
        of parts: [DesignItem],
        contacts: DesignAssemblyContacts,
        layout: DesignAssemblyLayout
    ) -> [DesignAssemblyDimension: DesignAssemblyResizeBlock] {
        if !isSameArrangement(parts) || contacts != self.contacts || layout != self.layout {
            self.parts = parts
            self.contacts = contacts
            self.layout = layout
            blocks = DesignAssemblyGeometry.resizeBlocks(of: parts, contacts: contacts, layout: layout)
        }
        return blocks
    }

    private func isSameArrangement(_ parts: [DesignItem]) -> Bool {
        guard parts.count == self.parts.count, let first = parts.first, let firstBefore = self.parts.first else { return false }
        let move = first.basePosition - firstBefore.basePosition
        return zip(parts, self.parts).allSatisfy { now, before in
            now.id == before.id && now.shape == before.shape && now.orientation == before.orientation
                && simd_distance(now.basePosition - before.basePosition, move) <= Self.sameMoveMeters
        }
    }
}

extension ARSceneView.Coordinator {
    /// Resizes the selected assembly to the requested width, depth or height, or as close to it as fits.
    /// Starts from the assembly as it is now, whatever the panel was showing.
    func applyAssemblyResize(_ request: DesignAssemblyResizeRequest) {
        let state = designCoordinatorState
        guard request.token != state.lastProcessedAssemblyResizeToken else { return }
        state.lastProcessedAssemblyResizeToken = request.token

        // The next step of a pinch would overwrite it, and the selection may have changed after the
        // panel sent it.
        if state.pinchController?.isPinching != true,
           state.selectionController.selectedItemIDs == request.itemIDs,
           let contacts = state.selectionController.assemblyContacts,
           let layout = state.selectionController.assemblyLayout {
            let parts = state.session.items.filter { request.itemIDs.contains($0.id) }
            let resized = DesignAssemblyGeometry.resize(
                request.dimension,
                of: parts,
                contacts: contacts,
                layout: layout,
                to: request.meters,
                fit: currentDesignFit(excluding: request.itemIDs)
            )
            if resized != parts { state.applyChanges(to: resized) }
        }
        publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
    }
}
