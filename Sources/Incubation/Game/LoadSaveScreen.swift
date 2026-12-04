import Foundation
import IncubationKit

/// The load and save windows (`Txtmod_f`: "Load" 10, "Save" 11, "-- Empty --" 1, "Exit" 0): ten slots on `plate_3.bmp`, each showing what is saved in it.
/// The layout is mine (the executable draws it from `loadsave.LIB`, which has not been read).
@MainActor
final class LoadSaveScreen: MenuScreen {
    enum Mode { case load, save }
    let mode: Mode
    private let store: SaveStore
    private var games: [SaveGame?]
    private let current: SaveGame?

    /// `current` is what a save writes (nil when there is nothing to save, as in a main menu).
    init(assets: GameAssets, mode: Mode, store: SaveStore, current: SaveGame?) {
        self.mode = mode
        self.store = store
        self.current = current
        games = store.all()
        super.init(assets: assets)
    }

    private static let rowHeight = 28
    private static let top = 64

    override func draw(on canvas: Canvas, now: Double) {
        background("plate_3", on: canvas)
        let texts = assets.textModule("f")
        if let large = assets.font(2) { canvas.draw(text: texts[mode == .load ? 10 : 11] ?? "", font: large, x: 320, y: 26, align: .center, style: .bright) }
        for slot in 0..<SaveStore.slots {
            let y = Self.top + slot * Self.rowHeight
            var label = texts[1] ?? "-- Empty --"
            if let game = games[slot] {
                let formatter = DateFormatter()
                formatter.dateFormat = "yyyy-MM-dd HH:mm"
                label = "\(game.title)   \(formatter.string(from: game.savedAt))"
            }
            painter.field(on: canvas, text: label, x: 80, y: y, width: 15, height: 24, font: 0, selected: games[slot] != nil)
        }
        painter.button(on: canvas, text: texts[0] ?? "Exit", x: 232, y: 402, width: 6, hovered: ScreenPainter.hoveredButton == 0)
        drawNotice(on: canvas, y: 384)
    }

    override func click(x: Int, y: Int) -> MenuAction {
        notice = ""
        let size = ScreenPainter.buttonSize(width: 6)
        if x >= 232, x < 232 + size.width, y >= 402, y < 402 + size.height { return .back }
        guard x >= 80, x < 80 + 15 * ScreenPainter.fieldTile, y >= Self.top else { return .none }
        let slot = (y - Self.top) / Self.rowHeight
        guard slot < SaveStore.slots else { return .none }
        switch mode {
        case .load:
            if let game = games[slot] { _ = game; return .custom("load:\(slot)") }
            notice = assets.textModule("f")[1] ?? ""
        case .save:
            guard let current else { notice = "Nothing to save here."; return .none }
            if store.save(current, slot: slot) { games = store.all(); notice = "Saved." } else { notice = "The game could not be saved." }
        }
        return .none
    }

    func game(slot: Int) -> SaveGame? { games.indices.contains(slot) ? games[slot] : nil }
    override func buttonID(atX x: Int, y: Int) -> Int? {
        let size = ScreenPainter.buttonSize(width: 6)
        return x >= 232 && x < 232 + size.width && y >= 402 && y < 402 + size.height ? 0 : nil
    }

    override func key(_ characters: String, code: UInt16) -> MenuAction { code == 53 ? .back : .none }
}
