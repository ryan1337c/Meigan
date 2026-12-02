//
//  DesignWallDiagnostics.swift
//  Meigan
//
//  DEBUG-only console logging for Design wall collisions. No effect on release
//  builds and no change to collision behaviour. Filter the Xcode console with
//  `DesignWalls`.
//

#if DEBUG
import ARKit
import Foundation
import OSLog
import simd

nonisolated enum DesignWallDiagnostics {
    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "ryan-chen.Meigan",
        category: "DesignWalls"
    )
    /// At most five throttled drag lines per second.
    private static let stepInterval: TimeInterval = 0.2
    private static let poseMatchMeters: Float = 0.005
    private static let widthAxisVerticalY: Float = 0.7

    private static var lastStepLogTime: TimeInterval = -.infinity
    private static var loggedPenetrationThisDrag = false
    private static var lastTrace: CheckTrace?

    private struct CheckTrace {
        let basePosition: SIMD3<Float>
        let yaw: Float
        let wallCount: Int
        let meshAnchorsInFrame: Int
        var meshAnchorsTested: Int
        var meshTrianglesTested: Int
        var meshHitPoint: SIMD3<Float>?
        var meshHitID: String?
        var result: String
    }

    // MARK: - Public hooks

    /// Call once at the start of a drag. Logs LiDAR support, every vertical plane, and mesh counts.
    static func logDragStart(anchors: [ARAnchor], cameraPosition: SIMD3<Float>) {
        lastStepLogTime = -.infinity
        loggedPenetrationThisDrag = false
        lastTrace = nil

        let planes = verticalPlanes(from: anchors, cameraPosition: cameraPosition)
        let meshCount = anchors.reduce(into: 0) { $0 += $1 is ARMeshAnchor ? 1 : 0 }
        let lidar = ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)
        write(
            "dragStart lidar=\(lidar ? "yes" : "no") planes=\(planes.count) meshAnchors=\(meshCount)"
        )
        for plane in planes {
            let vertical = plane.uY > Self.widthAxisVerticalY ? "yes" : "no"
            write(
                "  plane id=\(plane.id) center=\(fmt(plane.center)) extent=\(fmt(plane.extentWidth))x\(fmt(plane.extentHeight)) uY=\(fmt(plane.uY)) vY=\(fmt(plane.vY)) widthAxisVertical=\(vertical)"
            )
        }
    }

    /// Records one existing `checkFit` (no extra mesh work). The handler then prints a throttled line.
    static func beginTrace(volume: DesignPlacementVolume, walls: [DesignWallPlane], meshFrame: ARFrame?) {
        lastTrace = CheckTrace(
            basePosition: volume.basePosition,
            yaw: volume.yaw,
            wallCount: walls.count,
            meshAnchorsInFrame: meshFrame.map { frame in frame.anchors.reduce(into: 0) { $0 += $1 is ARMeshAnchor ? 1 : 0 } } ?? 0,
            meshAnchorsTested: 0,
            meshTrianglesTested: 0,
            meshHitPoint: nil,
            meshHitID: nil,
            result: "none"
        )
    }

    static func noteMeshAnchorTested(triangleCount: Int) {
        guard var trace = lastTrace else { return }
        trace.meshAnchorsTested += 1
        trace.meshTrianglesTested += triangleCount
        lastTrace = trace
    }

    static func noteMeshHit(id: UUID, point: SIMD3<Float>) {
        guard var trace = lastTrace else { return }
        trace.meshHitPoint = point
        trace.meshHitID = prefix(id)
        lastTrace = trace
    }

    static func endTrace(result: DesignFitResult) {
        guard var trace = lastTrace else { return }
        trace.result = trace.meshHitID != nil ? "blocked mesh-first" : describe(result)
        lastTrace = trace
    }

    /// Throttled per-drag line for the candidate the solver just considered.
    static func logDragStep(
        candidate: DesignPlacementVolume,
        walls: [DesignWallPlane],
        wasBlocked: Bool
    ) {
        let now = CACurrentMediaTime()
        guard now - lastStepLogTime >= Self.stepInterval else { return }
        lastStepLogTime = now

        let raw = deepestPenetration(candidate, walls: walls)
        let uprightHit = deepestPenetration(candidate, walls: walls.compactMap(Self.upright))
        let meshPart = meshSummary(for: candidate)
        var line = "drag candidate=\(fmt(candidate.basePosition)) yaw=\(fmt(candidate.yaw)) slabs=\(walls.count)\(meshPart) check=\(checkLabel(for: candidate)) result=\(stepResult(raw: raw, meshBlocked: meshBlocked(for: candidate), wasBlocked: wasBlocked))"
        if raw.depth > 0 {
            line += " rawPen=\(fmt(raw.depth)) rawPlane=\(raw.label)"
        }
        if uprightHit.depth > 0 {
            line += " uprightPen=\(fmt(uprightHit.depth)) uprightPlane=\(uprightHit.label)"
        }
        write(line)
    }

    /// One warning if a committed pose overlaps a raw slab, an upright slab, or the mesh.
    static func logPenetrationIfNeeded(volume: DesignPlacementVolume, walls: [DesignWallPlane]) {
        let raw = deepestPenetration(volume, walls: walls)
        let uprightHit = deepestPenetration(volume, walls: walls.compactMap(Self.upright))
        let mesh = meshBlocked(for: volume)
        let meshPoint = lastTrace.flatMap { poseMatches($0, volume) ? $0.meshHitPoint : nil }
        let meshID = lastTrace.flatMap { poseMatches($0, volume) ? $0.meshHitID : nil }
        let overlapping = raw.depth > 0 || uprightHit.depth > 0 || mesh
        guard overlapping else {
            loggedPenetrationThisDrag = false
            return
        }
        guard !loggedPenetrationThisDrag else { return }
        loggedPenetrationThisDrag = true

        var parts = [
            "PENETRATION pose=\(fmt(volume.basePosition)) yaw=\(fmt(volume.yaw))",
            "raw=\(raw.depth > 0 ? "plane \(raw.label) depth=\(fmt(raw.depth))" : "none")",
            "upright=\(uprightHit.depth > 0 ? "plane \(uprightHit.label) depth=\(fmt(uprightHit.depth))" : "none")",
        ]
        if mesh {
            var meshText = "mesh=yes mesh-first"
            if let meshID { meshText += " id=\(meshID)" }
            if let meshPoint { meshText += " at=\(fmt(meshPoint))" }
            parts.append(meshText)
        } else {
            parts.append("mesh=no")
        }
        write(parts.joined(separator: " "), warning: true)
    }

    static func logDragEnded() {
        lastTrace = nil
    }

    // MARK: - Planes

    fileprivate struct PlaneInfo {
        let id: String
        let center: SIMD3<Float>
        let extentWidth: Float
        let extentHeight: Float
        let uY: Float
        let vY: Float
        let wall: DesignWallPlane
    }

    /// Same geometry as `PlaneDesignCollisionChecker.extractVerticalWalls`, plus the anchor id
    /// and whether the extent's width axis (`tangentU`) is standing vertically.
    private static func verticalPlanes(from anchors: [ARAnchor], cameraPosition: SIMD3<Float>) -> [PlaneInfo] {
        var planes: [PlaneInfo] = []
        for anchor in anchors {
            guard let plane = anchor as? ARPlaneAnchor, plane.alignment == .vertical else { continue }
            let extent = plane.planeExtent
            let halfW = extent.width * 0.5
            let halfH = extent.height * 0.5
            guard halfW > 1e-3, halfH > 1e-3 else { continue }

            let t = plane.transform
            let localCenter = SIMD4<Float>(plane.center.x, plane.center.y, plane.center.z, 1)
            let worldCenter4 = t * localCenter
            let worldCenter = SIMD3<Float>(worldCenter4.x, worldCenter4.y, worldCenter4.z)

            let rawNormal = SIMD3<Float>(t.columns.1.x, t.columns.1.y, t.columns.1.z)
            guard simd_length_squared(rawNormal) > 1e-6 else { continue }
            var normal = simd_normalize(rawNormal)
            if simd_dot(normal, cameraPosition - worldCenter) < 0 {
                normal = -normal
            }

            let rotY = simd_quatf(angle: extent.rotationOnYAxis, axis: SIMD3<Float>(0, 1, 0))
            let localU = simd_act(rotY, SIMD3<Float>(1, 0, 0))
            let localV = simd_act(rotY, SIMD3<Float>(0, 0, 1))
            let rawU4 = t * SIMD4<Float>(localU.x, localU.y, localU.z, 0)
            let rawV4 = t * SIMD4<Float>(localV.x, localV.y, localV.z, 0)
            let rawU = SIMD3<Float>(rawU4.x, rawU4.y, rawU4.z)
            let rawV = SIMD3<Float>(rawV4.x, rawV4.y, rawV4.z)
            guard simd_length_squared(rawU) > 1e-6, simd_length_squared(rawV) > 1e-6 else { continue }
            let tangentU = simd_normalize(rawU)
            let tangentV = simd_normalize(rawV)
            planes.append(PlaneInfo(
                id: prefix(plane.identifier),
                center: worldCenter,
                extentWidth: extent.width,
                extentHeight: extent.height,
                uY: abs(tangentU.y),
                vY: abs(tangentV.y),
                wall: DesignWallPlane(
                    center: worldCenter,
                    normal: normal,
                    tangentU: tangentU,
                    tangentV: tangentV,
                    halfWidth: halfW,
                    halfHeight: halfH
                )
            ))
        }
        return planes
    }

    /// Rewrites a wall so width is horizontal and height is vertical — log-only, not used for collision.
    private static func upright(_ wall: DesignWallPlane) -> DesignWallPlane? {
        let flat = SIMD3<Float>(wall.normal.x, 0, wall.normal.z)
        guard simd_length_squared(flat) > 1e-6 else { return nil }
        let normal = simd_normalize(flat)
        let horizontal = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), normal))
        let halfWidth = abs(simd_dot(wall.tangentU, horizontal)) * wall.halfWidth
            + abs(simd_dot(wall.tangentV, horizontal)) * wall.halfHeight
        let halfHeight = abs(wall.tangentU.y) * wall.halfWidth + abs(wall.tangentV.y) * wall.halfHeight
        guard halfWidth > 1e-3, halfHeight > 1e-3 else { return nil }
        return DesignWallPlane(
            center: wall.center,
            normal: normal,
            tangentU: horizontal,
            tangentV: SIMD3<Float>(0, 1, 0),
            halfWidth: halfWidth,
            halfHeight: halfHeight
        )
    }

    // MARK: - Formatting

    private static func deepestPenetration(
        _ volume: DesignPlacementVolume,
        walls: [DesignWallPlane]
    ) -> (depth: Float, label: String) {
        var best: (Float, String) = (0, "none")
        for (index, wall) in walls.enumerated() {
            let depth = DesignWallCollision.penetrationDepth(volume, wall: wall)
            if depth > best.0 {
                best = (depth, "#\(index)@\(fmt(wall.center))")
            }
        }
        return best
    }

    private static func describe(_ result: DesignFitResult) -> String {
        switch result {
        case .valid:
            return "none"
        case .blockedWhole:
            return "blockedWhole"
        case .blockedByWalls(let walls):
            if let first = walls.first {
                return "plane #0@\(fmt(first.center)) count=\(walls.count)"
            }
            return "plane"
        }
    }

    private static func checkLabel(for volume: DesignPlacementVolume) -> String {
        guard let trace = lastTrace, poseMatches(trace, volume) else { return "stale" }
        return trace.result
    }

    private static func meshBlocked(for volume: DesignPlacementVolume) -> Bool {
        guard let trace = lastTrace, poseMatches(trace, volume) else { return false }
        return trace.meshHitID != nil
    }

    private static func meshSummary(for volume: DesignPlacementVolume) -> String {
        guard let trace = lastTrace else { return " mesh=untraced" }
        if !poseMatches(trace, volume) { return " mesh=stale" }
        var text = " mesh=\(trace.meshAnchorsTested)/\(trace.meshAnchorsInFrame) tris=\(trace.meshTrianglesTested)"
        if let id = trace.meshHitID {
            text += " hit=\(id) mesh-first"
            if let point = trace.meshHitPoint { text += " at=\(fmt(point))" }
        }
        return text
    }

    private static func stepResult(
        raw: (depth: Float, label: String),
        meshBlocked: Bool,
        wasBlocked: Bool
    ) -> String {
        if meshBlocked { return "blocked mesh-first" }
        if raw.depth > 0 { return "blocked plane \(raw.label)" }
        if wasBlocked { return "blocked (solver, no slab/mesh hit)" }
        return "none"
    }

    private static func poseMatches(_ trace: CheckTrace, _ volume: DesignPlacementVolume) -> Bool {
        simd_distance(trace.basePosition, volume.basePosition) <= Self.poseMatchMeters
            && abs(trace.yaw - volume.yaw) < 0.01
    }

    private static func prefix(_ id: UUID) -> String {
        String(id.uuidString.prefix(8))
    }

    private static func fmt(_ value: Float) -> String {
        String(format: "%.3f", value)
    }

    private static func fmt(_ value: SIMD3<Float>) -> String {
        String(format: "(%.3f, %.3f, %.3f)", value.x, value.y, value.z)
    }

    private static func write(_ message: String, warning: Bool = false) {
        if warning {
            log.warning("\(message, privacy: .public)")
        } else {
            log.info("\(message, privacy: .public)")
        }
    }
}
#endif
