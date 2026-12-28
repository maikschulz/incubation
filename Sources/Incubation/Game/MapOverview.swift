import Foundation
import IncubationKit
import simd

/// The picture of the mission control's "Overview Map" window (`Menu_b.lcl` `Map`, window 10), made as the executable makes it (`0x4566c0`, set as the window's draw function by `0x4568d0`): the level seen **from straight above** in the
/// window (65, 57, 518 x 306) through the battle lens (`0x403460` with the window's size: the focal length is the width x 10 / 13), the eye 146,000 up (`0x23a50`, `0x403560`) over the middle of the eye's limits (the same camera as the battle's
/// overview map, `0x4532a0`), and over it the cell overlay `0x417e70` with the pointer off the map: the icons of the units by their visibility (`map.LIB`), the victory points A and B (`mp.LIB`, only for a camera 96,000 or more up),
/// and the deployment's red dots. **There is no legend:** the window's script has only the title and the "Back" button, and the legend texts (`Txtmod_b` 35...43) are commented out of the text file.
@MainActor
final class MapOverview {
    static let window = (x: 65, y: 57, width: 518, height: 306)

    /// The picture and the size it was rendered at (again when the screen's picture changes its size).
    private var picture: (bytes: [UInt8], width: Int, height: Int)
    private let renderer: SceneRenderer
    private let field: GPUMesh
    private let state: GameState
    private let groundHeights: [Float?]?
    private let view: OrbitCamera
    private let radius: Float

    init?(mission: String, data: GameData, renderer: SceneRenderer) {
        guard let built = try? SceneLoader.battlefield("Missions/\(mission).lev", from: data, staticOnly: true, forceScene: true), let rules = try? data.loadRules(),
              let field = try? renderer.upload(built.mesh, textures: SceneLoader.textures(worldSet: built.map.worldSet, from: data, using: built.mesh)) else { return nil }
        state = GameState(map: built.map, rules: rules, squad: nil, loadouts: nil, names: nil, skills: nil, skillPoints: nil, script: nil)
        groundHeights = built.groundHeights
        radius = field.radius
        var view = OrbitCamera()
        // The eye straight above the middle of the eye's limits ((800 + (size - 1) x 3,200) / 2 on both axes, as the battle's overview), looking down, with the lens of the window: half the height over the focal length (the width x 10 / 13).
        view.target = SIMD3((Float(built.map.width - 1) * Battlefield.cellSize + 800) / 2, 0, (Float(built.map.height - 1) * Battlefield.cellSize + 800) / 2)
        view.yaw = 0
        view.pitch = .pi / 2 - 0.001
        view.fieldOfView = 2 * atan(Float(Self.window.height) / 2 / (Float(Self.window.width) * 10 / 13))
        view.distance = 146000
        self.view = view
        guard let bytes = try? renderer.renderToBytes([field], camera: view, width: Self.window.width, height: Self.window.height) else { return nil }
        picture = (bytes, Self.window.width, Self.window.height)
        self.renderer = renderer
        self.field = field
    }

    private func screenPoint(_ cell: GridPoint) -> (x: Int, y: Int)? {
        let index = cell.y * state.width + cell.x
        let floor = groundHeights?.indices.contains(index) == true ? (groundHeights?[index] ?? 0) : 0
        let world = SIMD3(Float(cell.x) * Battlefield.cellSize, floor, Float(cell.y) * Battlefield.cellSize)
        guard let p = view.screenPoint(of: world, width: Self.window.width, height: Self.window.height, sceneRadius: radius) else { return nil }
        return (Self.window.x + Int(p.x.rounded()), Self.window.y + Int(p.y.rounded()))
    }

    func draw(on canvas: Canvas, assets: GameAssets) {
        let w = Self.window
        let size = canvas.pictureSize(x: w.x, y: w.y, width: w.width, height: w.height)
        if (picture.width, picture.height) != size, let bytes = try? renderer.renderToBytes([field], camera: view, width: size.width, height: size.height) { picture = (bytes, size.width, size.height) }
        canvas.draw(bgra: picture.bytes, width: picture.width, height: picture.height, x: w.x, y: w.y, as: (w.width, w.height))
        func icon(_ library: String, _ index: Int, at cell: GridPoint) {
            guard let (lib, palette) = assets.library(library), lib.sprites.indices.contains(index), let p = screenPoint(cell) else { return }
            let sprite = lib.sprites[index]
            canvas.draw(sprite, palette: palette, x: p.x - sprite.width / 2, y: p.y - sprite.height / 2)
        }
        // The placement fields (the squad's red dots, as the battle's overview shows them before the soldiers stand on them), the victory points, and the units by their visibility (`0x418449`).
        for cell in state.deploymentCells { icon("map", 0, at: cell) }
        let unseen = state.unseenUnits, marked = state.markedUnits
        for unit in state.units where unit.isAlive {
            guard let cell = unit.position, unit.owner != .equipment else { continue }
            if unit.isHuman { icon("map", 0, at: cell) }
            else if unit.owner == .computer { if !unseen.contains(unit.id) { icon("map", 4, at: cell) } else if marked.contains(unit.id) { icon("map", 6, at: cell) } }
        }
        for index in state.cellPoints.indices where (80...89).contains(Int(state.cellPoints[index])) {
            icon("mp", Int(state.cellPoints[index]) - 63, at: GridPoint(index % state.width, index / state.width))
        }
    }
}
