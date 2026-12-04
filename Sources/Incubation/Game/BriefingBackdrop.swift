import Foundation
import IncubationKit
import simd

/// The picture behind a briefing's text: the mission's level seen from above, very dark (a real briefing screen shows the level that way in the window of `plate_3`).
@MainActor
enum BriefingBackdrop {
    static let (x, y, width, height) = (62, 55, 538, 312)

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
