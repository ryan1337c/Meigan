import ARKit
import CoreGraphics
import simd

/// Maps world points to view coordinates for one camera pose.
protocol IdentifyViewProjecting {
    /// View point of `worldPoint`, or nil when it's behind the camera.
    func project(_ worldPoint: SIMD3<Float>) -> CGPoint?
}

/// One ARFrame's camera pose, paired with the viewport it is displayed in.
struct IdentifyCameraSnapshot: IdentifyViewProjecting {
    let camera: ARCamera
    let orientation: UIInterfaceOrientation
    let viewportSize: CGSize

    func project(_ worldPoint: SIMD3<Float>) -> CGPoint? {
        let inCamera = camera.transform.inverse * SIMD4<Float>(worldPoint, 1)
        guard inCamera.z < 0 else { return nil } // camera looks down -z
        return camera.projectPoint(worldPoint, orientation: orientation, viewportSize: viewportSize)
    }

    /// World point `distance` metres from the camera along the ray through `viewPoint`.
    func worldPoint(at viewPoint: CGPoint, distance: Float) -> SIMD3<Float>? {
        // Plane 1 m in front of the camera, facing it (ARKit plane normals are the local y axis).
        var offset = matrix_identity_float4x4
        offset.columns.3.z = -1
        let faceCamera = simd_float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(1, 0, 0)))
        let plane = camera.transform * offset * faceCamera
        guard let onPlane = camera.unprojectPoint(
            viewPoint, ontoPlane: plane, orientation: orientation, viewportSize: viewportSize
        ) else { return nil }

        let origin = SIMD3<Float>(camera.transform.columns.3.x,
                                  camera.transform.columns.3.y,
                                  camera.transform.columns.3.z)
        let direction = simd_normalize(onPlane - origin)
        return origin + direction * distance
    }
}

enum IdentifyCameraMotion {
    /// On-screen movement of a fixed world point between two camera poses.
    static func screenShift(
        of anchor: SIMD3<Float>,
        from old: any IdentifyViewProjecting,
        to new: any IdentifyViewProjecting
    ) -> CGVector? {
        guard let before = old.project(anchor), let after = new.project(anchor) else { return nil }
        return CGVector(dx: after.x - before.x, dy: after.y - before.y)
    }
}
