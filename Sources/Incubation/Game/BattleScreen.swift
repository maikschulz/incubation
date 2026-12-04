import Foundation
import IncubationKit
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
    }

    let session: PlaySession
    let assets: GameAssets
    private let renderer: SceneRenderer
    var camera: OrbitCamera
    private(set) var buttons: [Button] = []
    var showGrid = false
    private(set) var lit: String?
    private var litUntil = 0.0

    init(mapPath: String, assets: GameAssets, renderer: SceneRenderer) throws {
        self.assets = assets
        self.renderer = renderer
        session = try PlaySession(mapPath: mapPath, data: assets.data, renderer: renderer)
        camera = OrbitCamera.framing(gridWidth: session.state.width, gridHeight: session.state.height)
        camera.yaw = 0.35
        camera.pitch = 0.75
        camera.distance *= 0.5
        buttons = Self.makeButtons()
        focusOnSelection()
    }

    /// Centres the view on the selected unit (or the first deployment cell).
    func focusOnSelection() {
        let cell = session.selected.flatMap { session.state.units[$0].position } ?? session.state.deploymentCells.first
        guard let cell else { return }
        camera.target = SIMD3(Float(cell.x) * Battlefield.cellSize, session.floorHeight(at: cell), Float(cell.y) * Battlefield.cellSize)
    }

    // MARK: Buttons

    /// The slots of `plate_5.bmp`: nine in each side column, six at the bottom right. The pictures are from `Libs/mi.LIB` (the side
    /// buttons, a normal and a lit one each) and `Libs/ui.LIB` (the actions). *Which button does what is chosen here:* the original's
    /// assignment is in its interface code, which has not been read.
    private static func makeButtons() -> [Button] {
        var list: [Button] = []
        func side(_ column: Int, _ row: Int, _ name: String, _ sprite: Int, _ action: @escaping @MainActor (BattleScreen) -> Void) {
            list.append(Button(name: name, rect: (column == 0 ? 14 : 598, 63 + 32 * row, 32, 30), library: "mi", sprite: sprite, action: action))
        }
        side(0, 0, "tilt up", 4) { $0.camera.pitch = min($0.camera.pitch + 0.12, 1.45) }
        side(0, 1, "tilt down", 2) { $0.camera.pitch = max($0.camera.pitch - 0.12, 0.25) }
        side(0, 2, "rotate left", 33) { $0.camera.yaw -= 0.2 }
        side(0, 3, "rotate right", 35) { $0.camera.yaw += 0.2 }
        side(0, 4, "zoom in", 18) { $0.camera.zoom(by: 0.85) }
        side(0, 5, "zoom out", 6) { $0.camera.zoom(by: 1.18) }
        side(0, 8, "leave", 16) { _ in }
        side(1, 0, "grid", 20) { $0.showGrid.toggle() }
        side(1, 1, "next unit", 10) { $0.session.nextUnit() }
        side(1, 2, "unit list", 14) { $0.session.nextUnit() }
        side(1, 8, "end turn", 12) { $0.session.confirm() }
        func action(_ i: Int, _ name: String, _ sprite: Int, _ run: @escaping @MainActor (BattleScreen) -> Void) {
            list.append(Button(name: name, rect: (408 + 31 * (i % 3), i < 3 ? 384 : 424, 28, 34), library: "ui", sprite: sprite, action: run))
        }
        action(0, "defend", 2) { $0.session.defend() }
        action(1, "heal", 4) { $0.session.heal() }
        action(2, "turn left", 6) { $0.session.rotate(by: -1) }
        action(3, "stimulant", 8) { $0.session.stimulant() }
        action(4, "rest", 10) { $0.session.rest() }
        action(5, "use", 12) { $0.session.use() }
        return list
    }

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
        case "+", "=": camera.zoom(by: 0.85)
        case "-": camera.zoom(by: 1.18)
        case "g": showGrid.toggle()
        default: break
        }
        focusOnSelection()
    }

    /// True while something moves and the screen must be redrawn every frame.
    var isAnimating: Bool { session.isAnimating || lit != nil }

    func advance(now: Double) {
        _ = session.advance(now: now)
        if lit != nil, now > litUntil { lit = nil }
    }

    // MARK: Drawing

    func draw(on canvas: Canvas, now: Double) {
        let v = Self.viewport
        if let bytes = try? renderer.renderToBytes(session.meshes, camera: camera, width: v.width, height: v.height) {
            canvas.draw(bgra: bytes, width: v.width, height: v.height, x: v.x, y: v.y)
        }
        if let frame = assets.image("Graphics/GUI/plate_5.bmp") {
            // The frame is drawn over the picture; its window (nearly black) is cut out by drawing the 3D view first and keeping
            // the frame's own pixels only outside the window.
            drawFrame(frame, on: canvas)
        }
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
            let sprite = library.sprites[button.sprite + (lit == button.name || (button.name == "grid" && showGrid) ? 1 : 0)]
            canvas.draw(sprite, palette: palette, x: button.rect.x + (button.rect.width - sprite.width) / 2, y: button.rect.y + (button.rect.height - sprite.height) / 2)
        }
    }

    private func drawTitleBar(on canvas: Canvas) {
        guard let font = assets.font(0) else { return }
        canvas.draw(text: session.message.isEmpty ? session.headline.split(separator: "·").first.map(String.init) ?? "" : session.message,
                    font: font, x: 80, y: 8, style: .normal)
        canvas.draw(text: "\(session.state.turn)", font: font, x: 612, y: 8, align: .right, style: .bright)
    }

    private func drawPanel(on canvas: Canvas) {
        guard let small = assets.font(0), let large = assets.font(1) else { return }
        let state = session.state
        guard let selected = session.selected, state.units.indices.contains(selected) else {
            canvas.draw(text: state.phase == .deployment ? "Deploy your units" : "Select a unit", font: large, x: 60, y: 396, style: .amber)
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
