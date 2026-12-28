import Foundation
import IncubationKit

/// The load and save windows (`Txtmod_f`: "Load" 10, "Save" 11, "-- Empty --" 1, "Exit" 0), as the executable's slot window builds them (`0x447bc0` opens it, `0x4480f0` draws, `0x448780` follows
/// the pointer, `0x4490f0` takes a click): a copy of the screen that was there, on it sprite 0 of `loadsave.LIB` at the window's origin (220, 100: `[0x4c5be0]`, `[0x4c5be4]`) less (22, 58),
/// the title, ten rows "<slot>_<name>" of the slots 0...29, a scroll thumb at their right and "Exit" below them. The executable gives the text routine the baseline; `Canvas.draw(text:)`
/// takes a y ten pixels above it.
@MainActor
final class LoadSaveScreen: MenuScreen {
    enum Mode { case load, save }
    let mode: Mode
    private let store: SaveStore
    private var games: [SaveGame?]
    private let current: SaveGame?
    /// The screen the window opened over.
    var backdrop: Canvas.Snapshot?
    /// The slot under the pointer (`[0x50c764]`), drawn as the selected one.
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

    /// The first slot shown and the thumb's offset.
    private var list = SlotScroll()
    private static let rows = SlotScroll.rows

    override func draw(on canvas: Canvas, now: Double) {
        if let backdrop { canvas.restore(backdrop) } else { background("plate_4", on: canvas) }
        if let (library, palette) = assets.library("loadsave"), let frame = library.sprites.first {
            canvas.draw(frame, palette: palette, x: 198, y: 42)
        }
        let texts = assets.textModule("f")
        guard let font = assets.font(0) else { return }
        drawThumb(on: canvas)
        for row in 0..<Self.rows {
            let slot = list.first + row, y = 127 + row * 15
            // While a name is typed the row shows it with the caret `|` appended (`0x449225`, the string at `0x4c4104`).
            let label = editing == slot ? "\(slot)_\(entry)|" : "\(slot)_\(games[slot]?.title ?? texts[1] ?? "-- Empty --")"
            let selected = slot == hoveredSlot
            if selected {
                // The row under the pointer: what is behind it at half brightness (`0x463f00`) and a line in 0x3941 above and below, the text in white.
                canvas.dim(x: 220, y: y, width: 190, height: 15)
                canvas.fill(x: 220, y: y, width: 190, height: 1, RGBA8(r: 57, g: 40, b: 8))
                canvas.fill(x: 220, y: y + 15, width: 190, height: 1, RGBA8(r: 57, g: 40, b: 8))
            }
            let black = RGBA8(r: 0, g: 0, b: 0)
            canvas.draw(text: label, font: font, x: 320, y: y + 3, align: .center,
                        style: TextStyle(main: selected ? RGBA8(r: 255, g: 255, b: 255) : RGBA8(r: 156, g: 154, b: 156), edge: black))
        }
        canvas.draw(text: texts[mode == .load ? 10 : 11] ?? "", font: font, x: 320, y: 81, align: .center,
                    style: TextStyle(main: RGBA8(r: 255, g: 255, b: 255), edge: RGBA8(r: 82, g: 81, b: 82)))
        if let exitFont = assets.font(1) {
            let style = overExit ? TextStyle(main: RGBA8(r: 255, g: 255, b: 255), edge: RGBA8(r: 99, g: 101, b: 99))
                : TextStyle(main: RGBA8(r: 165, g: 162, b: 165), edge: RGBA8(r: 57, g: 56, b: 57))
            canvas.draw(text: texts[0] ?? "Exit", font: exitFont, x: 320, y: 289, align: .center, style: style)
        }
        drawNotice(on: canvas, y: 312)
    }

    /// The scroll thumb (`0x4480f0`): 50 lines of 10 pixels at x = 410, from 95 below the offset, only where 120 < y < 280. Their colour is put together as a 16-bit word from three counters that
    /// rise for 25 lines and fall again (red 6, green 5, blue 3 a line); the green counter is shifted by 3, so its low two bits run into the blue field.
    private func drawThumb(on canvas: Canvas) {
        var red = 0, green = 0, blue = 0
        for line in 0..<50 {
            let step = line < 25 ? 1 : -1
            red += 6 * step; green += 5 * step; blue += 3 * step
            let y = list.thumb + 95 + line
            guard y > 120, y < 280 else { continue }
            let word = ((((red & 0xf8) << 5) + green) * 8 + (blue >> 3)) & 0xffff
            let r = word >> 11, g = (word >> 5) & 0x3f, b = word & 0x1f
            canvas.fill(x: 410, y: y, width: 10, height: 1, RGBA8(r: UInt8(r << 3 | r >> 2), g: UInt8(g << 2 | g >> 4), b: UInt8(b << 3 | b >> 2)))
        }
    }

    /// The pointer on the scroll bar with the button down (`0x449420`): x in 411...439, y in 119...281.
    private func drag(x: Int, y: Int) -> Bool {
        guard x > 410, x < 440, y > 118, y < 282 else { return false }
        list.drag(toY: y)
        return true
    }

    /// The mouse wheel or a two-finger scroll. The list stands still while a name is typed, so the row being typed in stays in view; the row under the pointer stays selected.
    func wheel(_ delta: Float, precise: Bool) {
        guard editing == nil else { return }
        let row = hoveredSlot.map { $0 - list.first }
        list.wheel(delta, precise: precise)
        hoveredSlot = row.map { list.first + $0 }
    }

    /// The row under (x, y) as `0x448780` counts them: x in 221...409, y in 126...339, the row (y - 129) / 15 rounded towards zero. Rows 0...9 are slots, 10 is Exit.
    private func row(atX x: Int, y: Int) -> Int? {
        guard x > 220, x < 410, y > 125, y < 340 else { return nil }
        return (y - 129) / 15
    }

    override func hover(x: Int, y: Int) -> Bool {
        // The pointer is not followed while a name is typed (`0x448681`).
        guard editing == nil else { return false }
        if pointerHeld { _ = drag(x: x, y: y) }
        let row = row(atX: x, y: y)
        hoveredSlot = row.flatMap { $0 < Self.rows ? list.first + $0 : nil }
        // The word "Exit" reaches into the row below its own: it lights up and answers there too (row 11 is taken for 10, `0x448828`).
        overExit = row.map(isExit) ?? false
        return hoveredSlot != nil || overExit
    }

    /// The row the pointer is on, for the tick of `click_3.wav` as it changes (`0x448858`, `[0x50c23c]`).
    var hoveredRow: Int? { overExit ? Self.rows : hoveredSlot.map { $0 - list.first } }

    override func hitsControl(x: Int, y: Int) -> Bool { row(atX: x, y: y).map { $0 < Self.rows || isExit($0) } ?? false }

    /// The executable lights Exit on row 11 but takes a click on row 10 only (`0x4490fc`: the slot is -1 there), so most of the word does not answer; the port takes both rows (asked for by the user).
    private func isExit(_ row: Int) -> Bool { row == Self.rows || row == Self.rows + 1 }

    /// A click on a slot or on Exit sounds `click_4.wav` (`0x449106`, `[0x50c238]`).
    override func clickSound(atX x: Int, y: Int) -> String? { editing == nil && hitsControl(x: x, y: y) ? "click_4" : nil }

    override func click(x: Int, y: Int) -> MenuAction {
        // Clicks are not taken while a name is typed (`0x4486fa`).
        guard editing == nil else { return .none }
        notice = ""
        if drag(x: x, y: y) { return .none }
        guard hitsControl(x: x, y: y), let row = row(atX: x, y: y) else { return .none }
        return choose(row: min(row, Self.rows))
    }

    private func choose(row: Int) -> MenuAction {
        if row == Self.rows { return .back }
        let slot = list.first + row
        switch mode {
        case .load:
            // An empty slot does not answer (`0x44925e`).
            if games[slot] != nil { return .custom("load:\(slot)") }
        case .save:
            // A click on a slot starts the text input for its name (`0x449154`): the name of a slot that holds a game is offered for editing, an empty slot's is blank ("<slot>_"). There is no default name.
            guard current != nil else { return .none }
            editing = slot
            entry = games[slot]?.title ?? ""
            hoveredSlot = slot
        }
        return .none
    }

    func game(slot: Int) -> SaveGame? { games.indices.contains(slot) ? games[slot] : nil }

    /// The text input (`0x4392e0`, `0x4390d0`): characters from 0x20 to 0xff except the underscore (the separator of "<slot>_<name>") are added while the whole "<slot>_<name>" is shorter than
    /// 128 characters and at most 180 pixels wide (`[0x505804]`, `[0x505800]`); backspace takes the last off. Return saves the game under the name and Escape gives it up, and either one closes
    /// the window (`0x448563`...`0x448570`). Without the input, Return is a click on the row under the pointer (`0x44864a`) and no other key answers, Escape neither (`0x448613`...`0x448641`).
    override func key(_ characters: String, code: UInt16) -> MenuAction {
        guard let slot = editing else {
            if code == 36 || code == 76, let row = hoveredRow { return choose(row: row) }
            return .none
        }
        switch code {
        case 53:
            editing = nil
            return .back
        case 36, 76:
            editing = nil
            // A save that fails leaves the window open.
            guard var game = current else { return .back }
            game.title = entry
            guard store.save(game, slot: slot) else { return .none }
            games = store.all()
            return .back
        case 51: if !entry.isEmpty { entry.removeLast() }
        default:
            guard let font = assets.font(0) else { return .none }
            for scalar in characters.unicodeScalars where scalar.value >= 0x20 && scalar.value <= 0xff && scalar.value != 0x7f && scalar != "_" {
                let candidate = "\(slot)_\(entry)" + String(scalar)
                if candidate.count < 128, Canvas.width(of: candidate, font: font) <= 180 { entry.append(Character(scalar)) }
            }
        }
        return .none
    }
}
