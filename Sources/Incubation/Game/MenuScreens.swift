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
                    painter.field(on: canvas, text: names[focused], x: x, y: y, width: width, style: style, font: 0, focused: true)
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

/// "Level Options" (`Leveloptions`): the list of maps ("Found Maps": ten rows, scroll arrows), the selected map's name, and the numbers: mercenary mode,
/// solitaire mode, equipment points, skill points, technical level, time limit and cooperative mode. Continue starts the game on the map; Infos shows the map's
/// information text from its briefing file.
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

    /// `0x44d740`, run when a map is chosen and after the mercenary and solitaire buttons: the chosen map's header is read and, for one human player outside the mail game, its equipment points (the first player's), technical level and
    /// skill points become the options (the level struct holds them: `LevelMap.equipmentPoints`, `techLevel`, `skillPoints`; `0x44d7d4`...`0x44d81b`).
    private func applyMapValues() {
        guard !options.map.isEmpty, let level = (try? assets.data.data(for: "Missions/\(options.map).lev")).flatMap({ try? LevelMap(data: $0) }) else { return }
        options.equipmentPoints = level.equipmentPoints[0]
        options.techLevel = level.techLevel
        options.skillPoints = level.skillPoints
    }

    private func title(of map: String) -> String { "\(map.dropFirst(1))  \(names.name(of: map))" }

    override func draw(on canvas: Canvas, now: Double) {
        background("plate_1", on: canvas)
        let texts = assets.textModule("a")
        let on = texts[130] ?? "ON", off = texts[131] ?? "OFF"
        let overrides: [Int: String] = [
            2: options.map.isEmpty ? texts[134] ?? "" : "\(texts[126] ?? "") \(title(of: options.map))",
            1000 + 14: options.mercenaryMode ? on : off, 1000 + 16: options.solitaireMode ? on : off, 1000 + 18: options.cooperative ? on : off,
            3000 + 12: String(options.equipmentPoints), 3000 + 13: String(options.skillPoints),
            3000 + 15: String(options.techLevel), 3000 + 17: options.timeLimit == 0 ? "-" : String(options.timeLimit),
        ]
        // The list rows are drawn here (the generic painter leaves them out), then the rest.
        // With mercenary mode off the skill points and the technical level are not offered: the handler of button 14 (`0x44f0e1`...) removes the fields 13 and 15 and the labels 4 and 7 (`0x43ab30`, `0x43c6e0`).
        let hidden: Set<Int> = options.mercenaryMode ? [] : [3000 + 13, 3000 + 15, 4000 + 4, 4000 + 7]
        painter.draw(screen: "Leveloptions", script: "a", texts: "a", on: canvas, overrides: overrides, hiding: hidden)
        for element in assets.script("a")["Leveloptions"] {
            guard case .listbox(let id, let font, _, let style, let x, let y, let width) = element else { continue }
            let index = offset + id
            let map = maps.indices.contains(index) ? maps[index] : nil
            painter.field(on: canvas, text: map.map(title(of:)) ?? "", x: x, y: y, width: width, style: style, font: font, selected: map == options.map)
        }
        drawArrow(on: canvas, sprite: 30, x: 320, y: 120)
        drawArrow(on: canvas, sprite: 32, x: 320, y: 155)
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
        if let id = field(in: "Leveloptions", script: "a", x: x, y: y), !(options.mercenaryMode == false && (id == 13 || id == 15)) {
            step(field: id)
            return .none
        }
        switch button(in: "Leveloptions", script: "a", x: x, y: y) {
        case 20: return .back
        case 21:
            if options.map.isEmpty { notice = assets.textModule("a")[134] ?? "No map selected"; return .none }
            return .ok
        case 22: showingInfo = !options.map.isEmpty
        case 14:
            options.mercenaryMode.toggle()
            // `0x44f12a`...: switching it on puts the equipment points on one of 1,000, 2,000 and 3,000; then `0x44d740` takes the map's values again (as it does after the solitaire button).
            if options.mercenaryMode { options.equipmentPoints = options.equipmentPoints < 1500 ? 1000 : (options.equipmentPoints < 2500 ? 2000 : 3000) }
            applyMapValues()
        case 16:
            options.solitaireMode.toggle()
            applyMapValues()
        case 18: options.cooperative.toggle()
        default: break
        }
        return .none
    }

    /// The click on a number field steps it round (`0x44ef0e`, `0x44efda`, `0x44f32a`, `0x44f3bf`): there is no typing. **Equipment points** with mercenary mode on go 1,000, 2,000, 3,000 and round (below 1,500 to 2,000, below 2,500 to 3,000,
    /// else 1,000), with it off up by 100 and from 3,000 back to 0; **skill points** up by 2 and from 12 to 0; the **technical level** up by 1 and from 4 to 0; the **time limit** up by 10 and from 40 to 0.
    private func step(field: Int) {
        switch field {
        case 12:
            if options.mercenaryMode { options.equipmentPoints = options.equipmentPoints < 1500 ? 2000 : (options.equipmentPoints < 2500 ? 3000 : 1000) }
            else { options.equipmentPoints = options.equipmentPoints >= 3000 ? 0 : options.equipmentPoints + 100 }
        case 13: options.skillPoints = options.skillPoints >= 12 ? 0 : options.skillPoints + 2
        case 15: options.techLevel = options.techLevel >= 4 ? 0 : options.techLevel + 1
        case 17: options.timeLimit = options.timeLimit >= 40 ? 0 : options.timeLimit + 10
        default: break
        }
    }

    override func key(_ characters: String, code: UInt16) -> MenuAction { code == 53 ? .back : .none }
}

// MARK: Credits

/// The credits (`Menu_a.lcl` `Credits` on `credits.bmp`): the names of `Txtmod_a` 161-248 and, after them, 249-330 (the wilderness missions), scrolling up the right
/// of the picture. The first character of a line is its kind: 0 the title, 1 a heading, 2 a name that ends a block, 4 a name that continues one.
@MainActor
final class CreditsScreen: MenuScreen {
    override var buttonScript: (screen: String, script: String)? { ("Credits", "a") }
    private var lines: [(kind: Character, text: String)] = []
    private let started: Double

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
        guard let body = assets.font(0), let heading = assets.font(1), let large = assets.font(2) else { return }
        var y = 470 - Int((now - started) * 30)
        for line in lines {
            let spacing: Int
            switch line.kind {
            case "0": spacing = 34
            case "1": spacing = 22
            case "2": spacing = 30
            default: spacing = 16
            }
            if y > -20 && y < 400 && !line.text.isEmpty {
                switch line.kind {
                case "0": canvas.draw(text: line.text, font: large, x: 420, y: y, align: .center, style: .bright)
                case "1": canvas.draw(text: line.text, font: heading, x: 420, y: y, align: .center, style: .amber)
                default: canvas.draw(text: line.text, font: body, x: 420, y: y, align: .center, style: .normal)
                }
            }
            y += spacing
        }
        painter.draw(screen: "Credits", script: "a", texts: "a", on: canvas)
    }

    /// Credits end when the last line has gone by.
    func isFinished(now: Double) -> Bool { now - started > 30 + Double(lines.count) * 1.0 }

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
