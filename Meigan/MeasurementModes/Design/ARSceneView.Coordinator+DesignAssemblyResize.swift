//
//  ARSceneView.Coordinator+DesignAssemblyResize.swift
//  Meigan
//
//  Applies the panel's height requests to the selected Design Assembly.
//

import Foundation

/// Reuses the last answer until a part changes, because the scene status is built every frame.
nonisolated struct DesignAssemblyHeightBlockMemo {
    private var parts: [DesignItem] = []
    private var contacts: DesignAssemblyContacts?
    private var block: DesignAssemblyResizeBlock?

    mutating func block(of parts: [DesignItem], contacts: DesignAssemblyContacts) -> DesignAssemblyResizeBlock? {
        if parts != self.parts || contacts != self.contacts {
            self.parts = parts
            self.contacts = contacts
            block = DesignAssemblyGeometry.heightBlock(of: parts, contacts: contacts)
        }
        return block
    }
}

extension ARSceneView.Coordinator {
    /// Resizes the selected assembly to the requested height, or as close to it as fits.
    /// Starts from the assembly as it is now, whatever the panel was showing.
    func applyAssemblyResize(_ request: DesignAssemblyResizeRequest) {
        let state = designCoordinatorState
        guard request.token != state.lastProcessedAssemblyResizeToken else { return }
        state.lastProcessedAssemblyResizeToken = request.token

        // The selection may have changed after the panel sent this.
        if state.selectionController.selectedItemIDs == request.itemIDs,
           let contacts = state.selectionController.assemblyContacts {
            let parts = state.session.items.filter { request.itemIDs.contains($0.id) }
            let resized = DesignAssemblyGeometry.resizeHeight(
                of: parts,
                contacts: contacts,
                to: request.heightMeters,
                fit: currentDesignFit(excluding: request.itemIDs)
            )
            if resized != parts { state.applyChanges(to: resized) }
        }
        publishDesignSceneStatus(hasValidSurface: hasHorizontalDesignSurface, isValidPlacement: true)
    }
}
