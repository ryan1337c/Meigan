//
//  ARSceneRenderPolicyGate.swift
//  Meigan
//
//  One-shot triggers for re-applying `ARSceneRenderPolicy` once per AR session run: on the first
//  frame and on the first scene-mesh anchor. Reset after every `session.run` so RealityKit
//  restoring its own options when tracking or reconstruction starts is caught, never per frame.
//

struct ARSceneRenderPolicyGate {
    private(set) var pendingFirstFrame = true
    private(set) var pendingFirstMesh = true

    mutating func reset() {
        pendingFirstFrame = true
        pendingFirstMesh = true
    }

    /// True exactly once after a reset.
    mutating func consumeFirstFrame() -> Bool {
        guard pendingFirstFrame else { return false }
        pendingFirstFrame = false
        return true
    }

    /// True exactly once after a reset, and only when the update actually carries a mesh anchor.
    mutating func consumeFirstMesh(containsMeshAnchor: @autoclosure () -> Bool) -> Bool {
        guard pendingFirstMesh, containsMeshAnchor() else { return false }
        pendingFirstMesh = false
        return true
    }
}
