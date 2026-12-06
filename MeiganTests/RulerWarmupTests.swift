//
//  RulerWarmupTests.swift
//  MeiganTests
//
//  Checks for the render-policy one-shot gate, compare-before-write options, and the label cache.
//  Safe to delete.
//

import RealityKit
import Testing
@testable import Meigan

struct RulerWarmupTests {
    @Test func gateFiresFirstFrameOncePerReset() {
        var gate = ARSceneRenderPolicyGate()
        let first = gate.consumeFirstFrame()
        let second = gate.consumeFirstFrame()
        gate.reset()
        let afterReset = gate.consumeFirstFrame()
        #expect(first && !second && afterReset)
    }

    @Test func gateWaitsForARealMeshAnchorThenFiresOnce() {
        var gate = ARSceneRenderPolicyGate()
        let noMesh = gate.consumeFirstMesh(containsMeshAnchor: false)
        let firstMesh = gate.consumeFirstMesh(containsMeshAnchor: true)
        let again = gate.consumeFirstMesh(containsMeshAnchor: true)
        gate.reset()
        let afterReset = gate.consumeFirstMesh(containsMeshAnchor: true)
        #expect(!noMesh && firstMesh && !again && afterReset)
    }

    @Test func rulerStripsOcclusionAndDesignKeepsIt() {
        let withOcclusion: ARSceneRenderPolicy.SceneUnderstandingOptions = [.occlusion, .collision, .receivesLighting]
        let ruler = ARSceneRenderPolicy.desiredSceneUnderstandingOptions(from: withOcclusion, mode: .ruler, supportsSceneMesh: true)
        #expect(!ruler.contains(.occlusion) && !ruler.contains(.receivesLighting) && ruler.contains(.collision))
        let design = ARSceneRenderPolicy.desiredSceneUnderstandingOptions(from: [], mode: .design, supportsSceneMesh: true)
        #expect(design.contains(.occlusion) && design.contains(.collision))
    }

    @Test func desiredOptionsAreStableSoNothingIsRewritten() {
        let once = ARSceneRenderPolicy.desiredSceneUnderstandingOptions(from: [.occlusion], mode: .ruler, supportsSceneMesh: true)
        let twice = ARSceneRenderPolicy.desiredSceneUnderstandingOptions(from: once, mode: .ruler, supportsSceneMesh: true)
        #expect(once == twice)
    }

    /// RealityKit's engine must be created on the main queue.
    @MainActor @Test func labelCacheReusesMeshPerTextAndSeparatesUnits() {
        let a = MeasurementLabelCache.text(for: "1.00 m")
        let b = MeasurementLabelCache.text(for: "1.00 m")
        let c = MeasurementLabelCache.text(for: "3.28 ft")
        #expect(a.mesh === b.mesh)
        #expect(a.mesh !== c.mesh)
    }
}
