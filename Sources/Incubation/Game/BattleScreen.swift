import Foundation
import IncubationKit
import QuartzCore
import simd

/// The battle screen: the frame of `Graphics/GUI/plate_5.bmp` (side columns of buttons, the unit panel, the action buttons and the radar
/// at the bottom), the 3D battlefield in its window, and the play session behind it. Coordinates are those of the 640 x 480 screen.
@MainActor
final class BattleScreen {
    static let viewport = (x: 58, y: 36, width: 524, height: 336)

    struct Button {
        let name: String
        let rect: (x: Int, y: Int, width: Int, height: Int)
        let library: String
        let sprite: Int            // the normal picture; the next one is the lit one
        let action: @MainActor (BattleScreen) -> Void
        /// Whether the button shows its lit picture while held (a mode that is on).
        var isOn: (@MainActor (BattleScreen) -> Bool)? = nil
    }

    /// How the camera follows the action (the three view buttons): on the selected unit, where the player put it, or free.
    enum ViewMode { case unit, user, free }
    var viewMode = ViewMode.unit
    /// Called when the player gives up the mission.
    var onGiveUp: (() -> Void)?
    var onSave: (() -> Void)?
    var onLoad: (() -> Void)?
    var onBriefing: (() -> Void)?
    private var remembered: OrbitCamera?
    private var beforeMagnifier: Float?
    private(set) var notice = ""
    private var noticeUntil = 0.0
    private var enemyCursor = 0

    let session: PlaySession
    let assets: GameAssets
    private let renderer: SceneRenderer
    var camera: OrbitCamera
    private(set) var buttons: [Button] = []
    var showGrid = false
    private(set) var lit: String?
    private var litUntil = 0.0

    init(mapPath: String, assets: GameAssets, renderer: SceneRenderer, squad: [Int]? = nil, loadouts: [Loadout]? = nil, names: [String]? = nil, skills: [Skills]? = nil) throws {
        self.assets = assets
        self.renderer = renderer
        session = try PlaySession(mapPath: mapPath, data: assets.data, renderer: renderer, squad: squad, loadouts: loadouts, names: names, skills: skills)
        camera = OrbitCamera.framing(gridWidth: session.state.width, gridHeight: session.state.height)
        camera.yaw = 0.35
        camera.pitch = 0.75
        camera.distance *= 0.5
        buttons = Self.makeButtons()
        session.plateDeployment = false
        focusOnSelection()
    }

    /// Centres the view on the selected unit (or the first deployment cell).
    func focusOnSelection() {
        guard viewMode == .unit else { return }
        let cell = session.selected.flatMap { session.state.units[$0].position } ?? session.state.deploymentCells.first
        guard let cell else { return }
        camera.target = SIMD3(Float(cell.x) * Battlefield.cellSize, session.floorHeight(at: cell), Float(cell.y) * Battlefield.cellSize)
    }

    /// The tooltip (`Txtmod_h`) each button shows in the top bar while the pointer is on it.
    static let tooltips: [String: Int] = [
        "remind position": 26, "recall position": 27, "save game": 24, "load game": 25, "briefing": 31, "undo turn": 39, "undo mission": 46, "give up": 29,
        "overview map": 38, "free view": 36, "user view": 35, "unit view": 34, "next unit": 30, "visible enemy": 37, "magnifier": 32, "next player": 28,
        "defend": 40, "heal": 43, "weapon mode": 42, "stimulant": 41, "rest": 44, "use": 45]

    // MARK: Buttons

    /// The side buttons are the executable's own (`InitMapInterface` 0x450a80; slot to command 0x451490, command to picture 0x451a70, to
    /// tooltip `Txtmod_h` 24-39 at 0x451570): slots are 33 pixels apart from y = 66, the left column at x = 11 and the right one at
    /// x = 594; the pictures are `Libs/mi.LIB` sprites, the next one is the lit picture. The action buttons are `ui.LIB`, two rows of three
    /// at x = 407 (`0x472120`: defense, heal, change weapon / stimulants, rest, use; tooltips 40-45).
    private static func makeButtons() -> [Button] {
        var list: [Button] = []
        func side(_ column: Int, _ row: Int, _ name: String, _ sprite: Int, _ action: @escaping @MainActor (BattleScreen) -> Void,
                  on: (@MainActor (BattleScreen) -> Bool)? = nil) {
            list.append(Button(name: name, rect: (column == 0 ? 11 : 594, 66 + 33 * row, 39, 33), library: "mi", sprite: sprite, action: action, isOn: on))
        }
        side(0, 0, "remind position", 6) { $0.remembered = $0.camera; $0.tell($0.assets.textModule("h")[26] ?? "") }
        side(0, 1, "recall position", 8) { screen in
            if let saved = screen.remembered { screen.camera = saved; screen.viewMode = .user } else { screen.tell(screen.assets.textModule("h")[27] ?? "") }
        }
        side(0, 2, "save game", 2) { screen in
            // "Unselect unit before trying to save game." (`Errors.txt` M0)
            if screen.session.selected != nil { screen.tell("Unselect the unit before saving the game.") } else { screen.onSave?() }
        }
        side(0, 3, "load game", 4) { $0.onLoad?() }
        side(0, 4, "briefing", 14) { $0.onBriefing?() }
        side(0, 5, "undo turn", 33) { $0.session.undoTurn() ? () : $0.tell("Nothing to undo yet.") }
        side(0, 6, "undo mission", 35) { $0.session.undoMission() ? () : $0.tell("Nothing to undo yet.") }
        side(0, 8, "give up", 16) { $0.onGiveUp?() }
        side(1, 0, "overview map", 20, { $0.toggleOverview() }, on: { $0.overview })
        side(1, 1, "free view", 24, { $0.viewMode = .free }, on: { $0.viewMode == .free })
        side(1, 2, "user view", 26, { $0.viewMode = .user }, on: { $0.viewMode == .user })
        side(1, 3, "unit view", 28, { $0.viewMode = .unit }, on: { $0.viewMode == .unit })
        side(1, 4, "next unit", 10) { $0.session.nextUnit(); $0.viewMode = .unit }
        side(1, 5, "visible enemy", 22) { $0.jumpToVisibleEnemy() }
        side(1, 6, "magnifier", 18, { $0.toggleMagnifier() }, on: { $0.beforeMagnifier != nil })
        side(1, 8, "next player", 12) { $0.session.confirm() }
        func action(_ i: Int, _ name: String, _ sprite: Int, _ run: @escaping @MainActor (BattleScreen) -> Void) {
            list.append(Button(name: name, rect: (407 + 31 * (i % 3), i < 3 ? 384 : 424, 31, 38), library: "ui", sprite: sprite, action: run))
        }
        action(0, "defend", 2) { $0.session.defend() }
        action(1, "heal", 4) { $0.session.heal() }
        action(2, "weapon mode", 6) { $0.tell(($0.assets.textModule("h")[42] ?? "") + " - only one weapon in this version") }
        action(3, "stimulant", 8) { $0.session.stimulant() }
        action(4, "rest", 10) { $0.session.rest() }
        action(5, "use", 12) { $0.session.use() }
        return list
    }

    func tell(_ text: String) {
        notice = text
        noticeUntil = CACurrentMediaTime() + 3
    }

    /// The overview map (button 20, key 1): the viewport goes black and the whole map is shown from above in a small picture, with the soldiers as red dots and the aliens as green markers.
    private func toggleOverview() { overview.toggle() }
    private(set) var overview = false

    private func toggleMagnifier() {
        if let saved = beforeMagnifier { camera.distance = saved; beforeMagnifier = nil } else { beforeMagnifier = camera.distance; camera.distance *= 0.4 }
    }

    /// Centres the camera on the next alien the squad can see (or has detected), one after the other.
    private func jumpToVisibleEnemy() {
        let state = session.state
        let hidden = state.unseenUnits.subtracting(state.markedUnits)
        let seen = state.units.filter { $0.isAlive && $0.owner == .computer && $0.position != nil && !hidden.contains($0.id) }
        guard !seen.isEmpty, let cell = seen[enemyCursor % seen.count].position else { tell(assets.textModule("h")[37] ?? ""); return }
        enemyCursor += 1
        camera.target = SIMD3(Float(cell.x) * Battlefield.cellSize, session.floorHeight(at: cell), Float(cell.y) * Battlefield.cellSize)
        viewMode = .user
    }

    /// The mouse wheel zooms, a drag turns and tilts the view (the executable's cursor tooltips, `Txtmod_h` 20-23, name viewing direction,
    /// camera position, height and centring; the exact gestures are not read, these are the usual ones).
    func scroll(_ amount: Float) { camera.zoom(by: amount > 0 ? 0.9 : 1.1); viewMode = viewMode == .unit ? .user : viewMode }
    func drag(dx: Float, dy: Float) { camera.orbit(dx: dx, dy: dy); viewMode = viewMode == .unit ? .user : viewMode }

    // MARK: Input

    /// A click at screen coordinates: a button, or a cell of the battlefield.
    func click(x: Int, y: Int, now: Double) {
        if let button = buttons.first(where: { x >= $0.rect.x && x < $0.rect.x + $0.rect.width && y >= $0.rect.y && y < $0.rect.y + $0.rect.height }) {
            lit = button.name; litUntil = now + 0.15
            button.action(self)
            focusOnSelection()
            return
        }
        let v = Self.viewport
        guard x >= v.x, x < v.x + v.width, y >= v.y, y < v.y + v.height else { return }
        let ndc = SIMD2(Float(x - v.x) / Float(v.width) * 2 - 1, 1 - Float(y - v.y) / Float(v.height) * 2)
        session.click(cell: session.pickCell(camera: camera, ndc: ndc, aspect: Float(v.width) / Float(v.height)))
        focusOnSelection()
    }

    func key(_ characters: String) {
        switch characters.lowercased() {
        case "q": session.rotate(by: -1)
        case "e": session.rotate(by: 1)
        case "d": session.defend()
        case "r": session.rest()
        case "p": session.stimulant()
        case "h": session.heal()
        case "u": session.use()
        case "n": session.nextUnit()
        case "\r": session.confirm()
        case "a": camera.yaw -= 0.2
        case "s": camera.yaw += 0.2
        case "w": camera.pitch = min(camera.pitch + 0.1, 1.45)
        case "x": camera.pitch = max(camera.pitch - 0.1, 0.25)
        case "+", "=": camera.zoom(by: 0.85)
        case "-": camera.zoom(by: 1.18)
        case "v": showGrid.toggle()
        // The executable's own hot keys (0x451240): 1 overview map, 2 unit view, 3 free view, 4 user view, G magnifier, T next visible enemy.
        case "1": toggleOverview()
        case "2": viewMode = .unit
        case "3": viewMode = .free
        case "4": viewMode = .user
        case "g": toggleMagnifier()
        case "t": jumpToVisibleEnemy()
        default: break
        }
        focusOnSelection()
    }

    /// True while something moves and the screen must be redrawn every frame.
    var isAnimating: Bool { session.isAnimating || lit != nil || hoveredSpot != nil }

    func advance(now: Double) {
        _ = session.advance(now: now)
        if lit != nil, now > litUntil { lit = nil }
    }

    // MARK: Deployment spots

    /// The deployment cell under the pointer, while the squad is being placed.
    private(set) var hoveredSpot: GridPoint?
    /// The button under the pointer: lit, and its tooltip is in the top bar.
    private(set) var hoveredButton: String?
    /// True while the squad is placed: the pointer is the hand over the whole screen then (screenshot of the real game).
    var isDeploying: Bool { session.state.phase == .deployment }

    func spotPosition(_ cell: GridPoint) -> (x: Int, y: Int)? {
        let v = Self.viewport
        let world = SIMD3(Float(cell.x) * Battlefield.cellSize, session.floorHeight(at: cell) + 40, Float(cell.y) * Battlefield.cellSize)
        guard let point = camera.screenPoint(of: world, width: v.width, height: v.height, sceneRadius: session.field.radius) else { return nil }
        return (v.x + Int(point.x.rounded()), v.y + Int(point.y.rounded()))
    }

    /// The free deployment cells (those without a soldier on them).
    private var freeSpots: [GridPoint] {
        session.state.deploymentCells.filter { spot in !session.state.units.contains { $0.isHuman && $0.position == spot } }
    }

    /// The mouse moved to (x, y): the red spot within reach of it gets the yellow arrows and starts to blink.
    func hover(x: Int, y: Int) {
        hoveredButton = buttons.first { x >= $0.rect.x && x < $0.rect.x + $0.rect.width && y >= $0.rect.y && y < $0.rect.y + $0.rect.height }?.name
        guard isDeploying, !overview else { hoveredSpot = nil; return }
        hoveredSpot = freeSpots.first { spot in
            guard let p = spotPosition(spot) else { return false }
            return abs(p.x - x) <= 14 && abs(p.y - y) <= 14
        }
    }

    /// The red spots (`mp.LIB` 53) of the cells to deploy on; the one under the pointer blinks on and off and shows four converging yellow arrows (48).
    private func drawSpots(on canvas: Canvas, now: Double) {
        guard isDeploying, !overview, let (library, palette) = assets.library("mp"), library.sprites.count > 53 else { return }
        let v = Self.viewport
        for spot in freeSpots {
            guard let p = spotPosition(spot), p.x >= v.x, p.x < v.x + v.width, p.y >= v.y, p.y < v.y + v.height else { continue }
            let hovered = spot == hoveredSpot
            if !hovered || Int(now * 2.5) % 2 == 0 {
                let dot = library.sprites[53]
                canvas.draw(dot, palette: palette, x: p.x - dot.width / 2, y: p.y - dot.height / 2)
            }
            if hovered {
                let arrows = library.sprites[48]
                canvas.draw(arrows, palette: palette, x: p.x - arrows.width / 2, y: p.y - arrows.height / 2)
            }
        }
    }

    /// "Deploy your units" (`Txtmod_h` 123) in the middle of the picture while soldiers are left to place, "No Units To Deploy!" (133) when all are.
    private func drawDeployText(on canvas: Canvas) {
        guard isDeploying, let font = assets.font(0) else { return }
        let left = session.state.squad.contains { $0.position == nil }
        canvas.draw(text: assets.textModule("h")[left ? 123 : 133] ?? "", font: font, x: 320, y: 63, align: .center, style: .bright)
    }

    /// The overview picture: the field from straight above in a square of 224 pixels (as in the real game), then the markers.
    private func drawOverview(on canvas: Canvas) {
        let state = session.state, size = 224, left = 208, top = 91
        var view = OrbitCamera()
        let extent = Float(max(state.width, state.height)) * Battlefield.cellSize
        view.target = SIMD3(Float(state.width - 1) * Battlefield.cellSize / 2, 0, Float(state.height - 1) * Battlefield.cellSize / 2)
        view.yaw = 0
        view.pitch = .pi / 2 - 0.001
        view.distance = extent / 2 / tan(view.fieldOfView / 2) * 1.0
        if let bytes = try? renderer.renderToBytes([session.field], camera: view, width: size, height: size) { canvas.draw(bgra: bytes, width: size, height: size, x: left, y: top) }
        guard let (library, palette) = assets.library("mp"), library.sprites.count > 32 else { return }
        let hidden = state.unseenUnits
        for unit in state.units where unit.isAlive {
            guard let cell = unit.position, unit.owner != .equipment else { continue }
            let world = SIMD3(Float(cell.x) * Battlefield.cellSize, session.floorHeight(at: cell), Float(cell.y) * Battlefield.cellSize)
            guard let p = view.screenPoint(of: world, width: size, height: size, sceneRadius: session.field.radius) else { continue }
            let x = left + Int(p.x.rounded()), y = top + Int(p.y.rounded())
            if unit.isHuman {
                // a red dot with a white rim
                for dy in -5...5 { for dx in -5...5 {
                    let d = dx * dx + dy * dy
                    if d <= 25 { canvas.setPixel(x: x + dx, y: y + dy, d > 16 ? RGBA8(r: 235, g: 235, b: 235) : RGBA8(r: 215, g: 20, b: 40)) }
                } }
            } else if unit.owner == .computer {
                _ = hidden
                let sprite = library.sprites[32]
                canvas.draw(sprite, palette: palette, x: x - sprite.width / 2, y: y - sprite.height / 2)
            }
        }
    }

    // MARK: Drawing

    func draw(on canvas: Canvas, now: Double) {
        let v = Self.viewport
        if overview {
            canvas.fill(x: v.x, y: v.y, width: v.width, height: v.height, RGBA8(r: 0, g: 0, b: 0))
            drawOverview(on: canvas)
        } else if let bytes = try? renderer.renderToBytes(session.meshes, camera: camera, width: v.width, height: v.height) {
            canvas.draw(bgra: bytes, width: v.width, height: v.height, x: v.x, y: v.y)
        }
        if let frame = assets.image("Graphics/GUI/plate_5.bmp") {
            // The frame is drawn over the picture; its window (nearly black) is cut out by drawing the 3D view first and keeping
            // the frame's own pixels only outside the window.
            drawFrame(frame, on: canvas)
        }
        drawSpots(on: canvas, now: now)
        drawDeployText(on: canvas)
        drawButtons(on: canvas)
        drawPanel(on: canvas)
        drawRadar(on: canvas)
        drawTitleBar(on: canvas)
    }

    private func drawFrame(_ frame: IndexedImage, on canvas: Canvas) {
        let v = Self.viewport
        for y in 0..<frame.height {
            for x in 0..<frame.width where !(x >= v.x && x < v.x + v.width && y >= v.y && y < v.y + v.height) {
                canvas.setPixel(x: x, y: y, frame.palette.colors[Int(frame.pixels[y * frame.width + x])])
            }
        }
    }

    private func drawButtons(on canvas: Canvas) {
        for button in buttons {
            guard let (library, palette) = assets.library(button.library), button.sprite + 1 < library.sprites.count else { continue }
            let sprite = library.sprites[button.sprite + (lit == button.name || hoveredButton == button.name || button.isOn?(self) == true || (button.name == "grid" && showGrid) ? 1 : 0)]
            canvas.draw(sprite, palette: palette, x: button.rect.x + (button.rect.width - sprite.width) / 2, y: button.rect.y + (button.rect.height - sprite.height) / 2)
        }
    }

    private func drawTitleBar(on canvas: Canvas) {
        guard let font = assets.font(0) else { return }
        let note = CACurrentMediaTime() < noticeUntil ? notice : ""
        // The top bar names the button under the pointer (`Txtmod_h` 24-46); a notice or a message of the rules takes its place for a while.
        var tip = hoveredButton.flatMap { Self.tooltips[$0] }.flatMap { assets.textModule("h")[$0 == 32 && beforeMagnifier != nil ? 33 : $0] } ?? ""
        if tip.isEmpty { tip = session.message }
        canvas.draw(text: !note.isEmpty ? note : tip, font: font, x: 60, y: 8, style: .bright)
        if !isDeploying { canvas.draw(text: "\(session.state.turn)", font: font, x: 612, y: 8, align: .right, style: .bright) }
    }

    private func drawPanel(on canvas: Canvas) {
        guard let small = assets.font(0), let large = assets.font(1) else { return }
        let state = session.state
        guard let selected = session.selected, state.units.indices.contains(selected) else {
            if state.phase != .deployment { canvas.draw(text: "Select a unit", font: large, x: 60, y: 396, style: .amber) }
            return
        }
        let unit = state.units[selected]
        if let (library, palette) = assets.library("uicons") {
            canvas.draw(library.sprites[11], palette: palette, x: 52, y: 396)            // the hexagonal plate
            canvas.draw(library.sprites[26], palette: palette, x: 62, y: 392)            // the soldier
        }
        canvas.draw(text: unit.name, font: large, x: 116, y: 388, style: .bright)
        canvas.draw(text: "HP \(unit.hitPoints)/\(unit.maxHitPoints)", font: small, x: 116, y: 408)
        canvas.draw(text: "AP \(unit.actionPoints)/\(unit.maxActionPoints)", font: small, x: 116, y: 422)
        // The action points as a gauge of cells.
        for i in 0..<max(unit.maxActionPoints, 1) {
            canvas.fill(x: 54 + i * 9, y: 446, width: 7, height: 8, i < unit.actionPoints ? RGBA8(r: 110, g: 220, b: 90) : RGBA8(r: 40, g: 60, b: 40))
        }
        let weapon = state.rules.weapons[unit.weaponID]
        canvas.draw(text: weapon?.name ?? "-", font: large, x: 230, y: 388, style: .bright)
        canvas.draw(text: "Ammo \(unit.ammunition == 255 ? "unlimited" : String(unit.ammunition))", font: small, x: 230, y: 408)
        canvas.draw(text: "Armour \(unit.frontArmour)/\(unit.rearArmour)", font: small, x: 230, y: 422)
        if unit.defending { canvas.draw(text: "defending", font: small, x: 230, y: 436, style: .amber) }
    }

    /// The radar: the map's cells as dots, the soldiers in yellow, the aliens that are shown (seen or detected) in green.
    private func drawRadar(on canvas: Canvas) {
        let state = session.state
        let area = (x: 506, y: 386, width: 90, height: 60)
        let scale = max(1, min(area.width / state.width, area.height / state.height))
        let originX = area.x + (area.width - scale * state.width) / 2, originY = area.y + (area.height - scale * state.height) / 2
        for y in 0..<state.height {
            for x in 0..<state.width {
                let cls = state.terrain[y * state.width + x]
                let color = cls == 2 ? RGBA8(r: 70, g: 120, b: 80) : (cls == 4 || cls == 3 ? RGBA8(r: 5, g: 20, b: 10) : RGBA8(r: 20, g: 55, b: 30))
                canvas.fill(x: originX + x * scale, y: originY + (state.height - 1 - y) * scale, width: scale, height: scale, color)
            }
        }
        let shown = state.unseenUnits.subtracting(state.markedUnits)
        for unit in state.units where unit.isAlive && !shown.contains(unit.id) {
            guard let p = unit.position, unit.owner != .equipment else { continue }
            let color = unit.isHuman ? RGBA8(r: 255, g: 230, b: 60) : RGBA8(r: 90, g: 255, b: 90)
            canvas.fill(x: originX + p.x * scale, y: originY + (state.height - 1 - p.y) * scale, width: max(scale, 2), height: max(scale, 2), color)
        }
    }
}
