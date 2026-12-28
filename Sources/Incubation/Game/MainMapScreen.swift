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
    static let viewport = MainMapCamera.window

    private let table: CampaignTable
    private let names: TextModule
    private let map: LevelMap
    private let step: Int
    private let campaign: Int
    /// The triangles of the city (the sky left out): what hides a fire.
    private let occluders: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)]
    private let done: Set<Int>
    private(set) var selected: Int?
    /// The place under the mouse: its marker and name show while the pointer is on it (and the pointer becomes a hand).
    private(set) var hovered: Int?
    private var picture: [UInt8]?
    private var pictureSize = (width: 0, height: 0)
    private var camera: OrbitCamera
    private let renderer: SceneRenderer
    private var gpu: GPUMesh?
    /// Dragging with the right button turns the eye about the city's middle (`MainMapOrbit`): the movement since the last frame, the frame's clock, and the turn.
    private var orbit = MainMapOrbit(height: 0)
    private var pendingDrag = (x: Float(0), y: Float(0))
    private var lastFrame: Double?
    /// The place the squad is at (the last one entered): it keeps the full red ring until another place is chosen (the user's observation of the real game: the click takes the ring off it).
    private let current: Int?

    init(assets: GameAssets, renderer: SceneRenderer, campaign: Int, step: Int, done: Set<Int>, current: Int? = nil) throws {
        self.current = current
        table = CampaignTable.standard
        names = (try? TextModule(text: LCLScript.decode(assets.data.data(for: "DATA/TXT/English/GUI/Campaign.lcl")))) ?? TextModule(text: "")
        let path = campaign == 2 ? "Missions/_C_YYY.lev" : "Missions/_C_XXX.lev"
        var built = try SceneLoader.battlefield(path, from: assets.data, staticOnly: true, keepingSky: true)
        // The sky is one big octagon of eight tall faces. Mode 1 marks it, so that it hides no fire.
        let reach = built.mesh.boundsMax - built.mesh.boundsMin
        for i in stride(from: 0, to: built.mesh.indices.count, by: 3) {
            let ids = (0..<3).map { Int(built.mesh.indices[i + $0]) }
            let corners = ids.map { built.mesh.vertices[$0].position }
            let extent = corners.reduce(corners[0]) { simd_max($0, $1) } - corners.reduce(corners[0]) { simd_min($0, $1) }
            if extent.y > 20000, max(extent.x, extent.z) > reach.x * 0.15 { for id in ids { built.mesh.vertices[id].clampsEdges = 1 } }
        }
        map = built.map
        // The solid scene without the sky: what hides a fire.
        var triangles: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = []
        for i in stride(from: 0, to: built.mesh.indices.count, by: 3) {
            let v = (0..<3).map { built.mesh.vertices[Int(built.mesh.indices[i + $0])] }
            if v.contains(where: { $0.clampsEdges == 1 }) { continue }
            triangles.append((v[0].position, v[1].position, v[2].position))
        }
        occluders = triangles
        self.campaign = campaign
        self.step = step
        self.done = done
        camera = Self.camera(step: step)
        self.renderer = renderer
        orbit = MainMapOrbit(height: MainMapCamera.eye(step: step).y)
        super.init(assets: assets)
        let gpu = try renderer.upload(built.mesh, textures: built.textures)
        self.gpu = gpu
        camera.fitClipping(center: gpu.center, radius: gpu.radius)
        flames.tickLength = 1.0 / 25
        for fire in Self.fireScripts[campaign] ?? [] { flames.addFire(x: fire.x, y: fire.y, z: fire.z, live: fire.live, random: fire.random) }
        updateDepths()
        if ProcessInfo.processInfo.environment["INCUBATION_MAINMAP"] != nil {
            for location in openLocations { print("location \(location) at \(String(describing: screenPoint(of: location))) cell \(String(describing: position(of: location))) height \(String(describing: worldPoint(of: location)?.y))") }
        }
    }

    /// The fires of the campaign's script (`CreateBGB (n, 7_fire, x, y, z, live, random, gamma)` of `_C_XXX.lcl` and `_C_YYY.lcl`; the position in centimetres: the executable stores it times 16).
    private static let fireScripts: [Int: [(x: Float, y: Float, z: Float, live: Int, random: Int)]] = [
        1: [(5905, 2095, 555, 30, 40), (900, 2377, 555, 20, 40), (2975, 1860, 355, 50, 50), (3857, 4570, 420, 30, 30)],
        2: [(1670, 4777, 330, 30, 40), (3985, 6140, 0, 20, 40), (5195, 11300, 750, 50, 50), (1267, 9182, 500, 30, 30)],
    ]

    /// The flame puffs (`BlobSystem`: a creator per fire), 25 ticks a second as the map's loop is held to (`0x47f2e0 (10, 25)`).
    private var flames = BlobSystem(seed: 7)
    /// The city as the eye sees it, for hiding the puffs behind buildings.
    private var depths: DepthMap?

    /// Recomputed when the eye moves.
    private func updateDepths() {
        let v = Self.viewport
        depths = DepthMap(width: v.width, height: v.height, viewProjection: camera.viewProjection(aspect: Float(v.width) / Float(v.height), sceneRadius: 1), triangles: occluders)
    }

    /// The camera of the executable (`MainMapCamera`): the eye of the campaign's step looking at the middle of the city, with the lens of the picture's window.
    private static func camera(step: Int) -> OrbitCamera {
        var c = OrbitCamera()
        c.fixed = (eye: MainMapCamera.eye(step: step), target: MainMapCamera.target)
        c.target = MainMapCamera.target
        c.fieldOfView = MainMapCamera.verticalFieldOfView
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

    /// Where a place stands in the scene: the middle of its cell, as high as the cell's object height (3200 on a building, 0 on the ground).
    func worldPoint(of location: Int) -> SIMD3<Float>? {
        guard let p = position(of: location) else { return nil }
        let index = p.y * map.width + p.x
        return SIMD3(Float(p.x) * Battlefield.cellSize, map.objectHeights.indices.contains(index) ? Float(map.objectHeights[index]) : 0, Float(p.y) * Battlefield.cellSize)
    }

    /// Screen position (in 640 x 480 coordinates) of a place.
    func screenPoint(of location: Int) -> (x: Int, y: Int)? {
        guard let world = worldPoint(of: location) else { return nil }
        let clip = camera.viewProjection(aspect: Float(Self.viewport.width) / Float(Self.viewport.height), sceneRadius: 1) * SIMD4(world.x, world.y, world.z, 1)
        guard clip.w > 0 else { return nil }
        let ndc = SIMD2(clip.x / clip.w, clip.y / clip.w)
        return (Self.viewport.x + Int((ndc.x + 1) / 2 * Float(Self.viewport.width)), Self.viewport.y + Int((1 - ndc.y) / 2 * Float(Self.viewport.height)))
    }

    /// The pointer moved with the right button held: the movement in screen pixels (collected for the next frame, as the executable reads it once a frame).
    func rightDrag(dx: Float, dy: Float) { pendingDrag.x += dx; pendingDrag.y += dy }

    /// Runs the executable's frames (25 a second) up to `now`: each takes the pointer's movement since the last and turns the eye (`MainMapOrbit.step`); the picture is drawn again when the eye moved.
    private func stepCamera(now: Double) {
        guard let last = lastFrame else { lastFrame = now; return }
        var frames = min(Int((now - last) * 25), 5)
        guard frames > 0 else { return }
        lastFrame = last + Double(frames) / 25
        var moved = false
        while frames > 0 {
            let before = orbit
            let (ix, iy) = (Int(pendingDrag.x), Int(pendingDrag.y))
            pendingDrag = (pendingDrag.x - Float(ix), pendingDrag.y - Float(iy))
            orbit.step(dx: ix, dy: iy)
            moved = moved || orbit != before
            frames -= 1
        }
        guard moved, let gpu else { return }
        let eye = orbit.eye(base: MainMapCamera.eye(step: step))
        camera.fixed = (eye: eye, target: MainMapCamera.target)
        camera.fitClipping(center: gpu.center, radius: gpu.radius)
        picture = nil
        updateDepths()
    }

    override func draw(on canvas: Canvas, now: Double) {
        stepCamera(now: now)
        background("plate_3", on: canvas)
        let v = Self.viewport
        // The city is drawn again when the eye has moved or the picture has changed its size.
        let size = canvas.pictureSize(x: v.x, y: v.y, width: v.width, height: v.height)
        if let gpu, picture == nil || pictureSize != size {
            picture = try? renderer.renderToBytes(gpu, camera: camera, width: size.width, height: size.height)
            pictureSize = size
        }
        if let picture { canvas.draw(bgra: picture, width: pictureSize.width, height: pictureSize.height, x: v.x, y: v.y, as: (v.width, v.height)) }
        painter.draw(screen: "MainMap", script: "b", texts: "b", on: canvas, hiding: selected == nil ? [1] : [])
        guard let (library, palette) = assets.library("map") else { return }
        drawFires(on: canvas, now: now)
        // The rings, frames and names belong to the picture: they are painted only inside the camera's window, never over the plate's decoration around it (the picture turns, and a place can leave the window).
        let inWindow: (Int, Int) -> Bool = { x, y in x >= v.x && x < v.x + v.width && y >= v.y && y < v.y + v.height }
        let outside: (Int, Int) -> Bool = { x, y in !inWindow(canvas.scale.logical(x), canvas.scale.logical(y)) }
        for location in openLocations {
            guard let at = screenPoint(of: location) else { continue }
            let kind = table.kind(of: location)
            let isHovered = location == hovered, isChosen = location == selected || (location == current && selected == nil)
            if isHovered || isChosen {
                // The framed picture with its ring: red for a battle, blue for an upgrade place, green for a dialogue (sprites 8/9, 14/15, 11/12 of `map.LIB`: the first has the full red ring, the second the light one).
                // The pointer on a place shows the light ring, a click the full one, and the place the squad is at keeps it only while no other place is chosen; nothing blinks.
                let base = kind.isBattle ? 8 : (kind.isUpgrade ? 14 : 11)
                canvas.draw(library.sprites[base + (isChosen ? 0 : 1)], palette: palette, x: at.x, y: at.y, anchored: true, skipping: outside)
                if (isHovered || location == selected), inWindow(at.x, at.y), let font = assets.font(0) {
                    let label = names[location] ?? ""
                    let width = Canvas.width(of: label, font: font)
                    let right = at.x + 22 + width < v.x + v.width - 4
                    // The name stays inside the window too: pushed in from its left, top and bottom edges.
                    let x = right ? at.x + 22 : max(at.x - 16, v.x + 4 + width)
                    let y = min(max(at.y - 6, v.y + 2), v.y + v.height - 16)
                    canvas.draw(text: label, font: font, x: x, y: y, align: right ? .left : .right, style: .bright)
                }
            } else {
                canvas.draw(library.sprites[7], palette: palette, x: at.x, y: at.y, anchored: true, skipping: outside)
            }
        }
    }

    /// The flames: the creators' puffs (cells of the world's `anim` sheet, row 0, added to the picture, sized by the camera), depth-tested against the city (`DepthMap`).
    private func drawFires(on canvas: Canvas, now: Double) {
        flames.advance(to: now)
        guard let sheet = assets.effectSheet(worldSet: map.worldSet), let depths else { return }
        let v = Self.viewport
        for blob in flames.blobs where blob.delay == 0 {
            guard let placed = camera.screenPoint(of: blob.position, size: blob.size, width: v.width, height: v.height, sceneRadius: 1) else { continue }
            let depth = camera.viewDepth(of: blob.position) - blob.size / 4   // `0x40a6cf`
            canvas.addCell(of: sheet.rgba, sheetWidth: sheet.width, cellX: min(max(blob.frame, 0), 7) * 32, cellY: blob.row * 32, cellSize: 32,
                           centreX: v.x + Int(placed.point.x), centreY: v.y + Int(placed.point.y), pixels: Int(placed.pixels), clip: v, skipping: { depths.hides(depth: depth, x: canvas.scale.logical($0) - v.x, y: canvas.scale.logical($1) - v.y) })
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
            let v = Self.viewport
            guard x >= v.x, x < v.x + v.width, y >= v.y, y < v.y + v.height else { continue }   // a place outside the window (behind the plate's decoration) cannot be picked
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
