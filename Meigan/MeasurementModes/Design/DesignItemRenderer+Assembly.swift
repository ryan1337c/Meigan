//
//  DesignItemRenderer+Assembly.swift
//  Meigan
//
//  Overall width / depth / height labels around the selected Design Assembly. The parts' own
//  labels stay hidden (`showsOwnLabels`) so the view remains readable.
//

import RealityKit
import simd

extension DesignItemRenderer {
    struct AssemblyOverlay {
        var segments: [DesignEdgeSegment]
        let labelEntities: [Entity]
    }

    /// Shows overall labels for `bounds`, or removes them for `nil`. Safe to call every frame:
    /// text meshes are rebuilt only when a length changes.
    func setAssemblyBounds(_ bounds: DesignAssemblyBounds?) {
        guard let bounds else {
            removeAssemblyLabels()
            return
        }
        let segments = bounds.labelSegments
        if let current = assemblyOverlay, current.segments.map(\.lengthMeters) == segments.map(\.lengthMeters) {
            guard current.segments != segments else { return }
            assemblyOverlay?.segments = segments
            faceLastCamera()
        } else {
            showAssemblyLabels(for: segments)
        }
    }

    /// Rewrites the overall labels after the panel unit changes.
    func rebuildAssemblyLabels() {
        guard let segments = assemblyOverlay?.segments else { return }
        showAssemblyLabels(for: segments)
    }

    func updateAssemblyBillboards(cameraWorld: SIMD3<Float>, cameraUp: SIMD3<Float>) {
        guard let assemblyOverlay else { return }
        DesignLabelStyle.updateBillboards(
            labels: assemblyOverlay.labelEntities,
            segments: assemblyOverlay.segments,
            cameraWorld: cameraWorld,
            cameraUp: cameraUp
        )
    }

    // MARK: - Private

    private func showAssemblyLabels(for segments: [DesignEdgeSegment]) {
        removeAssemblyLabels()
        let labels = makeEdgeLabelEntities(for: segments)
        for label in labels {
            labelsContainer.addChild(label)
        }
        assemblyOverlay = AssemblyOverlay(segments: segments, labelEntities: labels)
        faceLastCamera()
    }

    private func faceLastCamera() {
        guard let camera = lastLabelCameraWorld, let cameraUp = lastLabelCameraUp else { return }
        updateAssemblyBillboards(cameraWorld: camera, cameraUp: cameraUp)
    }

    private func removeAssemblyLabels() {
        assemblyOverlay?.labelEntities.forEach { $0.removeFromParent() }
        assemblyOverlay = nil
    }
}
