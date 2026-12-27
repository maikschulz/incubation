import Foundation
import IncubationKit

/// What a menu screen tells the flow after a click or a key.
enum MenuAction: Equatable {
    case none
    case back
    case ok
    case custom(String)
}

/// A window of the menu system: it draws itself from its GUI script and takes clicks and typed characters.
@MainActor
class MenuScreen {
    let assets: GameAssets
    let painter: ScreenPainter
    var notice = ""

    init(assets: GameAssets) {
        self.assets = assets
        painter = ScreenPainter(assets: assets)
    }

    func draw(on canvas: Canvas, now: Double) {}
    func click(x: Int, y: Int) -> MenuAction { .none }
    func key(_ characters: String, code: UInt16) -> MenuAction { .none }
    /// The mouse moved to (x, y); true when the pointer should be a hand there.
    func hover(x: Int, y: Int) -> Bool { false }

    /// The script whose buttons this window has (`Menu_<script>.lcl`, its screen name), and the ids it is not showing now.
    var buttonScript: (screen: String, script: String)? { nil }
    var hiddenButtons: Set<Int> { [] }

    /// The id of the button under (x, y), if the window shows one there.
    func buttonID(atX x: Int, y: Int) -> Int? {
        guard let (screen, script) = buttonScript else { return nil }
        return button(in: screen, script: script, x: x, y: y, skipping: hiddenButtons)
    }

    /// True when a click at (x, y) is on something that answers (a button, or for the main map a place): it clicks.
    func hitsControl(x: Int, y: Int) -> Bool { buttonID(atX: x, y: y) != nil }

    /// The sound of a click at (x, y): PlayGUIClickSound(1) = `click_2.wav` on a control.
    func clickSound(atX x: Int, y: Int) -> String? { hitsControl(x: x, y: y) ? "click_2" : nil }

    /// True while the left button is down.
    var pointerHeld = false

    func background(_ plate: String, on canvas: Canvas) {
        if let image = assets.image("Graphics/GUI/\(plate).bmp") { canvas.draw(image) } else { canvas.clear() }
    }

    /// The id of the script button under (x, y).
    func button(in screen: String, script: String, x: Int, y: Int, skipping: Set<Int> = []) -> Int? {
        for element in assets.script(script)[screen] {
            guard case .button(let id, _, _, _, let bx, let by, let width) = element, !skipping.contains(id) else { continue }
            let size = ScreenPainter.buttonSize(width: width)
            if x >= bx, x < bx + size.width, y >= by, y < by + size.height { return id }
        }
        return nil
    }

    /// The id of the script input field (`GUI_SetTextButton`) under (x, y).
    func field(in screen: String, script: String, x: Int, y: Int) -> Int? {
        for element in assets.script(script)[screen] {
            guard case .textButton(let id, _, _, _, let fx, let fy, let width) = element else { continue }
            if x >= fx, x < fx + width * ScreenPainter.fieldTile, y >= fy, y < fy + 28 { return id }
        }
        return nil
    }

    /// An up or down arrow (`buttons.LIB` sprite 30 / 32, the next one lit) at a place.
    func drawArrow(on canvas: Canvas, sprite: Int, x: Int, y: Int, lit: Bool = false) {
        guard let (library, palette) = assets.library("buttons"), sprite + 1 < library.sprites.count else { return }
        canvas.draw(library.sprites[sprite + (lit ? 1 : 0)], palette: palette, x: x, y: y)
    }

    /// A `GUI_SetIcon` of the window's script: the `buttons.LIB` sprite, or the next one while the pointer is over it (gadget kind 4, `0x43a223`).
    func drawIcon(on canvas: Canvas, sprite: Int, x: Int, y: Int) {
        guard let (library, _) = assets.library("buttons"), sprite + 1 < library.sprites.count else { return }
        drawArrow(on: canvas, sprite: sprite, x: x, y: y, lit: ScreenPainter.isUnderPointer(x: x, y: y, width: library.sprites[sprite].width, height: library.sprites[sprite].height))
    }

    func arrowHit(_ x: Int, _ y: Int, at point: (Int, Int)) -> Bool {
        guard let (library, _) = assets.library("buttons") else { return false }
        let s = library.sprites[30]
        return x >= point.0 && x < point.0 + s.width && y >= point.1 && y < point.1 + s.height
    }

    func drawNotice(on canvas: Canvas, y: Int = 452) {
        if !notice.isEmpty, let font = assets.font(0) { canvas.draw(text: notice, font: font, x: 320, y: y, align: .center, style: .amber) }
    }

    /// Applies a typed key to a text, within `limit` characters: printable characters are added, backspace takes one off.
    static func edit(_ text: inout String, characters: String, code: UInt16, limit: Int, digitsOnly: Bool = false) {
        if code == 51 { if !text.isEmpty { text.removeLast() }; return }
        for c in characters where c.isASCII && !c.isNewline && c.asciiValue.map({ $0 >= 32 && $0 < 127 }) == true {
            if digitsOnly && !c.isNumber { continue }
            if text.count < limit { text.append(c) }
        }
    }
}

// MARK: Campaign

/// "Campaign Menu" (`Menu_a.lcl` `Campaign`): the two campaigns, Human City and Scay'Ger City, and back; they start at `_C_100` and `_C_140` (the dispatch at
/// 0x44e6f9). *A deviation:* the executable goes straight to `_C_100` unless a flag (0x509a40, set at start-up from a file test) is set, and the window's
/// texts (300-304 of `Txtmod_a`) are commented out in this install (the numbers are the credits' now), so the strings come from the commented lines; the
/// window is offered because the wilderness campaign is installed.
@MainActor
final class CampaignScreen: MenuScreen {
    override var buttonScript: (screen: String, script: String)? { ("Campaign", "a") }
    override var hiddenButtons: Set<Int> { [1] }
    override func draw(on canvas: Canvas, now: Double) {
        background("plate_1", on: canvas)
        painter.draw(screen: "Campaign", script: "a", texts: "a", on: canvas,
                     overrides: [0: "Campaign Menu", 1000: "Back", 1010: "Human City", 1011: "Scay'Ger City"], hiding: [1])
    }

    override func click(x: Int, y: Int) -> MenuAction {
        switch button(in: "Campaign", script: "a", x: x, y: y, skipping: [1]) {
        case 0: .back
        case 10: .custom("_C_100")
        case 11: .custom("_C_140")
        default: .none
        }
    }
}

// MARK: Instant action: players

/// "Instant Action" (`ArenaMode`): the four player slots with a name each and an on/off button. *Only the first player is played here:* hot-seat and
/// network players are not built, so the other slots stay off. Play by mail (the second block) is left out for the same reason.
@MainActor
final class ArenaScreen: MenuScreen {
    override var buttonScript: (screen: String, script: String)? { ("ArenaMode", "a") }
    override var hiddenButtons: Set<Int> { [8, 9] }
    var names = ["No Name", "No Name", "No Name", "No Name"]
    private var focused: Int? = 0

    override func draw(on canvas: Canvas, now: Double) {
        background("plate_1", on: canvas)
        let texts = assets.textModule("a")
        var overrides: [Int: String] = [5: "", 6: ""]
        for i in 0..<4 {
            overrides[3000 + i] = names[i]
            overrides[1000 + 4 + i] = i == 0 ? texts[153] ?? "ON" : texts[154] ?? "OFF"
        }
        painter.draw(screen: "ArenaMode", script: "a", texts: "a", on: canvas, overrides: overrides, hiding: [8])
        // The focused field shows a caret.
        if let focused, let font = assets.font(0) {
            for element in assets.script("a")["ArenaMode"] {
                if case .textButton(let id, _, _, let style, let x, let y, let width) = element, id == focused {
                    painter.field(on: canvas, text: names[focused] + "_", x: x, y: y, width: width, style: style, font: 0)
                    _ = font
                }
            }
        }
        drawNotice(on: canvas, y: 400)
    }

    override func click(x: Int, y: Int) -> MenuAction {
        notice = ""
        if let id = field(in: "ArenaMode", script: "a", x: x, y: y) { focused = id; return .none }
        switch button(in: "ArenaMode", script: "a", x: x, y: y, skipping: [8, 9]) {
        case 10: return .back
        case 11: return .ok
        case 4: return .none          // player 1 is always on
        case 5, 6, 7: notice = "Only one player can play in this version."
        default: break
        }
        return .none
    }

    override func key(_ characters: String, code: UInt16) -> MenuAction {
        guard let focused else { return .none }
        if code == 36 { return .ok }
        if code == 53 { return .back }
        Self.edit(&names[focused], characters: characters, code: code, limit: 29)
        return .none
    }
}

// MARK: Instant action: level options

/// "Level Options" (`Leveloptions`): the list of maps ("Found Maps": ten rows, scroll arrows) and the selected map's name. Continue starts the game on the map; Infos shows the map's
/// information text from its briefing file.
///
/// The script also has the game's numbers and switches (mercenary and solitaire mode, equipment and skill points, technical level, time limit, cooperative mode), but with **one human player**
/// outside a network game the executable hides all of them and their labels (`0x44d98d`...`0x44da2d`, `0x44db74`, run as the window is built and after a choice): the map's values are what is
/// played. This project has one human player, so they are never shown.
@MainActor
final class LevelOptionsScreen: MenuScreen {
    override var buttonScript: (screen: String, script: String)? { ("Leveloptions", "a") }
    var options: InstantAction
    private let maps: [String]
    private let names: MissionNames
    private var offset = 0
    private var showingInfo = false

    init(assets: GameAssets, options: InstantAction) {
        self.options = options
        maps = assets.data.instantActionMaps()
        names = assets.data.loadMissionNames()
        super.init(assets: assets)
        if let index = maps.firstIndex(of: options.map) { offset = max(0, min(index, maps.count - 10)) }
    }

    /// `0x44d740`, run when a map is chosen: the chosen map's header is read and, for one human player outside a network game, its equipment points (the first player's), technical level and
    /// skill points become the options (the level struct holds them: `LevelMap.equipmentPoints`, `techLevel`, `skillPoints`; `0x44d7d4`...`0x44d81b`).
    private func applyMapValues() {
        guard !options.map.isEmpty, let level = (try? assets.data.data(for: "Missions/\(options.map).lev")).flatMap({ try? LevelMap(data: $0) }) else { return }
        options.equipmentPoints = level.equipmentPoints[0]
        options.techLevel = level.techLevel
        options.skillPoints = level.skillPoints
    }

    /// The options' buttons (mercenary, solitaire, cooperative), number fields and labels (`0x43aaf0`, `0x43c720`).
    override var hiddenButtons: Set<Int> { [14, 16, 18] }
    private static let hiddenFields: Set<Int> = [3000 + 12, 3000 + 13, 3000 + 15, 3000 + 17]
    private static let hiddenLabels: Set<Int> = Set((3...9).map { 4000 + $0 })

    private func title(of map: String) -> String { "\(map.dropFirst(1))  \(names.name(of: map))" }

    override func draw(on canvas: Canvas, now: Double) {
        background("plate_1", on: canvas)
        let texts = assets.textModule("a")
        let overrides = [2: options.map.isEmpty ? texts[134] ?? "" : "\(texts[126] ?? "") \(title(of: options.map))"]
        // The list rows are drawn here (the generic painter leaves them out), then the rest.
        painter.draw(screen: "Leveloptions", script: "a", texts: "a", on: canvas, overrides: overrides, hiding: hiddenButtons.union(Self.hiddenFields).union(Self.hiddenLabels))
        for element in assets.script("a")["Leveloptions"] {
            guard case .listbox(let id, let font, _, let style, let x, let y, let width) = element else { continue }
            let index = offset + id
            let map = maps.indices.contains(index) ? maps[index] : nil
            painter.field(on: canvas, text: map.map(title(of:)) ?? "", x: x, y: y, width: width, style: style, font: font, isRow: true)
        }
        drawIcon(on: canvas, sprite: 30, x: 320, y: 120)
        drawIcon(on: canvas, sprite: 32, x: 320, y: 155)
        if showingInfo { drawInfo(on: canvas) }
        drawNotice(on: canvas, y: 420)
    }

    private func drawInfo(on canvas: Canvas) {
        canvas.fill(x: 60, y: 110, width: 256, height: 240, RGBA8(r: 6, g: 14, b: 9))
        guard let briefing = try? assets.data.loadBriefing(forMission: options.map), let body = assets.font(0), let heading = assets.font(1) else { return }
        var y = 116
        for line in briefing.short where !line.text.isEmpty {
            y += canvas.draw(paragraph: line.text, font: line.isHeading ? heading : body, x: 66, y: y, width: 244, lineHeight: 14, style: line.isHeading ? .amber : .normal) + 2
        }
    }

    override func click(x: Int, y: Int) -> MenuAction {
        notice = ""
        if showingInfo { showingInfo = false; return .none }
        if arrowHit(x, y, at: (320, 120)) { offset = max(0, offset - 1); return .none }
        if arrowHit(x, y, at: (320, 155)) { offset = min(max(0, maps.count - 10), offset + 1); return .none }
        for element in assets.script("a")["Leveloptions"] {
            if case .listbox(let id, _, _, _, let lx, let ly, let width) = element, x >= lx, x < lx + width * ScreenPainter.fieldTile, y >= ly, y < ly + 22,
               maps.indices.contains(offset + id) {
                options.map = maps[offset + id]
                applyMapValues()
                return .none
            }
        }
        switch button(in: "Leveloptions", script: "a", x: x, y: y, skipping: hiddenButtons) {
        case 20: return .back
        case 21:
            if options.map.isEmpty { notice = assets.textModule("a")[134] ?? "No map selected"; return .none }
            return .ok
        case 22: showingInfo = !options.map.isEmpty
        default: break
        }
        return .none
    }

    override func key(_ characters: String, code: UInt16) -> MenuAction { code == 53 ? .back : .none }
}

// MARK: Credits

/// The credits (`Menu_a.lcl` `Credits` on `credits.bmp`): the lines of `Txtmod_a` 161 to 338 (339 is "END"), those of the wilderness missions among them, scrolling up
/// the right of the picture. The draw (`0x44bd90`) runs 20 times a second (`0x44bdb0`) and moves them up a pixel (`[0x50fe1c]`, from 410), clipped to the 640 x 400
/// above the buttons (`0x447b20`). Nothing ends the scroll or starts it again: the screen stays until a button is pressed.
///
/// The first character of a line is its kind: 0 a title (font 1, white, underlined twice), 1 a heading (font 1, grey, underlined), 2 and 4 names (font 0, white),
/// 3 nothing. A line ends at x = 600 on its baseline; the next one is 30 pixels down after a line of kind 2, 15 after any other.
@MainActor
final class CreditsScreen: MenuScreen {
    override var buttonScript: (screen: String, script: String)? { ("Credits", "a") }
    private var lines: [(kind: Character, text: String)] = []
    private let started: Double
    static let drawsPerSecond = 20.0
    /// The executable's text colours as 16-bit pairs (letter, edge): 0xffff on 0x632c and 0x94b2 on 0x3186.
    private static let white = TextStyle(main: RGBA8(r: 255, g: 255, b: 255), edge: RGBA8(r: 99, g: 101, b: 99))
    private static let grey = TextStyle(main: RGBA8(r: 148, g: 150, b: 148), edge: RGBA8(r: 49, g: 49, b: 49))

    init(assets: GameAssets, now: Double) {
        started = now
        super.init(assets: assets)
        let texts = assets.textModule("a")
        for id in 161...338 {
            guard let raw = texts[id], let kind = raw.first else { continue }
            lines.append((kind, String(raw.dropFirst())))
        }
    }

    override func draw(on canvas: Canvas, now: Double) {
        if let image = assets.image("Graphics/Credits.bmp") { canvas.draw(image) } else { canvas.clear() }
        guard let body = assets.font(0), let heading = assets.font(1) else { return }
        var baseline = 410 - Int(max(now - started, 0) * Self.drawsPerSecond)
        for line in lines {
            if baseline > -20, baseline < 420, line.kind != "3" {
                let font = line.kind == "0" || line.kind == "1" ? heading : body
                // `draw(text:)` puts the baseline 10 below its y.
                let width = canvas.draw(text: line.text, font: font, x: 600, y: baseline - 10, align: .right, style: line.kind == "1" ? Self.grey : Self.white, clipBottom: 400)
                let rules: [(Int, RGBA8)] = line.kind == "0" ? [(1, Self.grey.main), (3, Self.grey.main)] : line.kind == "1" ? [(1, Self.white.edge)] : []
                for (below, color) in rules where (0..<400).contains(baseline + below) { canvas.fill(x: 600 - width, y: baseline + below, width: width, height: 1, color) }
            }
            baseline += line.kind == "2" ? 30 : 15
        }
        painter.draw(screen: "Credits", script: "a", texts: "a", on: canvas)
    }

    override func click(x: Int, y: Int) -> MenuAction {
        switch button(in: "Credits", script: "a", x: x, y: y) {
        case 1: .back
        case 0: .custom("exit")
        default: .none
        }
    }
}

// MARK: Slide show

/// The slide show (`Menu_b.lcl` `SlideShow`): a full-screen picture and a "Continue" button. The executable pairs `ship.bmp` with the sound `extro.wav` in
/// a window of that script (0x457454-0x457529), which is what follows the closing cut-scene; those are the pictures shown here.
@MainActor
final class SlideShowScreen: MenuScreen {
    override var buttonScript: (screen: String, script: String)? { ("SlideShow", "b") }
    private let pictures: [String]
    private var index = 0

    init(assets: GameAssets, pictures: [String] = ["Graphics/Ship.bmp"]) {
        self.pictures = pictures
        super.init(assets: assets)
    }

    override func draw(on canvas: Canvas, now: Double) {
        if let image = assets.image(pictures[index]) { canvas.draw(image) } else { canvas.clear() }
        painter.draw(screen: "SlideShow", script: "b", texts: "b", on: canvas)
    }

    override func click(x: Int, y: Int) -> MenuAction {
        guard button(in: "SlideShow", script: "b", x: x, y: y) == 0 else { return .none }
        index += 1
        return index >= pictures.count ? .ok : .none
    }

    override func key(_ characters: String, code: UInt16) -> MenuAction { click(x: 460, y: 440) }
}
