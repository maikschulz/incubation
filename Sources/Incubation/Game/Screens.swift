import IncubationKit

/// The game's screens, drawn from its own resource scripts (`DATA/GUI/Menu_*.lcl`) and pictures.
@MainActor
struct ScreenPainter {
    let assets: GameAssets
    /// The button under the mouse (by its script id): drawn with its light on and its text bright, as in a real screenshot. The flow keeps it current.
    static var hoveredButton: Int?
    /// Where the pointer is, for the gadgets that light under it.
    static var pointer: (x: Int, y: Int)?

    /// The standard menu button (`Libs/buttons.LIB`), as the executable draws a gadget of that kind (0x43a030): the left cap (sprite 0), `width - 2`
    /// middle tiles (sprite 2) and the right cap (sprite 1); the pressed button uses sprites 3, 5 and 4. The caps are 27 and 18 pixels wide and the
    /// tile 31, so a button `width` units wide is 27 + 31 * (width - 2) + 18 pixels: six units give 169, the three buttons of the briefing
    /// (x = 60, 232, 408) fit side by side.
    static func buttonSize(width: Int) -> (width: Int, height: Int) { (27 + 31 * max(width - 2, 0) + 18, 31) }

    /// One tile of an input field or list row is 32 pixels wide (the layouts of the scripts add up that way: the map list at x = 60 with eight tiles ends
    /// at 316, where its scroll icons stand at x = 320).
    static let fieldTile = 32

    func button(on canvas: Canvas, text: String, x: Int, y: Int, width: Int, pressed: Bool = false, font: Int = 0, hovered: Bool = false) {
        guard let (library, palette) = assets.library("buttons") else { return }
        let base = pressed || hovered ? 3 : 0
        var cursor = x
        canvas.draw(library.sprites[base], palette: palette, x: cursor, y: y); cursor += library.sprites[base].width
        for _ in 0..<max(width - 2, 0) {
            canvas.draw(library.sprites[base + 2], palette: palette, x: cursor, y: y); cursor += library.sprites[base + 2].width
        }
        canvas.draw(library.sprites[base + 1], palette: palette, x: cursor, y: y)
        if let face = assets.font(font) {
            let total = Self.buttonSize(width: width).width
            canvas.draw(text: text, font: face, x: x + 27 + (total - 45) / 2 + (pressed ? 1 : 0), y: y + 10 + (pressed ? 1 : 0), align: .center, style: hovered || pressed ? .bright : .normal)
        }
    }

    /// True when the pointer is in the rectangle: the executable draws the gadget under it lit (`[0x509a30]`, set by the hit test `0x43a650` at `0x43a8e6`).
    static func isUnderPointer(x: Int, y: Int, width: Int, height: Int) -> Bool {
        guard let pointer else { return false }
        return pointer.x >= x && pointer.x < x + width && pointer.y >= y && pointer.y < y + height
    }

    /// An input field (`GUI_SetTextButton`, style 6) or, with `isRow`, a row of a list (`GUI_SetListbox`, style 12 for the first row, 18 for the middle ones, 24 for the last): `width` tiles of `buttons.LIB`, 32 pixels each. A style
    /// is six sprites, in the order of a button's (left cap, right cap, middle tile: `style`, `+1`, `+2`), then the same three lit (`+3`...`+5`, the lighter green). Both are the same gadget (kind 3, drawn at `0x43a2ab`), lit while the
    /// pointer is over it; nothing else marks a chosen row. A field's text is centred on `x + width / 2 + 3` with its baseline 22 below the top (`0x43cff0`); a row's starts 5 in, its baseline 16 below (`0x43d190`). The canvas's y is 10 above the baseline.
    func field(on canvas: Canvas, text: String, x: Int, y: Int, width: Int, style: Int = 6, font: Int = 0, isRow: Bool = false) {
        guard let (library, palette) = assets.library("buttons"), library.sprites.indices.contains(style + 5) else { return }
        let tiles = max(width, 1)
        let base = style + (Self.isUnderPointer(x: x, y: y, width: tiles * Self.fieldTile, height: library.sprites[style].height) ? 3 : 0)
        for tile in 0..<tiles {
            let sprite = library.sprites[base + (tile == 0 ? 0 : (tile == tiles - 1 ? 1 : 2))]
            canvas.draw(sprite, palette: palette, x: x + tile * Self.fieldTile, y: y)
        }
        guard let face = assets.font(font) else { return }
        if isRow { canvas.draw(text: text, font: face, x: x + 5, y: y + 6, style: .field) }
        else { canvas.draw(text: text, font: face, x: x + tiles * Self.fieldTile / 2 + 3, y: y + 12, align: .center, style: .field) }
    }

    /// Draws the elements of a GUI script screen: texts, buttons and icons. `texts` is the screen's text module; `overrides` replaces the
    /// text of a text id (the screens fill in their own numbers and names), `pressed` lists the button ids held down.
    func draw(screen name: String, script letter: String, texts module: String? = nil, on canvas: Canvas, overrides: [Int: String] = [:], pressed: Set<Int> = [], hiding: Set<Int> = []) {
        let script = assets.script(letter), texts = assets.textModule(module ?? letter)
        for element in script[name] {
            switch element {
            case .text(let id, let font, let text, let x, let y, _, _, let format):
                if hiding.contains(4000 + id) { continue }
                guard let face = assets.font(font) else { continue }
                let string = overrides[id] ?? texts[text] ?? ""
                // The big title font puts the top of its capitals 17 pixels above the script's y (measured on every screen's title: 9 pixels from the top for y = 26).
                // The glyph blit puts a sprite's hotspot at the y it is given (`0x4399c0`: `y` less the sprite's hotspot offset), so a script's y is the baseline here, 10 above where `draw(text:)` puts it for a plain y (the version line of the
                // main menu, font 3, stood 10 too low); the big title font was measured at 13 above (the main menu's and the main map's titles one more below the others: the user's screenshots).
                let lift = font == 2 ? ((name == "MainMenu" && letter == "a") || (name == "MainMap" && letter == "b") ? 12 : 13) : 10
                canvas.draw(text: string, font: face, x: x, y: y - lift, align: format == 1 ? .center : (format == 2 ? .right : .left), style: font == 2 ? .bright : .normal)
            case .button(let id, let font, let text, _, let x, let y, let width):
                if hiding.contains(id) { continue }
                button(on: canvas, text: overrides[1000 + id] ?? texts[text] ?? "", x: x, y: y, width: width, pressed: pressed.contains(id), font: font, hovered: Self.hoveredButton == id)
            case .textOnly(let id, let font, let text, let x, let y, _, _):
                guard let face = assets.font(font) else { continue }
                canvas.draw(text: overrides[2000 + id] ?? texts[text] ?? "", font: face, x: x, y: y)
            case .textButton(let id, let font, let text, let style, let x, let y, let width):
                if hiding.contains(3000 + id) { continue }
                field(on: canvas, text: overrides[3000 + id] ?? texts[text] ?? "", x: x, y: y, width: width, style: style, font: font)
            case .listbox, .icon, .window: break
            }
        }
    }

    // MARK: Screens

    /// The title picture with the `GameIntro` screen of `Menu_a.lcl` on it: `GUI_SetTextOnly2 (0, font 1, text 5, x 290, y 420, width 60, height 30)`, the text "Start Game" of `Txtmod_a` from the box's left edge, in white (a screenshot of the real title: it starts at x = 290 and is 68 wide).
    func title(on canvas: Canvas) {
        if let image = assets.image("Graphics/Title.bmp") { canvas.draw(image) } else { canvas.clear() }
        if let face = assets.font(1), let text = assets.textModule("a")[5] {
            canvas.draw(text: text, font: face, x: 290, y: 420 + 3, style: .bright)
        }
    }

    enum BriefingPage { case full, short, tips }

    /// The briefing of a mission (`Menu_b.lcl` "Briefing" gives the title and the buttons; the positions of the pictures are in the briefing file), laid out after a
    /// screenshot of the real one: the text starts at x = 82 under the title, about 12 pixels to a line (a blank line is a line too), headings bold white, and the level
    /// itself is dimly there behind it (`backdrop`, see `BriefingBackdrop`). Each picture has its caption centred below it.
    /// How many words the text of a briefing page has (the typing of `briefing(words:)` ends when all of them are shown).
    func briefingWordCount(mission: String, page: BriefingPage) -> Int {
        guard let briefing = try? assets.data.loadBriefing(forMission: mission) else { return 0 }
        let lines = switch page { case .full: briefing.full; case .short: briefing.short; case .tips: briefing.tips }
        return lines.reduce(0) { $0 + $1.text.split(separator: " ").count }
    }

    /// `words`: the text is *typed*: the briefing window of the executable (`0x43eab0` with its typing flag, `0x456d96`) shows one more word each draw, 30 draws a second at most (`0x47f2e0(10, 30)` in the loop `0x454d12`; the
    /// text box's word limit `[0x50b4c8]` starts at 1 and counts up once a draw, `0x43f0c8`) with `textbeep.wav` for each new word (`0x43e3b8`). nil shows it all.
    func briefing(on canvas: Canvas, mission: String, page: BriefingPage = .full, pressed: Set<Int> = [], backdrop: [UInt8]? = nil, words: Int? = nil) {
        if let image = assets.image("Graphics/GUI/plate_3.bmp") { canvas.draw(image) } else { canvas.clear() }
        if let backdrop { canvas.draw(bgra: backdrop, width: BriefingBackdrop.width, height: BriefingBackdrop.height, x: BriefingBackdrop.x, y: BriefingBackdrop.y) }
        let texts = assets.textModule("b")
        guard let briefing = try? assets.data.loadBriefing(forMission: mission), let body = assets.font(0), let heading = assets.font(1) else { return }
        let elements = assets.script("b")["Briefing"]
        for element in elements {
            switch element {
            case .text(_, let font, let text, let x, let y, _, _, let format):
                if let face = assets.font(font) {
                    canvas.draw(text: texts[text] ?? "", font: face, x: x, y: font == 2 ? y - 13 : y, align: format == 1 ? .center : .left, style: .bright)
                }
            case .button(let id, let font, let text, _, let x, let y, let width):
                // The two buttons at the same place are the pages to switch to: show the one that leads away from this page.
                if id == 2 && page == .tips || id == 3 && page != .tips { continue }
                button(on: canvas, text: texts[text] ?? "", x: x, y: y, width: width, pressed: pressed.contains(id), font: font, hovered: Self.hoveredButton == id)
            default: break
            }
        }
        let lines = switch page { case .full: briefing.full; case .short: briefing.short; case .tips: briefing.tips }
        let pictures = briefing.pictures.filter { $0.isTip == (page == .tips) }
        // The text box is the executable's message window (`0x43eab0(buffer, 84, 77, width, 276, ...)`: the mission page `0x456de0` with the width 280, the tips page `0x456d96` with 230, chosen by `[0x510bac]` 0 and 1), and the word wrap
        // breaks a line when its width and the next word's pass the window's width less 8 (`0x43db72`, `0x43dcae`): 272 pixels on the mission page and 222 on the tips page, where the big picture stands at x = 310 (84 + 222 ends just before it).
        let textWidth = page == .tips ? 222 : 272
        // Vertical spacing, measured the same way: a line is 12.3 pixels, a heading 13.5; any run of blank lines is one blank line, 10 pixels when it comes between
        // text and a heading and a full line otherwise (headings are two lines above their text, 22 pixels between a text and the next heading).
        var y = 77.0
        let lineHeight = 12.3
        var previous: Briefing.Line?
        var pendingBlank = false
        var wordsLeft = words ?? Int.max
        for line in lines {
            if line.text.isEmpty { pendingBlank = true; continue }
            if wordsLeft <= 0 { break }
            if pendingBlank, let previous { y += previous.isHeading || !line.isHeading ? lineHeight : 10 }
            pendingBlank = false
            // The window ends at its height: the draw loop (`0x43e1fb`) stops when the line's top plus its height reaches the window's top plus its height, 77 + 276 (`0x43eab0`'s fifth number), so the last line of a long
            // briefing is cut (`_C_110`: "Harvey is killed during action." is not shown in the real game).
            if y + lineHeight >= 77 + 276 { break }
            let face = line.isHeading ? heading : body
            // `{#n}` colours (`0x43e445`): 0 white, 1 grey, 2 red; the heading's bold is the font's, not a colour.
            let style: TextStyle = line.colour == 1 ? .normal : line.colour == 2 ? .alarm : .bright
            var shown = line.text
            if wordsLeft != Int.max {
                let parts = line.text.split(separator: " ", omittingEmptySubsequences: false)
                let used = parts.filter { !$0.isEmpty }.count
                if used > wordsLeft {
                    var kept = 0, cut = parts.endIndex
                    for (index, part) in parts.enumerated() where !part.isEmpty { kept += 1; if kept == wordsLeft { cut = index + 1; break } }
                    shown = parts[..<cut].joined(separator: " ")
                }
                wordsLeft -= min(used, wordsLeft)
            }
            let height = canvas.draw(paragraph: shown, font: face, x: 82, y: Int(y.rounded()), width: textWidth, lineHeight: Int(lineHeight.rounded()), style: style)
            y += line.isHeading ? 13.5 : max(Double(height), lineHeight)
            previous = line
        }
        for picture in pictures {
            let path = ["Graphics/Briefing/\(picture.name).bmp", "Graphics/Briefing/\(picture.name).BMP"].first { assets.image($0) != nil }
            var bottom = picture.y, centre = picture.x + 75
            if let path, let image = assets.image(path) {
                canvas.draw(image, x: picture.x, y: picture.y); bottom += image.height; centre = picture.x + image.width / 2
                // A thin dim frame two pixels outside the picture.
                let frame = RGBA8(r: 44, g: 50, b: 46), x0 = picture.x - 2, y0 = picture.y - 2, w = image.width + 4, h = image.height + 4
                canvas.fill(x: x0, y: y0, width: w, height: 1, frame); canvas.fill(x: x0, y: y0 + h - 1, width: w, height: 1, frame)
                canvas.fill(x: x0, y: y0, width: 1, height: h, frame); canvas.fill(x: x0 + w - 1, y: y0, width: 1, height: h, frame)
            }
            // A caption is one line, centred on the picture (`0x456b9a`...`0x456bf2`: `0x439610` adds the glyph widths of the text and, with its alignment argument 1, starts half of that to the left of the picture's centre; it never breaks a line).
            // A long caption is simply wider than its picture ("Corporal Bratt must survive the mission.").
            canvas.draw(text: picture.caption, font: body, x: centre, y: bottom + 5, align: .center, style: .normal)
        }
    }

    /// The wait screen shown while a mission loads (`Txtmod_h` 0: "Please wait, loading battle system...").
    func loading(on canvas: Canvas) {
        if let image = assets.image("Graphics/MsgScr.bmp") { canvas.draw(image) } else { canvas.clear() }
        guard let font = assets.font(1) else { return }
        canvas.draw(text: assets.textModule("h")[0] ?? "Please wait...", font: font, x: 320, y: 400, align: .center, style: .bright)
    }

    /// What the report of an instant-action game says besides the numbers.
    struct InstantReport {
        var playerName: String, map: String, turns: Int
    }

    /// The report at the end of a mission (`Menu_c.lcl`, texts of `Txtmod_d`; `0x45de20`). The verdict is the script's (`0x45ea60`: texts 15, 16, 17 for a success, an
    /// outstanding and a glorious one, 14 for a defeat). **Campaign** (game type 1): the verdict at the top, the equipment points and commendations with
    /// what this mission added, two blocks ("In Mission", "In Campaign", `0x45e690` at (85, 195) and (85, 260)) and the best units (`0x45eb90` at (320, 320)). A block is the
    /// ruled panel `AddOns2.lib` 10 left of and 20 above its place, the title and "Result" on the upper row, "Kills" and "Losses" with their counts on the lower one. The
    /// executable's text positions are baselines: the canvas's y is 10 less. The buttons are the main menu, load game, and "Continue" after a victory or "Try again" after a defeat.
    /// **Instant action** (`0x45deb1`): the player's name, one block titled with the verdict, then on one row the turns, the best units' heading and the map's name, and
    /// only the button to the main menu (`0x45dd96` switches "Continue" and "Try again" off; "Load game" stays off).
    func missionEnd(on canvas: Canvas, won: Bool, report: MissionReport? = nil, record: CampaignRecord = CampaignRecord(), points: Int = 0, instant: InstantReport? = nil, pressed: Set<Int> = []) {
        if let image = assets.image("Graphics/GUI/plate_2.bmp") { canvas.draw(image) } else { canvas.clear() }
        draw(screen: "MainMenu", script: "c", texts: "d", on: canvas, pressed: pressed, hiding: Self.hiddenReportButtons(won: won, instant: instant != nil))
        let texts = assets.textModule("d")
        guard let small = assets.font(0), let heading = assets.font(1), let large = assets.font(2) else { return }
        // The executable's RGB565 text and edge colours.
        func ink(_ main: RGBA8, _ edge: RGBA8) -> TextStyle { TextStyle(main: main, edge: edge) }
        let white = RGBA8(r: 255, g: 255, b: 255), grey = RGBA8(r: 99, g: 101, b: 99)
        let value = ink(white, grey), label = ink(RGBA8(r: 206, g: 203, b: 206), grey)
        let verdict = texts[report.map { $0.bonus < 0 ? 14 : 14 + min(max($0.bonus / 100, 1), 3) } ?? (won ? 15 : 14)] ?? ""
        func doubleLine(_ y: Int, _ upper: RGBA8, _ lower: RGBA8) {
            canvas.fill(x: 80, y: y, width: 479, height: 1, upper)
            canvas.fill(x: 80, y: y + 1, width: 479, height: 1, lower)
        }
        func block(_ y: Int, title: String, kills: Int, losses: Int, result: Int) {
            let x = 85
            if let (panel, palette) = assets.library("addons2"), let sprite = panel.sprites.first {
                canvas.draw(sprite, palette: palette, x: x - 10, y: y - 20)
            }
            canvas.draw(text: title, font: small, x: x, y: y - 10, style: value)
            canvas.draw(text: texts[23] ?? "", font: small, x: x + 320, y: y - 10, style: ink(RGBA8(r: 255, g: 251, b: 255), RGBA8(r: 132, g: 130, b: 132)))
            canvas.draw(text: String(result), font: heading, x: x + 470, y: y - 10, align: .right, style: value)
            canvas.draw(text: texts[20] ?? "", font: small, x: x, y: y + 10, style: ink(RGBA8(r: 41, g: 255, b: 0), RGBA8(r: 24, g: 130, b: 24)))
            canvas.draw(text: String(kills), font: small, x: x + 150, y: y + 10, align: .right, style: value)
            canvas.draw(text: texts[21] ?? "", font: small, x: x + 160, y: y + 10, style: ink(RGBA8(r: 255, g: 40, b: 0), RGBA8(r: 132, g: 28, b: 0)))
            canvas.draw(text: String(losses), font: small, x: x + 310, y: y + 10, align: .right, style: value)
        }
        func best(_ y: Int, _ report: MissionReport) {
            canvas.draw(text: texts[43] ?? "", font: small, x: 320, y: y, align: .center, style: value)
            for (row, soldier) in report.best.enumerated() {   // three at most, 12 pixels apart (`0x45ebf7`...`0x45ed0b`: `ebx += 0xc`, three records)
                canvas.draw(text: "\"\(soldier.name)\" - \(soldier.kills)", font: small, x: 320, y: y + 15 + row * 12, align: .center,
                            style: ink(RGBA8(r: 165, g: 162, b: 165), RGBA8(r: 82, g: 81, b: 82)))
            }
        }
        if let instant {
            // The positions follow from the four player slots of an instant-action game (`0x43ad20`): the block at y 110, the lines at 222, the last row's baseline at 240.
            guard let report else { return }
            canvas.draw(text: instant.playerName, font: heading, x: 320, y: 77, align: .center, style: value)
            // The difficulty multiplies the kills in the campaign only (`0x43babf`).
            block(110, title: verdict, kills: report.kills, losses: report.losses, result: report.statistics?.result(difficulty: 0, bonus: report.bonus) ?? report.result)
            doubleLine(222, RGBA8(r: 24, g: 28, b: 24), RGBA8(r: 49, g: 48, b: 49))
            canvas.draw(text: "\(texts[41] ?? "") \(instant.turns)", font: small, x: 558, y: 230, align: .right, style: value)
            let map = texts[42] ?? ""
            canvas.draw(text: map, font: small, x: 80, y: 230, style: value)
            canvas.draw(text: "\"\(instant.map)\"", font: small, x: 85 + Canvas.width(of: map, font: small), y: 230, style: ink(RGBA8(r: 156, g: 154, b: 156), RGBA8(r: 49, g: 48, b: 49)))
            best(230, report)
            return
        }
        canvas.draw(text: verdict, font: large, x: 320, y: 80, align: .center, style: ink(white, RGBA8(r: 107, g: 109, b: 107)))
        guard let report else { return }
        // Three double lines across the window.
        for y in [130, 167, 298] { doubleLine(y, RGBA8(r: 57, g: 60, b: 57), RGBA8(r: 82, g: 81, b: 82)) }
        canvas.draw(text: texts[45] ?? "", font: small, x: 320, y: 137, align: .right, style: label)
        canvas.draw(text: "\(points)(+\(report.equipmentGained))", font: heading, x: 329, y: 137, style: value)
        canvas.draw(text: texts[46] ?? "", font: small, x: 320, y: 152, align: .right, style: label)
        canvas.draw(text: "\(record.commendations)(+\(report.decorations))", font: heading, x: 329, y: 152, style: value)
        block(195, title: texts[30] ?? "", kills: report.kills, losses: report.losses, result: report.result)
        block(260, title: texts[31] ?? "", kills: record.kills, losses: record.losses, result: record.result)
        best(310, report)
    }

    /// The buttons of the report's script that are not there: "Continue" (1) after a defeat or "Try again" (2) after a victory; after an instant-action game, both and "Load game" (3).
    static func hiddenReportButtons(won: Bool, instant: Bool) -> Set<Int> { instant ? [1, 2, 3] : won ? [2] : [1] }

    /// Mission control, between the briefing and the battle (`Menu_b.lcl` "MainMenu", texts of `Txtmod_b`): the squad's name, how many
    /// grid positions the map has, the equipment points and the units in the squad, and the buttons to build the squad, deploy, save or end.
    func missionControl(on canvas: Canvas, mission: String, player: String = "Bratt", placeFields: Int, squad: Int, equipmentPoints: Int, pressed: Set<Int> = []) {
        if let image = assets.image("Graphics/GUI/plate_1.bmp") { canvas.draw(image) } else { canvas.clear() }
        draw(screen: "MainMenu", script: "b", texts: "b", on: canvas,
             overrides: [0: player, 3: String(placeFields), 6: String(equipmentPoints), 8: String(squad), 2005: ""], pressed: pressed)
        if let font = assets.font(0), let number = mission.split(separator: "_").last {
            canvas.draw(text: "\(assets.textModule("g")[11] ?? "Mission") \(number)", font: font, x: 190, y: 119, style: .amber)
        }
    }

    /// The main menu is drawn on `plate_4.bmp` (the red soldier), as the executable's start-up code loads it for the menu's window (0x44c1ce); `title.bmp` is
    /// the splash before it.
    func mainMenu(on canvas: Canvas, pressed: Set<Int> = []) {
        if let image = assets.image("Graphics/GUI/plate_4.bmp") { canvas.draw(image) } else { canvas.clear() }
        // Text 1 of the script (font 3 at 445, 445) holds dots in the text module; the executable fills it with the version line (`0x450540`): "Ver.: 1.52" and the letter of the
        // language (e, d or j), then "Date: 5/12/98".
        draw(screen: "MainMenu", script: "a", on: canvas, overrides: [1: "Ver.: 1.52e Date: 5/12/98"], pressed: pressed)
    }
}
