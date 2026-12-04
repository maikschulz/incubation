import Foundation
import IncubationKit
import simd

/// The campaign's "Main Map" (`Menu_b.lcl` `MainMap`): the city (or the wilderness) as a 3D picture with the places the squad can go to marked on it. The places are
/// the cells of the campaign map level (`_C_XXX.lev`, `_C_YYY.lev` for the second campaign) whose action points are a location number; which of them are open at
/// which step of the campaign is a table in the executable (`CreateLocationMap` 0x431420), see `CampaignTable`.
@MainActor
final class MainMapScreen: MenuScreen {
    override var buttonScript: (screen: String, script: String)? { ("MainMap", "b") }
    override var hiddenButtons: Set<Int> { selected == nil ? [1] : [] }
    override func hitsControl(x: Int, y: Int) -> Bool { location(at: x, y: y) != nil || buttonID(atX: x, y: y) != nil }
    static let viewport = (x: 63, y: 54, width: 536, height: 312)

    private let table: CampaignTable
    private let names: TextModule
    private let map: LevelMap
    private let step: Int
    private let done: Set<Int>
    private(set) var selected: Int?
    /// The place under the mouse: its marker and name show while the pointer is on it (and the pointer becomes a hand).
    private(set) var hovered: Int?
    private var picture: [UInt8]?
    private var camera: OrbitCamera
    private let mesh: RenderMesh
    private var surfaceCache: [Int: SIMD3<Float>] = [:]
    /// Where a marker stands when no surface is found under it: this high above the ground plus the cell's object height.
    static let floor: Float = 2190
    /// A place is drawn 1172 and 748 world units before its cell's centre along x and z: the ring of the first place stands on the junction of the two stripes of a roof (a screenshot of
    /// the real screen), which the mesh puts at that distance from the cell it belongs to.
    static let placeOffset = SIMD2<Float>(-1172, -748)

    init(assets: GameAssets, renderer: SceneRenderer, campaign: Int, step: Int, done: Set<Int>) throws {
        table = CampaignTable.standard
        names = (try? TextModule(text: LCLScript.decode(assets.data.data(for: "DATA/TXT/English/GUI/Campaign.lcl")))) ?? TextModule(text: "")
        let path = campaign == 2 ? "Missions/_C_YYY.lev" : "Missions/_C_XXX.lev"
        var built = try SceneLoader.battlefield(path, from: assets.data, staticOnly: true, keepingSky: true)
        // The sky is one big octagon of eight tall faces. It is not lit (lit by their normals the faces differ in brightness and show seams where two meet) and its pictures
        // are sampled clamped (repeated, their edges bleed into the opposite side as a bright line).
        let reach = built.mesh.boundsMax - built.mesh.boundsMin
        for i in stride(from: 0, to: built.mesh.indices.count, by: 3) {
            let ids = (0..<3).map { Int(built.mesh.indices[i + $0]) }
            let corners = ids.map { built.mesh.vertices[$0].position }
            let extent = corners.reduce(corners[0]) { simd_max($0, $1) } - corners.reduce(corners[0]) { simd_min($0, $1) }
            if extent.y > 20000, max(extent.x, extent.z) > reach.x * 0.15 { for id in ids { built.mesh.vertices[id].clampsEdges = 1 } }
        }
        map = built.map
        mesh = built.mesh
        self.step = step
        self.done = done
        camera = Self.camera(for: campaign, map: built.map)
        super.init(assets: assets)
        let gpu = try renderer.upload(built.mesh, textures: built.textures)
        camera.fitClipping(center: gpu.center, radius: gpu.radius)
        let v = Self.viewport
        picture = try? renderer.renderToBytes(gpu, camera: camera, width: v.width, height: v.height)
        if ProcessInfo.processInfo.environment["INCUBATION_MAINMAP"] != nil {
            for location in openLocations { print("location \(location) at \(String(describing: screenPoint(of: location))) cell \(String(describing: position(of: location))) height \(String(describing: worldPoint(of: location)?.y))") }
        }
    }

    /// Places that burn in the picture (`CreateBGB (n, 7_fire, x, y, z, ...)` of the map's script, in centimetres: 16 world units each). Two of the four stand behind buildings in this
    /// view, which is why only these show (checked by projecting them through the camera against screenshots).
    private static let fires: [(x: Float, y: Float, z: Float)] = [(900, 2377, 575), (3857, 4570, 420)]

    /// *Assumed:* the camera (its place in the executable was not found). Fitted to landmarks of two screenshots of the real screen: the four green towers (their caps, whose
    /// world positions come from the mesh), the junction of the stripes on the roof in front (where the first place's ring stands) and five places of a later step; the
    /// error is 3 pixels: a vertical field of view of 0.571, 66031 units from the target, yaw 4.219, pitch 0.121.
    /// The second campaign's map has no screenshot to fit: the same angle, nearer and a little higher, around its first places.
    private static func camera(for campaign: Int, map: LevelMap) -> OrbitCamera {
        let env = ProcessInfo.processInfo.environment["INCUBATION_MAINMAP"]?.split(separator: ",").compactMap { Float($0) } ?? []
        let cs = Battlefield.cellSize
        var c = OrbitCamera()
        c.fieldOfView = campaign == 2 ? 0.6 : 0.571
        let v: [Float] = env.count == 6 ? env : (campaign == 2 ? [5, 18, 3000, 4.24, 0.3, 50000] : [5.785, 23.551, 6211, 4.219, 0.121, 66031])   // target cell x, z; height; yaw; pitch; distance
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

    /// Where a place stands in the scene: its cell's centre moved by `placeOffset`, on the highest surface under that point below the roofs' antennas (a ray down through the mesh);
    /// where the mesh has none, `floor` above the ground plus the cell's object height (a fit to screenshots).
    func worldPoint(of location: Int) -> SIMD3<Float>? {
        if let hit = surfaceCache[location] { return hit }
        guard let p = position(of: location) else { return nil }
        let x = Float(p.x) * Battlefield.cellSize + Self.placeOffset.x, z = Float(p.y) * Battlefield.cellSize + Self.placeOffset.y
        var best: Float?
        for i in stride(from: 0, to: mesh.indices.count, by: 3) {
            let p0 = mesh.vertices[Int(mesh.indices[i])].position, p1 = mesh.vertices[Int(mesh.indices[i + 1])].position, p2 = mesh.vertices[Int(mesh.indices[i + 2])].position
            let d = (p1.z - p2.z) * (p0.x - p2.x) + (p2.x - p1.x) * (p0.z - p2.z)
            if abs(d) < 1 { continue }
            let a = ((p1.z - p2.z) * (x - p2.x) + (p2.x - p1.x) * (z - p2.z)) / d, b = ((p2.z - p0.z) * (x - p2.x) + (p0.x - p2.x) * (z - p2.z)) / d
            if a < 0 || b < 0 || a + b > 1 { continue }
            let y = a * p0.y + b * p1.y + (1 - a - b) * p2.y
            let ceiling = Self.surfaceCeiling
            if y > -1000 && y < ceiling && y > (best ?? -Float.infinity) { best = y }
        }
        let index = p.y * map.width + p.x
        let y = best ?? (Self.floor + (map.objectHeights.indices.contains(index) ? Float(map.objectHeights[index]) : 0))
        let point = SIMD3(x, y, z)
        surfaceCache[location] = point
        return point
    }
    /// Surfaces above this (spires, antennas) do not hold a ring.
    static let surfaceCeiling: Float = 6000

    /// Screen position (in 640 x 480 coordinates) of a place.
    func screenPoint(of location: Int) -> (x: Int, y: Int)? {
        guard let world = worldPoint(of: location) else { return nil }
        let clip = camera.viewProjection(aspect: Float(Self.viewport.width) / Float(Self.viewport.height), sceneRadius: 1) * SIMD4(world.x, world.y, world.z, 1)
        guard clip.w > 0 else { return nil }
        let ndc = SIMD2(clip.x / clip.w, clip.y / clip.w)
        return (Self.viewport.x + Int((ndc.x + 1) / 2 * Float(Self.viewport.width)), Self.viewport.y + Int((1 - ndc.y) / 2 * Float(Self.viewport.height)))
    }

    override func draw(on canvas: Canvas, now: Double) {
        background("plate_3", on: canvas)
        let v = Self.viewport
        if let picture { canvas.draw(bgra: picture, width: v.width, height: v.height, x: v.x, y: v.y) }
        painter.draw(screen: "MainMap", script: "b", texts: "b", on: canvas, hiding: selected == nil ? [1] : [])
        guard let (library, palette) = assets.library("map") else { return }
        drawFires(on: canvas, now: now)
        let active = hovered ?? selected
        for location in openLocations {
            guard let at = screenPoint(of: location) else { continue }
            let kind = table.kind(of: location)
            if location == active {
                // The framed picture with its ring: red for a battle, blue for an upgrade place, green for a dialogue (sprites 8/9, 14/15, 11/12 of `map.LIB`; real screenshots).
                let base = kind.isBattle ? 8 : (kind.isUpgrade ? 14 : 11)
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

    /// Flames: a few flickering tongues of orange and yellow (the executable's fire is a particle effect; this is a stand-in).
    private func drawFires(on canvas: Canvas, now: Double) {
        let clip = camera.viewProjection(aspect: Float(Self.viewport.width) / Float(Self.viewport.height), sceneRadius: 1)
        for (index, fire) in Self.fires.enumerated() {
            let p = clip * SIMD4(fire.x * 16, fire.z * 16, fire.y * 16, 1)
            guard p.w > 0 else { continue }
            let x = Self.viewport.x + Int((p.x / p.w + 1) / 2 * Float(Self.viewport.width)), y = Self.viewport.y + Int((1 - p.y / p.w) / 2 * Float(Self.viewport.height))
            for i in 0..<7 {
                let phase = now * 9 + Double(index * 5 + i) * 1.7
                let height = 5 + Int((sin(phase) + 1) * 2.5) + (i % 3)
                let left = x - 3 + i
                canvas.fill(x: left, y: y - height, width: 1, height: height, i % 2 == 0 ? RGBA8(r: 255, g: 150, b: 30) : RGBA8(r: 255, g: 220, b: 80))
            }
        }
    }

    /// Called as the mouse moves (screen coordinates): returns true over a place, where the pointer is a hand.
    override func hover(x: Int, y: Int) -> Bool {
        hovered = location(at: x, y: y)
        return hovered != nil
    }

    private func location(at x: Int, y: Int) -> Int? {
        for location in openLocations {
            guard let at = screenPoint(of: location), abs(x - at.x) < 14, abs(y - at.y) < 14 else { continue }
            return location
        }
        return nil
    }

    override func click(x: Int, y: Int) -> MenuAction {
        if let location = location(at: x, y: y) { selected = location; return .none }
        switch button(in: "MainMap", script: "b", x: x, y: y, skipping: selected == nil ? [1] : []) {
        case 0: return .custom("end")
        case 2: return .custom("save")
        case 1: return selected.map { .custom("enter:\($0)") } ?? .none
        default: return .none
        }
    }
}
