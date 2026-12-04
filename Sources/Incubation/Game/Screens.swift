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
    func draw(screen name: String, script letter: String, on canvas: Canvas, overrides: [Int: String] = [:], pressed: Set<Int> = []) {
        let script = assets.script(letter), texts = assets.textModule(letter)
        for element in script[name] {
            switch element {
            case .text(let id, let font, let text, let x, let y, _, _, let format):
                guard let face = assets.font(font) else { continue }
                let string = overrides[id] ?? texts[text] ?? ""
                canvas.draw(text: string, font: face, x: x, y: y, align: format == 1 ? .center : (format == 2 ? .right : .left), style: font == 2 ? .bright : .normal)
            case .button(let id, let font, let text, _, let x, let y, let width):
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

    func mainMenu(on canvas: Canvas, pressed: Set<Int> = []) {
        title(on: canvas)
        draw(screen: "MainMenu", script: "a", on: canvas, pressed: pressed)
    }
}
