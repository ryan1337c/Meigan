//
//  DesignCopyTests.swift
//  MeiganTests
//
//  Copying one Design Item: Copy is requested from the panel, travels through the coordinator
//  as it does in the app, and + places the previewed copy (no AR frame, so no scene checks).
//

import CoreGraphics
import Foundation
import RealityKit
import Testing
import simd
@testable import Meigan

@MainActor
struct DesignCopyTests {
    private let posix = Locale(identifier: "en_US_POSIX")
    private let up = SIMD3<Float>(0, 1, 0)

    /// Sizes that no unit can show exactly, so rounding through the panel text would be noticed.
    private func unroundedBox() throws -> DesignShape {
        .box(try #require(DesignDimensions(
            widthMeters: 0.1234567, depthMeters: 0.2345678, heightMeters: 0.7034321
        )))
    }

    private func tilt(pitch: Float, yaw: Float, roll: Float) -> simd_quatf {
        DesignOrientation.quaternion(from: DesignEulerAngles(degrees: pitch, yaw, roll))
    }

    private func angle(_ a: simd_quatf, _ b: simd_quatf) -> Float {
        2 * acosf(min(1, abs(simd_dot(a.vector, b.vector))))
    }

    /// Panel and coordinator with one item placed at `orientation` and selected.
    private func harness(
        selecting shape: DesignShape,
        orientation: simd_quatf = DesignOrientation.upright(yaw: 0),
        unit: DesignInputUnit = .centimeters,
        newItemWidth: String? = nil
    ) async throws -> (DesignPanelHarness, DesignItem) {
        let harness = DesignPanelHarness(unit: unit, locale: posix)
        if let newItemWidth { harness.state.draft.widthText = newItemWidth }
        let placed = try harness.place(shape, at: SIMD3<Float>(0, 0, -1))
        let design = harness.coordinator.designCoordinatorState
        let original = try #require(design.session.update(placed.reoriented(to: orientation, contactY: 0)))
        harness.coordinator.handleDesignSceneTap(hitItemID: original.id)
        await harness.settle()
        return (harness, original)
    }

    private func copySelection(_ harness: DesignPanelHarness) async {
        harness.state.copySelection()
        await harness.settle()
    }

    // MARK: - Starting a copy

    @Test func copyIsOfferedOnlyWhileOneItemIsSelected() async throws {
        let (harness, _) = try await harness(selecting: try unroundedBox())
        #expect(harness.state.canCopySelection)

        harness.coordinator.handleDesignSceneTap(hitItemID: nil)
        await harness.settle()
        #expect(!harness.state.canCopySelection)

        var assembly = DesignModeState(initialUnit: .centimeters, isSeeded: true)
        let table = DesignAssemblySummary(partCount: 5, widthMeters: 1.2, depthMeters: 0.6, heightMeters: 0.74)
        assembly.sceneStatus = DesignSceneStatus(placedItemCount: 5, selectedAssembly: table)
        assembly.syncFromSceneStatus(assembly.sceneStatus, locale: posix)
        #expect(!assembly.canCopySelection)
    }

    @Test(arguments: DesignInputUnit.allCases)
    func copyDeselectsAndPreviewsTheExactShape(unit: DesignInputUnit) async throws {
        let shape = try unroundedBox()
        let (harness, original) = try await harness(selecting: shape, unit: unit)

        await copySelection(harness)

        #expect(!harness.state.hasSelection)
        #expect(harness.state.isCopying)
        #expect(!harness.state.canCopySelection)
        let design = harness.coordinator.designCoordinatorState
        #expect(!design.selectionController.isSelected)
        #expect(design.placementTemplate?.parts.map(\.shape) == [shape])
        #expect(design.session.items == [original])
    }

    @Test func everyShapeIsCopiedExactly() async throws {
        let ring = try #require(DesignTorusDimensions(outerDiameterMeters: 0.0512345, tubeDiameterMeters: 0.0154321))
        let shapes = DesignShapeCatalog.entries.map(\.defaultShape) + [.torus(ring)]
        for shape in shapes {
            let (harness, _) = try await harness(selecting: shape)
            await copySelection(harness)
            #expect(harness.coordinator.designCoordinatorState.placementTemplate?.parts.map(\.shape) == [shape])
        }
    }

    // MARK: - Aiming and placing

    /// Aims the preview at `target` from `camera`, as one frame of the AR update loop does.
    private func aim(_ harness: DesignPanelHarness, at target: SIMD3<Float>, from camera: SIMD3<Float>) {
        let design = harness.coordinator.designCoordinatorState
        if design.renderer == nil {
            design.renderer = DesignItemRenderer(in: ARView(frame: .zero))
        }
        harness.coordinator.latestReticleSurfaceNormal = up
        DesignMeasurementMode(host: harness.coordinator)
            .updateAfterReticle(reticleWorld: target, camWorld: camera, camUp: up)
    }

    /// Taps + with the reticle at `target`; returns the item it added.
    @discardableResult
    private func tapPlus(_ harness: DesignPanelHarness, at target: SIMD3<Float>) -> DesignItem? {
        let session = harness.coordinator.designCoordinatorState.session
        let countBefore = session.count
        harness.coordinator.latestReticleSurfaceNormal = up
        DesignMeasurementMode(host: harness.coordinator).placeMark(at: target)
        return session.count > countBefore ? session.items.last : nil
    }

    @Test func tiltedCopyRestsOnItsLowestPointAndFacesTheCamera() async throws {
        let shape = try unroundedBox()
        let (harness, original) = try await harness(selecting: shape, orientation: tilt(pitch: 20, yaw: 50, roll: 30))
        await copySelection(harness)

        // The camera is on the target's +X side, which is a heading of 90 degrees.
        let target = SIMD3<Float>(2, 0.4, -3)
        aim(harness, at: target, from: target + SIMD3<Float>(1.5, 1, 0))
        let preview = try #require(harness.coordinator.designCoordinatorState.renderer).previewParts[0].visual.root
        #expect(preview.isEnabled)
        #expect(angle(preview.orientation, tilt(pitch: 20, yaw: 90, roll: 30)) < 1e-2)

        let copy = try #require(tapPlus(harness, at: target))
        #expect(copy.shape == shape)
        #expect(copy.id != original.id)
        #expect(angle(copy.orientation, tilt(pitch: 20, yaw: 90, roll: 30)) < 1e-2)
        #expect(abs(copy.lowestY - 0.4) < 1e-4)
        #expect(abs(copy.centerPosition.x - 2) < 1e-4 && abs(copy.centerPosition.z + 3) < 1e-4)
        #expect(simd_distance(preview.position, copy.renderOrigin) < 1e-4)
        #expect(harness.coordinator.designCoordinatorState.session.item(withID: original.id) == original)
    }

    @Test func eachPlusPlacesAnIdenticalCopyUntilTheLimit() async throws {
        let (harness, original) = try await harness(selecting: try unroundedBox(), orientation: tilt(pitch: 0, yaw: 0, roll: 25))
        await copySelection(harness)
        let session = harness.coordinator.designCoordinatorState.session

        for index in 1..<session.maxCount {
            let copy = try #require(tapPlus(harness, at: SIMD3<Float>(Float(index) * 2, 0, 0)))
            await harness.settle()
            #expect(copy.shape == original.shape)
            #expect(angle(copy.orientation, original.orientation) < 1e-2)
            #expect(harness.state.isCopying)
        }
        #expect(session.isAtLimit)
        #expect(tapPlus(harness, at: SIMD3<Float>(50, 0, 0)) == nil)
        #expect(session.items.first == original)
    }

    @Test func aCopyThatDoesNotFitIsNotPlaced() async throws {
        let (harness, _) = try await harness(selecting: try unroundedBox())
        await copySelection(harness)
        harness.coordinator.designCoordinatorState.fitHysteresis.record(.blockedWhole, at: 0)
        #expect(tapPlus(harness, at: SIMD3<Float>(3, 0, 0)) == nil)
    }

    @Test func previewStaysHiddenUntilTheReticleLeavesATiltedCopy() async throws {
        // A 1 m post lying on its side reaches 50 cm from its centre, but its upright base only 2.5 cm.
        let post = DesignShape.box(try #require(DesignDimensions(
            widthMeters: 0.05, depthMeters: 0.05, heightMeters: 1
        )))
        let (harness, _) = try await harness(selecting: post, orientation: tilt(pitch: 0, yaw: 0, roll: 90))
        await copySelection(harness)
        let design = harness.coordinator.designCoordinatorState

        let target = SIMD3<Float>(3, 0, 0)
        let camera = target + SIMD3<Float>(0, 1, 2) // heading 0: the post lies along X
        aim(harness, at: target, from: camera)
        try #require(tapPlus(harness, at: target) != nil)

        aim(harness, at: target + SIMD3<Float>(0.4, 0, 0), from: camera)
        #expect(design.previewSuppression != nil)
        aim(harness, at: target + SIMD3<Float>(0.6, 0, 0), from: camera)
        #expect(design.previewSuppression == nil)
    }

    // MARK: - While copying

    @Test func editingThePreviewChangesTheNextCopyAndNotTheOriginal() async throws {
        let (harness, original) = try await harness(selecting: try unroundedBox(), orientation: tilt(pitch: 0, yaw: 0, roll: 40))
        await copySelection(harness)

        harness.state.draft.setValue(120, for: .height, locale: posix)
        await harness.settle()
        let copy = try #require(tapPlus(harness, at: SIMD3<Float>(3, 0, 0)))

        #expect(copy.shape.parameterValue(for: .height) == 1.2)
        #expect(copy.shape.parameterValue(for: .width) == 0.1234567)
        #expect(angle(copy.orientation, original.orientation) < 1e-2)
        #expect(abs(copy.lowestY) < 1e-4)
        #expect(harness.coordinator.designCoordinatorState.session.item(withID: original.id) == original)
    }

    @Test func copyingResumesAfterAnotherItemWasSelected() async throws {
        let shape = try unroundedBox()
        let (harness, original) = try await harness(selecting: shape, orientation: tilt(pitch: 0, yaw: 0, roll: 40))
        let sphere = DesignShapeCatalog.entry(for: .sphere).defaultShape
        let other = try harness.place(sphere, at: SIMD3<Float>(5, 0, 0))
        await copySelection(harness)

        harness.coordinator.handleDesignSceneTap(hitItemID: other.id)
        await harness.settle()
        #expect(harness.state.validatedShape(locale: posix) == sphere)
        harness.coordinator.handleDesignSceneTap(hitItemID: nil)
        await harness.settle()

        let copy = try #require(tapPlus(harness, at: SIMD3<Float>(3, 0, 0)))
        #expect(copy.shape == shape)
        #expect(angle(copy.orientation, original.orientation) < 1e-2)
    }

    @Test func copyingAnUprightItemNextDropsTheEarlierTilt() async throws {
        let (harness, _) = try await harness(
            selecting: try unroundedBox(), orientation: tilt(pitch: 0, yaw: 0, roll: 40), newItemWidth: "33"
        )
        let cylinder = DesignShapeCatalog.entry(for: .cylinder).defaultShape
        let other = try harness.place(cylinder, at: SIMD3<Float>(5, 0, 0))
        await copySelection(harness)
        harness.coordinator.handleDesignSceneTap(hitItemID: other.id)
        await harness.settle()
        await copySelection(harness)

        let copy = try #require(tapPlus(harness, at: SIMD3<Float>(3, 0, 0)))
        #expect(copy.shape == cylinder)
        #expect(copy.isUpright)

        harness.state.endCopying(locale: posix)
        #expect(harness.state.draft.widthText == "33")
    }

    @Test func copyShowsAPreviewThatWasHidden() async throws {
        let (harness, _) = try await harness(selecting: try unroundedBox())
        harness.state.isPreviewHidden = true
        await copySelection(harness)
        #expect(!harness.state.isPreviewHidden)
    }

    // MARK: - Ending a copy

    @Test(arguments: [DesignShapeKind.box, .sphere])
    func choosingAnyShapeEndsCopyingAndKeepsTheNewItemSize(kind: DesignShapeKind) async throws {
        // The picker was on Cuboid before copying, so choosing Cuboid must count as a choice too.
        let (harness, _) = try await harness(
            selecting: DesignShapeCatalog.entry(for: .cone).defaultShape,
            orientation: tilt(pitch: 0, yaw: 0, roll: 40),
            newItemWidth: "33"
        )
        await copySelection(harness)

        harness.state.selectShapeKind(kind, locale: posix)
        await harness.settle()
        #expect(!harness.state.isCopying)
        #expect(harness.state.selectedShapeKind == kind)
        let placed = try #require(tapPlus(harness, at: SIMD3<Float>(3, 0, 0)))
        #expect(placed.shape.kind == kind)
        #expect(placed.isUpright)

        harness.state.selectShapeKind(.box, locale: posix)
        #expect(harness.state.draft.widthText == "33")
    }

    @Test func leavingDesignModeEndsCopyingInTheCurrentUnit() async throws {
        let (harness, _) = try await harness(selecting: try unroundedBox(), newItemWidth: "33")
        await copySelection(harness)
        harness.state.draft.switchUnit(to: .meters, locale: posix)

        harness.state.endCopying(locale: posix)
        harness.state.syncFromSceneStatus(harness.state.sceneStatus, locale: posix) // as on return
        #expect(!harness.state.isCopying)
        #expect(harness.state.draft.unit == .meters)
        #expect(harness.state.draft.widthText == "0.33")
    }

    @Test func leavingWithAnItemSelectedDoesNotBringTheCopyBack() async throws {
        let (harness, original) = try await harness(selecting: try unroundedBox(), newItemWidth: "33")
        await copySelection(harness)
        harness.coordinator.handleDesignSceneTap(hitItemID: original.id)
        await harness.settle()

        harness.state.endCopying(locale: posix)
        #expect(harness.state.validatedShape(locale: posix) == original.shape)
        harness.coordinator.clearDesignSessionAndVisuals()
        await harness.settle()
        #expect(!harness.state.isCopying)
        #expect(harness.state.draft.widthText == "33")
    }
}
