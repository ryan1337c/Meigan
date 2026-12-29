//
//  DesignItemRenderer+Selection.swift
//  Meigan
//
//  Selection highlights, hit-test collision shapes, live item updates/removal,
//  and RealityKit AccessibilityComponent labels for placed Design Items.
//

import Foundation
import RealityKit
import UIKit
import simd

extension DesignItemRenderer {
    /// Attaches a hit-test collision shape matching `item.shape` and VoiceOver
    /// accessibility metadata to a newly placed Design Item visual.
    func attachPlacedItemMetadata(
        to visual: RenderedItem,
        for item: DesignItem
    ) {
        updateHitCollisionShape(for: item.shape, on: visual)
        entityItemIDMap[ObjectIdentifier(visual.fill)] = item.id
        applyAccessibilityComponent(to: visual.fill, item: item, isSelected: selectedItemIDs.contains(item.id))
    }

    /// Keeps `visual.fill.collision` aligned with `shape.localBounds` for both unit-box
    /// (scaled/centered entity) and custom indexed triangle meshes (unit scale at local origin).
    func updateHitCollisionShape(for shape: DesignShape, on visual: RenderedItem) {
        let collisionShape: ShapeResource
        switch shape.meshDescriptor {
        case .unitBox:
            collisionShape = .generateBox(size: SIMD3<Float>(repeating: 1))
        case .indexedTriangles:
            let bounds = shape.localBounds
            collisionShape = ShapeResource
                .generateBox(size: bounds.extents)
                .offsetBy(translation: bounds.center)
        }
        visual.fill.collision = CollisionComponent(shapes: [collisionShape])
    }

    /// Resolves a hit-tested RealityKit entity back to its owning placed `DesignItem.id`.
    func placedItemID(for entity: Entity) -> UUID? {
        var current: Entity? = entity
        while let node = current {
            if let id = entityItemIDMap[ObjectIdentifier(node)] {
                return id
            }
            current = node.parent
        }
        return nil
    }

    /// Updates a placed Design Item's pose, geometry, edge labels, and accessibility label in place.
    func updatePlacedItem(_ item: DesignItem) {
        guard let index = placedEntries.firstIndex(where: { $0.item.id == item.id }) else { return }
        let oldShape = placedEntries[index].item.shape
        let visual = placedEntries[index].visual

        placedEntries[index].item = item
        visual.root.position = item.renderOrigin
        visual.root.orientation = item.worldOrientation

        if oldShape != item.shape {
            let isSelected = selectedItemIDs.contains(item.id)
            let edgeMat: UnlitMaterial = isSelected
                ? (isSelectedBlockedTint ? coralEdgeMaterial : selectedEdgeMaterial)
                : normalEdgeMaterial
            applyShape(
                item.shape,
                to: visual,
                edgeMaterial: edgeMat,
                edgeMultiplier: isSelected ? Style.selectedEdgeMultiplier : 1.0
            )
            updateHitCollisionShape(for: item.shape, on: visual)
            updateOwnLabels(at: index)
            applyAccessibilityComponent(to: visual.fill, item: item, isSelected: isSelected)
        }
    }

    /// Removes a single placed Design Item's 3D visual and edge labels.
    func removePlacedItem(id: UUID) {
        guard let index = placedEntries.firstIndex(where: { $0.item.id == id }) else { return }
        let entry = placedEntries.remove(at: index)
        entityItemIDMap.removeValue(forKey: ObjectIdentifier(entry.visual.fill))
        entry.visual.root.removeFromParent()
        for label in entry.labelEntities {
            label.removeFromParent()
        }
        selectedItemIDs.remove(id)
        if selectedItemIDs.isEmpty {
            isSelectedBlockedTint = false
        }
    }

    /// An item's own edge labels show only while it is the whole selection.
    func showsOwnLabels(_ id: UUID) -> Bool {
        selectedItemIDs == [id]
    }

    /// Rebuilds an item's edge labels if it shows any, or removes them. Text meshes are slow to
    /// build, so hidden labels are never made: a pinch resizes every part on each step.
    func updateOwnLabels(at index: Int) {
        let entry = placedEntries[index]
        entry.labelEntities.forEach { $0.removeFromParent() }
        guard showsOwnLabels(entry.item.id) else {
            placedEntries[index].labelEntities = []
            return
        }
        let labels = makeEdgeLabelEntities(for: entry.item)
        Self.attachEdgeLabels(labels, to: entry.visual, of: entry.item)
        placedEntries[index].labelEntities = labels
        if let camera = lastLabelCameraWorld, let cameraUp = lastLabelCameraUp {
            Self.updateLabelBillboards(placedEntries[index], cameraWorld: camera, cameraUp: cameraUp)
        }
    }

    /// Applies selection highlight (thicker bright white-cyan edges) or temporary coral-red
    /// contact tint to every selected item, restoring normal sky-blue on all other items.
    func setSelectedItems(_ ids: Set<UUID>, isBlockedTint: Bool = false) {
        let previousIDs = selectedItemIDs
        let previousBlocked = isSelectedBlockedTint
        guard ids != previousIDs || isBlockedTint != previousBlocked else { return }
        // Same selection, only the red/normal tint flips: swap materials, keep geometry.
        let isTintOnlyChange = ids == previousIDs

        selectedItemIDs = ids
        isSelectedBlockedTint = !ids.isEmpty && isBlockedTint

        for (index, entry) in placedEntries.enumerated() {
            let itemID = entry.item.id
            guard ids.contains(itemID) || previousIDs.contains(itemID) else { continue }
            let isSelected = ids.contains(itemID)
            let fillMat: UnlitMaterial
            let edgeMat: UnlitMaterial
            let edgeMult: Float

            if isSelected {
                fillMat = isBlockedTint ? coralFillMaterial : selectedFillMaterial
                edgeMat = isBlockedTint ? coralEdgeMaterial : selectedEdgeMaterial
                edgeMult = Style.selectedEdgeMultiplier
            } else {
                fillMat = normalFillMaterial
                edgeMat = normalEdgeMaterial
                edgeMult = 1.0
            }

            entry.visual.fill.model?.materials = [fillMat]
            for edge in entry.visual.edges {
                edge.model?.materials = [edgeMat]
            }
            guard !isTintOnlyChange else { continue }
            applyShape(entry.item.shape, to: entry.visual, edgeMaterial: edgeMat, edgeMultiplier: edgeMult)
            updateAccessibilitySelection(on: entry.visual.fill, isSelected: isSelected)
            updateOwnLabels(at: index)
        }
    }

    func applyAccessibilityComponent(
        to entity: Entity,
        item: DesignItem,
        isSelected: Bool
    ) {
        if #available(iOS 17.0, *) {
            var component = AccessibilityComponent()
            component.isAccessibilityElement = true
            component.label = LocalizedStringResource(
                stringLiteral: Self.accessibilityLabel(for: item.shape, unit: labelUnit)
            )
            component.traits = isSelected ? [.button, .selected] : [.button]
            entity.components.set(component)
        }
    }

    private func updateAccessibilitySelection(on entity: Entity, isSelected: Bool) {
        if #available(iOS 17.0, *) {
            guard var component = entity.components[AccessibilityComponent.self] else { return }
            component.traits = isSelected ? [.button, .selected] : [.button]
            entity.components.set(component)
        }
    }

    static func accessibilityLabel(for shape: DesignShape, unit: DesignInputUnit) -> String {
        shape.accessibilityLabel { meters in
            unit.formatForMesh3D(meters: meters)
        }
    }

    static func accessibilityLabel(for dimensions: DesignDimensions, unit: DesignInputUnit) -> String {
        accessibilityLabel(for: .box(dimensions), unit: unit)
    }

    /// Parents each label to the item visual at the local edge midpoint, so the
    /// labels inherit drag, rotation and level changes from `visual.root`.
    static func attachEdgeLabels(_ labels: [Entity], to visual: RenderedItem, of item: DesignItem) {
        for (label, segment) in zip(labels, item.shape.localLabelSegments) {
            label.removeFromParent()
            label.position = (segment.start + segment.end) * 0.5
            visual.root.addChild(label)
        }
    }

    /// World-space label edges from the item's live visual pose (not a stored copy of the item).
    static func worldEdgeLabelSegments(for entry: PlacedEntry) -> [DesignEdgeSegment] {
        let root = entry.visual.root
        return entry.item.shape.localLabelSegments.map { segment in
            DesignEdgeSegment(
                start: root.convert(position: segment.start, to: nil),
                end: root.convert(position: segment.end, to: nil),
                lengthMeters: segment.lengthMeters
            )
        }
    }
}
