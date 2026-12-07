import Foundation
import IncubationKit

/// The load and save windows (`Txtmod_f`: "Load" 10, "Save" 11, "-- Empty --" 1, "Exit" 0). The executable (`0x462440`, `0x4627a0`) keeps a copy of the screen that was there and draws the
/// window over it: the frame is sprite 0 of `loadsave.LIB`, the title in the small font centred at x = 320 (light grey, RGB565 0xce59 on 0x528a), ten rows "<slot>_<name>" and "Exit"
/// in the frame's bottom bar. The rows' places and colours are measured from a screenshot of the real window (the row drawing itself was not read).
@MainActor
final class LoadSaveScreen: MenuScreen {
    enum Mode { case load, save }
    let mode: Mode
    private let store: SaveStore
    private var games: [SaveGame?]
    private let current: SaveGame?
    /// The screen the window opened over.
    var backdrop: [UInt8]?
    private(set) var hoveredSlot: Int?
    private var overExit = false
    /// The slot whose name is being typed (save mode; the executable's text input, `0x449153`...: `[0x5057f0]` set, the name copied to `0x50580c`) and the text so far.
    private var editing: Int?
    private var entry = ""

    /// `current` is what a save writes (nil when there is nothing to save, as in a main menu).
    init(assets: GameAssets, mode: Mode, store: SaveStore, current: SaveGame?) {
        self.mode = mode
        self.store = store
        self.current = current
        games = store.all()
        super.init(assets: assets)
    }

    /// Rows of the list: the first one's text top, and the distance between rows (screenshot).
    private static let firstRow = 127, rowHeight = 15
    private static let listLeft = 221, listWidth = 187
    private static let exitRect = (x: 290, y: 284, width: 60, height: 18)

    override func draw(on canvas: Canvas, now: Double) {
        if let backdrop { canvas.restore(backdrop) } else { background("plate_4", on: canvas) }
        if let (library, palette) = assets.library("loadsave"), let frame = library.sprites.first {
            canvas.draw(frame, palette: palette, x: 201, y: 35)
        }
        let texts = assets.textModule("f")
        guard let font = assets.font(0) else { return }
        canvas.draw(text: texts[mode == .load ? 10 : 11] ?? "", font: font, x: 320, y: 80, align: .center,
                    style: TextStyle(main: RGBA8(r: 206, g: 202, b: 206), edge: RGBA8(r: 82, g: 81, b: 82)))
        for slot in 0..<SaveStore.slots {
            let y = Self.firstRow + slot * Self.rowHeight
            // While a name is typed the row shows it with the caret `|` appended (`0x449225`, the string at `0x4c4104`).
            let label = editing == slot ? "\(slot)_\(entry)|" : "\(slot)_\(games[slot]?.title ?? texts[1] ?? "-- Empty --")"
            if slot == hoveredSlot {
                // The row under the pointer: a dark band with thin lines above and below it, and the text in white.
                canvas.fill(x: Self.listLeft, y: y - 2, width: Self.listWidth, height: Self.rowHeight, RGBA8(r: 0, g: 0, b: 0))
                canvas.fill(x: Self.listLeft, y: y - 2, width: Self.listWidth, height: 1, RGBA8(r: 52, g: 52, b: 52))
                canvas.fill(x: Self.listLeft, y: y + Self.rowHeight - 3, width: Self.listWidth, height: 1, RGBA8(r: 52, g: 52, b: 52))
            }
            canvas.draw(text: label, font: font, x: 320, y: y, align: .center, style: slot == hoveredSlot ? .bright : .normal)
        }
        canvas.draw(text: texts[0] ?? "Exit", font: font, x: 320, y: 282, align: .center, style: .bright)
        drawNotice(on: canvas, y: 306)
    }

    private func slot(atX x: Int, y: Int) -> Int? {
        guard x >= Self.listLeft, x < Self.listLeft + Self.listWidth, y >= Self.firstRow - 2 else { return nil }
        let slot = (y - (Self.firstRow - 2)) / Self.rowHeight
        return slot < SaveStore.slots ? slot : nil
    }

    private func onExit(x: Int, y: Int) -> Bool {
        let r = Self.exitRect
        return x >= r.x && x < r.x + r.width && y >= r.y && y < r.y + r.height
    }

    override func hover(x: Int, y: Int) -> Bool {
        hoveredSlot = slot(atX: x, y: y)
        overExit = onExit(x: x, y: y)
        return hoveredSlot != nil || overExit
    }

    override func hitsControl(x: Int, y: Int) -> Bool { slot(atX: x, y: y) != nil || onExit(x: x, y: y) }

    override func click(x: Int, y: Int) -> MenuAction {
        notice = ""
        if onExit(x: x, y: y) { return .back }
        guard let slot = slot(atX: x, y: y) else { return .none }
        switch mode {
        case .load:
            if games[slot] != nil { return .custom("load:\(slot)") }
            notice = assets.textModule("f")[1] ?? ""
        case .save:
            // A click on a slot starts the text input for its name (`0x449153`...): the name of a slot that holds a game is offered for editing, an empty slot's is blank ("<slot>_"). There is no default name.
            guard current != nil else { return .none }
            editing = slot
            entry = games[slot]?.title ?? ""
        }
        return .none
    }

    func game(slot: Int) -> SaveGame? { games.indices.contains(slot) ? games[slot] : nil }
    override func buttonID(atX x: Int, y: Int) -> Int? { onExit(x: x, y: y) ? 0 : nil }

    /// The text input (`0x4392e0`, `0x4390d0`): characters from 0x20 to 0xff except the underscore (the separator of "<slot>_<name>") are added while the text is at most 128 characters and 180 pixels wide (`[0x505804]`, `[0x505800]`);
    /// backspace takes the last off; Return saves the game under the name and closes the window; Escape gives the input up.
    override func key(_ characters: String, code: UInt16) -> MenuAction {
        guard let slot = editing else { return code == 53 ? .back : .none }
        switch code {
        case 53: editing = nil
        case 36, 76:
            // Return confirms the name and the window closes at once, with no click on Exit (user: the real game does); a save that failed leaves it open.
            if var game = current {
                game.title = entry
                if store.save(game, slot: slot) { games = store.all(); editing = nil; return .back }
            }
            editing = nil
        case 51: if !entry.isEmpty { entry.removeLast() }
        default:
            guard let font = assets.font(0) else { return .none }
            for scalar in characters.unicodeScalars where scalar.value >= 0x20 && scalar.value <= 0xff && scalar != "_" {
                let candidate = entry + String(scalar)
                if candidate.count < 128, Canvas.width(of: candidate, font: font) <= 180 { entry = candidate }
            }
        }
        return .none
    }
}
