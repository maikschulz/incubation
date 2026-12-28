import Foundation
import IncubationKit
import simd

/// The picture behind the upgrade places' menus (the item list, the Unit Menu...): the place's map in its 3D scene with the squad in it, a **still**.
///
/// What the executable does (`PlayLocationAnimation_Upgrade` `0x417510`): it loads the `upgrade_<n>` map, gives every unit of player 0 in it the model animation `P0_M2_000` (`0x4055e0`, mode 4: a march with the pennant), flies the camera along the script's
/// `CreateCameraPath` points (`UpgradeFlight`, 85 to 242 frames, about 4 to 12 seconds) with the 3D surface set to 259 x 153 pixels and blitted double size into (65, 57, 518 x 306) (`0x40b6b0`, `0x40b670`), and leaves the last
/// frame on screen; the menu then halves its brightness twice (`0x455b86`...`0x455bea`: `0x463f00`).
@MainActor
enum BriefingBackdrop {
    /// The window of the 3D picture.
    static let (x, y, width, height) = (65, 57, 518, 306)
    /// The surface the scene is drawn to. The executable draws 259 x 153 and has DirectDraw stretch it to double size (`0x40b6b0`, `0x40b670`); this draws the window's own 518 x 306 (the highest resolution, as the 3dfx mode gives the battle), with the lens of the 259 x 153 picture (the same field of view).
    static let surface = (width: 518, height: 306)
    /// The animation's frame at the still: every present of the flight advances an animation by its speed in frames (`0x4055e0`: 1.0 for the march `P0_M2_000`, `0x405be8`; a figure that is not marching advances 2 a present here), and the flight has `flightFrames` of them.
    /// The march starts at a **random frame between 0 and 10** (`0x405bf2`: `rand(0, 10)` handed to the animation's set-position method, the clamped store of `0x4a0f09`; only the march has such a start), so the squad's pose differs from visit to visit.
    /// The animations start with the flight (the units get them at `0x417636`, the flight loop follows at `0x417661` with no draw between), and the menus render no scene afterwards, so nothing advances past the flight's last draw.
    static func marchFrame(flightFrames: Int, duration: Float, speed: Float = 1, start: Float = 0) -> Float {
        let frame = start + Float(max(flightFrames - 1, 0)) * speed
        return duration > 0 ? frame.truncatingRemainder(dividingBy: duration) : frame
    }

    /// BGRA bytes ready to draw, or nil if the level cannot be built: the last frame of the flight, at a quarter of the brightness. Takes a moment (it loads the level's scene and textures).
    static func make(mission: String, data: GameData, renderer: SceneRenderer, size: (width: Int, height: Int) = surface) -> Picture? {
        guard let scene = BackdropScene(mission: mission, data: data, renderer: renderer), let picture = scene.render(draw: scene.frameCount - 1, size: size) else { return nil }
        return dimmed(picture)
    }

    /// A picture for the window: BGRA bytes at the size they were rendered at.
    struct Picture {
        var bytes: [UInt8]
        let width, height: Int

        /// What stands for a level that could not be built.
        static let missing = Picture(bytes: [], width: 0, height: 0)

        /// Draws it into the window.
        @MainActor func draw(on canvas: Canvas) {
            canvas.draw(bgra: bytes, width: width, height: height, x: BriefingBackdrop.x, y: BriefingBackdrop.y, as: (BriefingBackdrop.width, BriefingBackdrop.height))
        }
    }

    /// The picture at a quarter of the brightness (halved twice, `0x463f00`): what the menus show behind them.
    static func dimmed(_ picture: Picture) -> Picture {
        guard ProcessInfo.processInfo.environment["BACKDROP_RAW"] == nil else { return picture }
        var dim = picture
        for index in 0..<(picture.width * picture.height) { for channel in 0..<3 { dim.bytes[index * 4 + channel] /= 4 } }
        return dim
    }
}

/// The cut-scene of a supply place (`PlayLocationAnimation_Upgrade`): the place's map with the squad marching in it while the camera flies along the script's path, one picture for each draw of the flight (20 a second). The player can break it off with a mouse button, and
/// whichever picture is on the screen then (the last one when it ran out) stays behind the menus until the squad leaves the place.
@MainActor
final class BackdropScene {
    private struct Piece {
        let model: CharacterModel
        let animation: CharacterAnimation?
        let placement: simd_float4x4
        let human: Bool
        /// Where the march starts (`rand(0, 10)`, see `BriefingBackdrop.marchFrame`).
        let start: Float
    }

    private let renderer: SceneRenderer
    private let objects: ObjectLibrary?
    private let field: GPUMesh
    private let pieces: [Piece]
    private var camera: OrbitCamera
    let flight: [UpgradeFlight.Frame]
    var frameCount: Int { max(flight.count, 1) }

    init?(mission: String, data: GameData, renderer: SceneRenderer) {
        guard let built = try? SceneLoader.battlefield("Missions/\(mission).lev", from: data, staticOnly: true, forceScene: true) else { return nil }
        let path = (try? data.cameraPath(forMap: "Missions/\(mission).lcl")) ?? []
        flight = UpgradeFlight.frames(path: path)
        self.renderer = renderer

        // The map's units: those of player 0 in the march (the routine gives them `P0_M2_000`), the others (the aliens of place 4) standing in their own animation.
        var pieces: [Piece] = []
        var pooled = built.mesh
        var libraryObjects: ObjectLibrary?
        if let objects = try? data.loadObjectLibrary(worldSet: built.map.worldSet), let march = try? data.loadCharacterAnimation("P0_M2_000"),
           let rules = try? data.loadRules(), let catalogue = try? data.loadCharacterCatalogue() {
            libraryObjects = objects
            let state = GameState(map: built.map, rules: rules, squad: nil, loadouts: nil, names: nil, skills: nil, skillPoints: nil, script: nil)
            for (index, unit) in built.map.units.enumerated() {
                guard state.units.indices.contains(index), state.units[index].position != nil, let name = catalogue.modelName(for: state.units[index], rules: rules), let model = try? data.loadCharacterModel(name) else { continue }
                let cell = unit.y * built.map.width + unit.x
                let ground = built.groundHeights?.indices.contains(cell) == true ? (built.groundHeights?[cell] ?? 0) : 0
                let facing = Facing(engineCode: unit.facingCode) ?? .north
                let placement = CharacterModel.placement(x: Float(unit.x) * Battlefield.cellSize, z: Float(unit.y) * Battlefield.cellSize, yaw: Float(facing.rawValue) * .pi / 4, height: ground)
                var human = false
                if case .human = unit.owner { human = true }
                let animation = human ? march : data.loadCharacterAnimation(for: model, named: name, category: "S0", in: catalogue)
                let piece = Piece(model: model, animation: animation, placement: placement, human: human, start: human ? Float.random(in: 0...10) : 0)
                pieces.append(piece)
                pooled.append(model.mesh(objects: objects, animation: animation, frame: 0, placement: placement, showsBanner: false))
            }
        }
        self.objects = libraryObjects
        self.pieces = pieces
        guard var field = try? renderer.upload(built.mesh, textures: SceneLoader.textures(worldSet: built.map.worldSet, from: data, using: pooled)) else { return nil }
        // The engine draws scenery one-sided (`rendering.md`, Culling): the flight's eye passes through the buildings of `upgrade_8` (inside the box of `L066EE00` from draw 105 to 150), and with the back faces drawn it saw their walls from inside.
        field.culls = ProcessInfo.processInfo.environment["INCUBATION_NOCULL"] == nil
        self.field = field

        var camera = OrbitCamera.framing(gridWidth: built.map.width, gridHeight: built.map.height)
        if flight.isEmpty {
            camera.yaw = 0.35
            camera.pitch = 0.7
            camera.distance *= 0.8
        } else {
            // The lens: the menu's draw routine (`0x4559c0`...) passes the window's width to `0x403460`, which makes the focal length 10/13 of it, so half the width is 0.65 of the focal length.
            camera.fieldOfView = 2 * atan(0.65 * 153 / 259)
            // The far side is the scene's, not the map's: the sky ring stands 1.17 million out.
            camera.fitClipping(center: field.center, radius: field.radius)
        }
        self.camera = camera
    }

    /// The picture of draw `draw` (0 is the first), bright, BGRA and opaque, `size` pixels large.
    func render(draw: Int, size: (width: Int, height: Int) = BriefingBackdrop.surface) -> BriefingBackdrop.Picture? {
        let index = min(max(draw, 0), frameCount - 1)
        var camera = camera
        if flight.indices.contains(index) {
            // The flight's units are the renderer's: x and y on the ground (the renderer's x and z), z up (its y).
            func world(_ p: SIMD3<Int>) -> SIMD3<Float> { SIMD3(Float(p.x), Float(p.z), Float(p.y)) }
            camera.fixed = (world(flight[index].eye), world(flight[index].target))
            camera.target = world(flight[index].target)
        }
        // Every present of the flight advances an animation by its speed in frames (1.0 for the march `P0_M2_000`, `0x4055e0`; 2 for a figure that is not marching), from the first draw.
        let meshes = [field] + pieces.compactMap { piece -> GPUMesh? in
            guard let objects else { return nil }
            let frame = BriefingBackdrop.marchFrame(flightFrames: index + 1, duration: piece.animation?.duration ?? 0, speed: piece.human ? 1 : 2, start: piece.start)
            let mesh = piece.model.mesh(objects: objects, animation: piece.animation, frame: frame, placement: piece.placement, showsBanner: false)
            return try? renderer.upload(mesh, sharing: field.textures)
        }
        guard var bytes = try? renderer.renderToBytes(meshes, camera: camera, width: size.width, height: size.height) else { return nil }
        for pixel in 0..<(size.width * size.height) { bytes[pixel * 4 + 3] = 255 }
        return BriefingBackdrop.Picture(bytes: bytes, width: size.width, height: size.height)
    }
}
