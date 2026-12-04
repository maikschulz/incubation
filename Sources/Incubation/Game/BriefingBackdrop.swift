import Foundation
import IncubationKit
import simd

/// The picture behind the upgrade places' menus (the item list, the Unit Menu...): the place's map in its 3D scene with the squad in it, a **still**.
///
/// What the executable does (`PlayLocationAnimation_Upgrade` `0x417510`): it loads the `upgrade_<n>` map, gives every unit of player 0 in it the model animation `P0_M2_000` (`0x4055e0`, mode 4: a march with the pennant), flies the camera along the script's
/// `CreateCameraPath` points (`UpgradeFlight`, 1 to 16 frames, so a still in effect) with the 3D surface set to 259 x 153 pixels and blitted double size into (65, 57, 518 x 306) (`0x40b6b0`, `0x40b670`), and leaves the last
/// frame on screen; the menu then halves its brightness twice (`0x455b86`...`0x455bea`: `0x463f00`).
@MainActor
enum BriefingBackdrop {
    /// The window of the 3D picture.
    static let (x, y, width, height) = (65, 57, 518, 306)
    /// The surface the scene is drawn to before it is doubled.
    static let surface = (width: 259, height: 153)
    /// *Assumed:* the animation's time at the still. The executable's last present is after the flight's frames (about 10 at the engine's frame limiter), so about 0.4 s into the march.
    static let marchFrame: Float = 12

    /// BGRA bytes ready to draw, or nil if the level cannot be built. Takes a moment (it loads the level's scene and textures).
    static func make(mission: String, data: GameData, renderer: SceneRenderer) -> [UInt8]? {
        guard let built = try? SceneLoader.battlefield("Missions/\(mission).lev", from: data, staticOnly: true) else { return nil }

        // The squad: the map's units of player 0, in the march.
        var pooled = built.mesh
        var figures: [RenderMesh] = []
        if let objects = try? data.loadObjectLibrary(worldSet: built.map.worldSet), let march = try? data.loadCharacterAnimation("P0_M2_000") {
            for unit in built.map.units {
                guard case .human = unit.owner else { continue }
                let name = [String(format: "P0_%03d", unit.weapon), "P0_000"].first { (try? data.loadCharacterModel($0)) != nil }
                guard let name, let model = try? data.loadCharacterModel(name) else { continue }
                let index = unit.y * built.map.width + unit.x
                let ground = built.groundHeights?.indices.contains(index) == true ? (built.groundHeights?[index] ?? 0) : 0
                let facing = Facing(rawValue: unit.facingCode) ?? .north
                let placement = CharacterModel.placement(x: Float(unit.x) * Battlefield.cellSize, z: Float(unit.y) * Battlefield.cellSize, yaw: Float(facing.rawValue) * .pi / 4, height: ground)
                figures.append(model.mesh(objects: objects, animation: march, frame: marchFrame, placement: placement, showsBanner: false))
            }
        }
        for figure in figures { pooled.append(figure) }
        guard let field = try? renderer.upload(built.mesh, textures: SceneLoader.textures(worldSet: built.map.worldSet, from: data, using: pooled)) else { return nil }
        let meshes = [field] + figures.compactMap { try? renderer.upload($0, sharing: field.textures) }

        var camera = OrbitCamera.framing(gridWidth: built.map.width, gridHeight: built.map.height)
        if let path = try? data.cameraPath(forMap: "Missions/\(mission).lcl"), let frame = UpgradeFlight.finalFrame(path: path) {
            // Position units are 1/16 of the renderer's: x and y on the ground (the renderer's x and z), z up (its y).
            func world(_ p: SIMD3<Int>) -> SIMD3<Float> { SIMD3(Float(p.x), Float(p.z), Float(p.y)) * 16 }
            camera.fixed = (world(frame.eye), world(frame.target))
            camera.target = world(frame.target)
            // The lens of the battle's picture: the focal length is 10/13 of the surface width (`0x403460`), so half the width is 0.65 of it.
            camera.fieldOfView = 2 * atan(0.65 * Float(surface.height) / Float(surface.width))
            camera.fitClipping(center: SIMD3(Float(built.map.width), 0, Float(built.map.height)) * 1600, radius: Float(max(built.map.width, built.map.height)) * 3200)
        } else {
            camera.yaw = 0.35
            camera.pitch = 0.7
            camera.distance *= 0.8
        }
        guard let small = try? renderer.renderToBytes(meshes, camera: camera, width: surface.width, height: surface.height) else { return nil }

        // Doubled, then at a quarter of the brightness (halved twice).
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for row in 0..<height {
            for column in 0..<width {
                let from = ((row / 2) * surface.width + min(column / 2, surface.width - 1)) * 4, to = (row * width + column) * 4
                for channel in 0..<3 { bytes[to + channel] = ProcessInfo.processInfo.environment["BACKDROP_RAW"] != nil ? small[from + channel] : small[from + channel] / 4 }
                bytes[to + 3] = 255
            }
        }
        return bytes
    }
}
