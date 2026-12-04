import Foundation
import IncubationKit
import simd

/// The campaign's "Main Map" (`Menu_b.lcl` `MainMap`): the city (or the wilderness) as a 3D picture with the places the squad can go to marked on it. The places are
/// the cells of the campaign map level (`_C_XXX.lev`, `_C_YYY.lev` for the second campaign) whose action points are a location number; which of them are open at
/// which step of the campaign is a table in the executable (`CreateLocationMap` 0x431420), see `CampaignTable`.
@MainActor
final class MainMapScreen: MenuScreen {
    static let viewport = (x: 63, y: 54, width: 536, height: 312)

    private let table: CampaignTable
    private let names: TextModule
    private let map: LevelMap
    private let step: Int
    private let done: Set<Int>
    private(set) var selected: Int?
    private var picture: [UInt8]?
    private var camera: OrbitCamera
    private var heights: [Float?]?
    /// Where the markers stand when the cell has nothing on it (fitted, see `camera`).
    static let floor: Float = 2190

    init(assets: GameAssets, renderer: SceneRenderer, campaign: Int, step: Int, done: Set<Int>) throws {
        table = CampaignTable.standard
        names = (try? TextModule(text: LCLScript.decode(assets.data.data(for: "DATA/TXT/English/GUI/Campaign.lcl")))) ?? TextModule(text: "")
        let path = campaign == 2 ? "Missions/_C_YYY.lev" : "Missions/_C_XXX.lev"
        let built = try SceneLoader.battlefield(path, from: assets.data, staticOnly: true, keepingSky: true)
        map = built.map
        heights = built.groundHeights
        self.step = step
        self.done = done
        camera = Self.camera(for: campaign, map: built.map)
        super.init(assets: assets)
        let gpu = try renderer.upload(built.mesh, textures: built.textures)
        camera.fitClipping(center: gpu.center, radius: gpu.radius)
        let v = Self.viewport
        picture = try? renderer.renderToBytes(gpu, camera: camera, width: v.width, height: v.height)
        if ProcessInfo.processInfo.environment["INCUBATION_MAINMAP"] != nil {
            for location in openLocations { print("location \(location) at \(String(describing: screenPoint(of: location))) cell \(String(describing: position(of: location)))") }
        }
        selected = openLocations.first { table.kind(of: $0).isBattle } ?? openLocations.first
    }

    /// *Assumed:* the camera (its place in the executable was not found). Fitted to the screen positions of the three places of the first step in a real screenshot (the
    /// first is on a roof 3200 units high, the others on the floor at about 2190): a vertical field of view of 0.6, 60000 units from the target, yaw 4.24, pitch 0.18.
    /// The second campaign's map has no screenshot to fit: the same angle, nearer and a little higher, around its first places.
    private static func camera(for campaign: Int, map: LevelMap) -> OrbitCamera {
        let env = ProcessInfo.processInfo.environment["INCUBATION_MAINMAP"]?.split(separator: ",").compactMap { Float($0) } ?? []
        let cs = Battlefield.cellSize
        var c = OrbitCamera()
        c.fieldOfView = 0.6
        let v: [Float] = env.count == 6 ? env : (campaign == 2 ? [5, 18, 3000, 4.24, 0.3, 50000] : [6.5, 23.8, 6454, 4.24, 0.18, 60000])   // target cell x, z; height; yaw; pitch; distance
        c.target = SIMD3(v[0] * cs, v[2], v[1] * cs)
        c.yaw = v[3]; c.pitch = v[4]; c.distance = v[5]
        return c
    }

    /// The location numbers open at this step and not yet done, for places that exist on the map.
    var openLocations: [Int] {
        (table.steps[step] ?? []).filter { !done.contains($0) && position(of: $0) != nil }
    }

    func position(of location: Int) -> (x: Int, y: Int)? {
        for (index, cell) in map.cells.enumerated() where Int(cell.actionPoints) == location { return (index % map.width, index / map.width) }
        return nil
    }

    /// Screen position (in 640 x 480 coordinates) of a place.
    func screenPoint(of location: Int) -> (x: Int, y: Int)? {
        guard let p = position(of: location) else { return nil }
        let cs = Battlefield.cellSize
        let height = Self.floor + (map.objectHeights.indices.contains(p.y * map.width + p.x) ? Float(map.objectHeights[p.y * map.width + p.x]) : 0)
        let clip = camera.viewProjection(aspect: Float(Self.viewport.width) / Float(Self.viewport.height), sceneRadius: 1) * SIMD4(Float(p.x) * cs, height, Float(p.y) * cs, 1)
        guard clip.w > 0 else { return nil }
        let ndc = SIMD2(clip.x / clip.w, clip.y / clip.w)
        return (Self.viewport.x + Int((ndc.x + 1) / 2 * Float(Self.viewport.width)), Self.viewport.y + Int((1 - ndc.y) / 2 * Float(Self.viewport.height)))
    }

    override func draw(on canvas: Canvas, now: Double) {
        background("plate_3", on: canvas)
        let v = Self.viewport
        if let picture { canvas.draw(bgra: picture, width: v.width, height: v.height, x: v.x, y: v.y) }
        painter.draw(screen: "MainMap", script: "b", texts: "b", on: canvas)
        guard let (library, palette) = assets.library("map") else { return }
        for location in openLocations {
            guard let at = screenPoint(of: location) else { continue }
            let kind = table.kind(of: location)
            if location == selected {
                // The framed picture with its ring: red for a battle, green for an upgrade, blue for a dialogue (sprites 8/9, 11/12, 14/15 of `map.LIB`).
                let base = kind.isBattle ? 8 : (kind.isUpgrade ? 11 : 14)
                canvas.draw(library.sprites[base + Int(now * 2) % 2], palette: palette, x: at.x, y: at.y, anchored: true)
                if let font = assets.font(0) {
                    let label = names[location] ?? ""
                    let width = Canvas.width(of: label, font: font)
                    let right = at.x + 22 + width < Self.viewport.x + Self.viewport.width - 4
                    canvas.draw(text: label, font: font, x: right ? at.x + 22 : at.x - 16, y: at.y - 6, align: right ? .left : .right, style: .bright)
                }
            } else {
                canvas.draw(library.sprites[7], palette: palette, x: at.x, y: at.y, anchored: true)
            }
        }
    }

    override func click(x: Int, y: Int) -> MenuAction {
        for location in openLocations {
            guard let at = screenPoint(of: location), abs(x - at.x) < 14, abs(y - at.y) < 14 else { continue }
            selected = location
            return .none
        }
        switch button(in: "MainMap", script: "b", x: x, y: y) {
        case 0: return .custom("end")
        case 2: return .custom("save")
        case 1: return selected.map { .custom("enter:\($0)") } ?? .none
        default: return .none
        }
    }
}
