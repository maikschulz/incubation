import Foundation
import IncubationKit
import Metal
import simd

/// A soldier turning slowly on the spot, for the left window of the upgrade menu: the character model of his weapon (`P0_<weapon>`, Bratt's `P1_<weapon>`) in its standing animation,
/// drawn from the objects and pictures of a world set (the figure's meshes are the same in every world that has them).
@MainActor
final class FigureView {
    private let renderer: SceneRenderer
    private let model: CharacterModel
    private let objects: ObjectLibrary
    private let animation: CharacterAnimation?
    private var textures: MTLTexture?
    private var camera = OrbitCamera()
    private var ready = false
    private let name: String
    /// The pennant every model carries is only visible once the Banner has been bought (`Loadout.Item.banner`).
    private let showsBanner: Bool

    init?(weapon: Int, family: String = "P0", banner: Bool = false, data: GameData, renderer: SceneRenderer, worldSet: String = "A00") {
        let candidates = [String(format: "\(family)_%03d", weapon), "\(family)_000"]
        guard let objects = try? data.loadObjectLibrary(worldSet: worldSet),
              let found = candidates.first(where: { (try? data.loadCharacterModel($0)) != nil }), let model = try? data.loadCharacterModel(found) else { return nil }
        self.renderer = renderer
        self.objects = objects
        self.model = model
        self.name = found
        showsBanner = banner
        // The standing animation the executable names for the model (`CharacterCatalogue.humanStandNumbers`, `0x42ddf0`): `P0_S0_007` and `_004`, which drive bones the models lack, are never named.
        let stand = CharacterCatalogue.humanStandNumbers[Int(found.dropFirst(3)) ?? 0] ?? 0
        animation = [String(format: "P0_S0_%03d", stand), "P0_S0_000"].lazy.compactMap { try? data.loadCharacterAnimation($0) }.first { $0.fits(model) }
        let bind = model.mesh(objects: objects, animation: animation, frame: 0, showsBanner: banner)
        guard !bind.vertices.isEmpty else { return nil }
        textures = renderer.makeTextures(SceneLoader.textures(worldSet: worldSet, from: data, using: bind))
        let low = bind.boundsMin, high = bind.boundsMax
        camera.target = (low + high) / 2
        camera.yaw = 0
        camera.pitch = 0.12
        camera.distance = simd_length(high - low) * 2.3
        camera.fieldOfView = 0.5
        ready = true
    }

    /// The soldier turns 20 units of 4096 to the turn a pass of the menu loop, 25 passes a second (`0x4545a4`: `SetPropRotation(prop, 0, 0, -20 * counter)`).
    static let turnPerSecond = Float(20 * 25) / 4096 * 2 * .pi

    /// The picture, BGRA, `width` x `height`, the soldier turned a quarter turn a second or so.
    func render(now: Double, width: Int, height: Int) -> [UInt8]? {
        guard ready else { return nil }
        let turn = Float(now) * Self.turnPerSecond
        let around = CharacterModel.placement(x: 0, z: 0, yaw: turn)
        // Turn about the figure's own axis: place it around its centre.
        let mesh = model.mesh(objects: objects, animation: animation, frame: 0, placement: around, showsBanner: showsBanner)
        guard !mesh.vertices.isEmpty, let gpu = try? renderer.upload(mesh, sharing: textures) else { return nil }
        var view = camera
        view.fitClipping(center: gpu.center, radius: gpu.radius)
        guard var bytes = try? renderer.renderToBytes(gpu, camera: view, width: width, height: height) else { return nil }
        // The window is black: what the renderer left of its own background colour (0.1, 0.12, 0.16) goes.
        for i in stride(from: 0, to: bytes.count, by: 4) where abs(Int(bytes[i]) - 41) < 3 && abs(Int(bytes[i + 1]) - 31) < 3 && abs(Int(bytes[i + 2]) - 26) < 3 { bytes[i] = 0; bytes[i + 1] = 0; bytes[i + 2] = 0 }
        return bytes
    }
}
