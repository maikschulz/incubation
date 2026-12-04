import Foundation
import IncubationKit
import simd

/// The picture behind a briefing's text: the mission's level seen from above, very dark (a real briefing screen shows the level that way in the window of `plate_3`).
@MainActor
enum BriefingBackdrop {
    static let (x, y, width, height) = (62, 55, 538, 312)

    /// The upgrade place seen the way its script's `CreateCameraPath` sets it (experiment): the camera at the first point, looking at the target `t` of the way along the others (position units, 16 to a scene unit; the second number of a point is the
    /// ground y, the third the height). Dimmed like the briefing's.
    static func place(_ mission: String, target t: Float, data: GameData, renderer: SceneRenderer, dim: Float = Float(ProcessInfo.processInfo.environment["INCUBATION_DIM"] ?? "0.5") ?? 0.5) -> [UInt8]? {
        guard let built = try? SceneLoader.battlefield("Missions/\(mission).lev", from: data, staticOnly: true),
              let mesh = try? renderer.upload(built.mesh, textures: built.textures),
              let path = try? data.cameraPath(forMap: "Missions/\(mission).lcl") else { return nil }
        let hs = Float(ProcessInfo.processInfo.environment["INCUBATION_HS"] ?? "16") ?? 16
        func point(_ p: (x: Float, y: Float, z: Float)) -> SIMD3<Float> { SIMD3(p.x * 16, p.z * hs, p.y * 16) }
        guard let start = path.first(where: { $0.kind == 0 }), !path.filter({ $0.kind == 1 }).isEmpty else { return nil }
        let targets = path.filter { $0.kind == 1 }.map { point(($0.x, $0.y, $0.z)) }
        let scaled = min(max(t, 0), 1) * Float(targets.count - 1)
        let i = min(Int(scaled), targets.count - 2), f = scaled - Float(i)
        let look = targets.count == 1 ? targets[0] : targets[i] + (targets[i + 1] - targets[i]) * f
        var camera = OrbitCamera()
        camera.fixed = (point((start.x, start.y, start.z)), look)
        camera.fitClipping(center: mesh.center, radius: mesh.radius)
        guard var bytes = try? renderer.renderToBytes(mesh, camera: camera, width: width, height: height) else { return nil }
        for i in stride(from: 0, to: bytes.count, by: 4) {
            bytes[i] = UInt8(Float(bytes[i]) * dim); bytes[i + 1] = UInt8(Float(bytes[i + 1]) * dim); bytes[i + 2] = UInt8(Float(bytes[i + 2]) * dim)
        }
        return bytes
    }

    /// BGRA bytes ready to draw, or nil if the level cannot be built. Takes a moment (it loads the level's scene and textures).
    static func make(mission: String, data: GameData, renderer: SceneRenderer) -> [UInt8]? {
        guard let built = try? SceneLoader.battlefield("Missions/\(mission).lev", from: data, staticOnly: true),
              let mesh = try? renderer.upload(built.mesh, textures: built.textures) else { return nil }
        var camera = OrbitCamera.framing(gridWidth: built.map.width, gridHeight: built.map.height)
        camera.yaw = 0.35
        camera.pitch = 0.7
        camera.distance *= 0.8
        guard var bytes = try? renderer.renderToBytes(mesh, camera: camera, width: width, height: height) else { return nil }
        for i in stride(from: 0, to: bytes.count, by: 4) {
            bytes[i] = UInt8(Float(bytes[i]) * 0.22); bytes[i + 1] = UInt8(Float(bytes[i + 1]) * 0.22); bytes[i + 2] = UInt8(Float(bytes[i + 2]) * 0.22)
        }
        return bytes
    }
}
