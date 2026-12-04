import IncubationKit

/// The game's screens, drawn from its own resource scripts (`DATA/GUI/Menu_*.lcl`) and pictures.
@MainActor
struct ScreenPainter {
    let assets: GameAssets

    /// The standard menu button (`Libs/buttons.LIB`: the left cap with its light, sprite 0, `width` middle tiles, sprite 2, and the
    /// right cap, sprite 1; 3-5 are the same pressed, with the light on).
    /// A button `width` units wide is 27 + 20 * width + 18 pixels: three of them at the briefing's x positions (60, 232, 408) just
    /// fit side by side. (The middle tile is 31 wide, so it is cut where the button ends.)
    static func buttonSize(width: Int) -> (width: Int, height: Int) { (27 + 20 * width + 18, 31) }

    func button(on canvas: Canvas, text: String, x: Int, y: Int, width: Int, pressed: Bool = false, font: Int = 0) {
        guard let (library, palette) = assets.library("buttons") else { return }
        let base = pressed ? 3 : 0
        var cursor = x
        canvas.draw(library.sprites[base], palette: palette, x: cursor, y: y); cursor += library.sprites[base].width
        var inner = 20 * width
        while inner > 0 {
            let piece = min(inner, library.sprites[base + 2].width)
            canvas.draw(library.sprites[base + 2], palette: palette, x: cursor, y: y, columns: piece)
            cursor += piece; inner -= piece
        }
        canvas.draw(library.sprites[base + 1], palette: palette, x: cursor, y: y)
        if let face = assets.font(font) {
            let total = Self.buttonSize(width: width).width
            canvas.draw(text: text, font: face, x: x + 27 + (total - 45) / 2 + (pressed ? 1 : 0), y: y + 10 + (pressed ? 1 : 0), align: .center, style: .bright)
        }
    }

    /// Draws the elements of a GUI script screen: texts, buttons and icons. `texts` is the screen's text module; `overrides` replaces the
    /// text of a text id (the screens fill in their own numbers and names), `pressed` lists the button ids held down.
    func draw(screen name: String, script letter: String, texts module: String? = nil, on canvas: Canvas, overrides: [Int: String] = [:], pressed: Set<Int> = [], hiding: Set<Int> = []) {
        let script = assets.script(letter), texts = assets.textModule(module ?? letter)
        for element in script[name] {
            switch element {
            case .text(let id, let font, let text, let x, let y, _, _, let format):
                guard let face = assets.font(font) else { continue }
                let string = overrides[id] ?? texts[text] ?? ""
                canvas.draw(text: string, font: face, x: x, y: y, align: format == 1 ? .center : (format == 2 ? .right : .left), style: font == 2 ? .bright : .normal)
            case .button(let id, let font, let text, _, let x, let y, let width):
                if hiding.contains(id) { continue }
                button(on: canvas, text: overrides[1000 + id] ?? texts[text] ?? "", x: x, y: y, width: width, pressed: pressed.contains(id), font: font)
            case .textOnly(let id, let font, let text, let x, let y, _, _):
                guard let face = assets.font(font) else { continue }
                canvas.draw(text: overrides[2000 + id] ?? texts[text] ?? "", font: face, x: x, y: y)
            case .icon, .window: break
            }
        }
    }

    // MARK: Screens

    func title(on canvas: Canvas) {
        if let image = assets.image("Graphics/Title.bmp") { canvas.draw(image) } else { canvas.clear() }
    }

    enum BriefingPage { case full, short, tips }

    /// The briefing of a mission: its text on the left, its pictures with their captions on the right (`Menu_b.lcl` "Briefing" gives
    /// the title and the buttons; the positions of the pictures are in the briefing file).
    func briefing(on canvas: Canvas, mission: String, page: BriefingPage = .full, pressed: Set<Int> = []) {
        if let image = assets.image("Graphics/GUI/plate_3.bmp") { canvas.draw(image) } else { canvas.clear() }
        let texts = assets.textModule("b")
        guard let briefing = try? assets.data.loadBriefing(forMission: mission), let body = assets.font(0), let heading = assets.font(1) else { return }
        let elements = assets.script("b")["Briefing"]
        for element in elements {
            switch element {
            case .text(_, let font, let text, let x, let y, _, _, let format):
                if let face = assets.font(font) {
                    canvas.draw(text: texts[text] ?? "", font: face, x: x, y: y, align: format == 1 ? .center : .left, style: .bright)
                }
            case .button(let id, let font, let text, _, let x, let y, let width):
                // The two buttons at the same place are the pages to switch to: show the one that leads away from this page.
                if id == 2 && page == .tips || id == 3 && page != .tips { continue }
                button(on: canvas, text: texts[text] ?? "", x: x, y: y, width: width, pressed: pressed.contains(id), font: font)
            default: break
            }
        }
        let lines = switch page { case .full: briefing.full; case .short: briefing.short; case .tips: briefing.tips }
        let pictures = briefing.pictures.filter { $0.isTip == (page == .tips) }
        let textWidth = (pictures.map(\.x).min() ?? 600) - 70
        var y = 62
        for line in lines {
            if line.text.isEmpty { y += 8; continue }
            let face = line.isHeading ? heading : body
            y += canvas.draw(paragraph: line.text, font: face, x: 42, y: y, width: textWidth, lineHeight: line.isHeading ? 17 : 14, style: line.isHeading ? .amber : .normal)
        }
        for picture in pictures {
            let path = ["Graphics/Briefing/\(picture.name).bmp", "Graphics/Briefing/\(picture.name).BMP"].first { assets.image($0) != nil }
            var bottom = picture.y
            if let path, let image = assets.image(path) { canvas.draw(image, x: picture.x, y: picture.y); bottom += image.height }
            canvas.draw(paragraph: picture.caption, font: body, x: picture.x, y: bottom + 4, width: 150, lineHeight: 13, style: .bright)
        }
    }

    /// The wait screen shown while a mission loads (`Txtmod_h` 0: "Please wait, loading battle system...").
    func loading(on canvas: Canvas, progress: Double) {
        if let image = assets.image("Graphics/MsgScr.bmp") { canvas.draw(image) } else { canvas.clear() }
        guard let font = assets.font(1) else { return }
        canvas.draw(text: assets.textModule("h")[0] ?? "Please wait...", font: font, x: 320, y: 400, align: .center, style: .bright)
        canvas.fill(x: 170, y: 430, width: 300, height: 8, RGBA8(r: 20, g: 40, b: 20))
        canvas.fill(x: 170, y: 430, width: Int(300 * progress), height: 8, RGBA8(r: 120, g: 230, b: 90))
    }

    /// "Prepare for battle" before a mission starts (`Txtmod_g`).
    func prepare(on canvas: Canvas, mission: String) {
        if let image = assets.image("Graphics/GUI/plate_2.bmp") { canvas.draw(image) } else { canvas.clear() }
        let texts = assets.textModule("g")
        if let large = assets.font(2), let small = assets.font(0) {
            canvas.draw(text: texts[20] ?? "Prepare for battle", font: large, x: 320, y: 200, align: .center, style: .bright)
            canvas.draw(text: "\(texts[11] ?? "Mission") \(mission.split(separator: "_").last.map(String.init) ?? "")", font: small, x: 320, y: 250, align: .center, style: .amber)
            canvas.draw(text: texts[21] ?? "", font: small, x: 320, y: 330, align: .center)
        }
    }

    /// The report at the end of a mission (`Menu_c.lcl`, texts of `Txtmod_d`): the buttons are the main menu, then "Continue" after a
    /// victory or "Try again" after a defeat.
    func missionEnd(on canvas: Canvas, won: Bool, pressed: Set<Int> = []) {
        if let image = assets.image(won ? "Graphics/GUI/plate_4.bmp" : "Graphics/GUI/plate_2.bmp") { canvas.draw(image) } else { canvas.clear() }
        draw(screen: "MainMenu", script: "c", texts: "d", on: canvas, pressed: pressed, hiding: won ? [2, 3] : [1, 3])
        let texts = assets.textModule("d")
        if let large = assets.font(2) {
            canvas.draw(text: texts[won ? 15 : 14] ?? "", font: large, x: 320, y: 200, align: .center, style: won ? .bright : .amber)
        }
    }

    /// Mission control, between the briefing and the battle (`Menu_b.lcl` "MainMenu", texts of `Txtmod_b`): the squad's name, how many
    /// grid positions the map has, the equipment points and the units in the squad, and the buttons to build the squad, deploy, save or end.
    func missionControl(on canvas: Canvas, mission: String, placeFields: Int, squad: Int, equipmentPoints: Int, pressed: Set<Int> = []) {
        if let image = assets.image("Graphics/GUI/plate_1.bmp") { canvas.draw(image) } else { canvas.clear() }
        draw(screen: "MainMenu", script: "b", texts: "b", on: canvas,
             overrides: [0: "Bratt", 3: String(placeFields), 6: String(equipmentPoints), 8: String(squad), 2005: ""], pressed: pressed)
        if let font = assets.font(0), let number = mission.split(separator: "_").last {
            canvas.draw(text: "\(assets.textModule("g")[11] ?? "Mission") \(number)", font: font, x: 190, y: 119, style: .amber)
        }
    }

    func mainMenu(on canvas: Canvas, pressed: Set<Int> = []) {
        title(on: canvas)
        draw(screen: "MainMenu", script: "a", on: canvas, pressed: pressed)
    }
}
