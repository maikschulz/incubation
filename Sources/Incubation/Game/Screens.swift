import IncubationKit

/// The game's screens, drawn from its own resource scripts (`DATA/GUI/Menu_*.lcl`) and pictures.
@MainActor
struct ScreenPainter {
    let assets: GameAssets

    /// The standard menu button (`Libs/buttons.LIB`: the left cap with its light, sprite 0, `width` middle tiles, sprite 2, and the
    /// right cap, sprite 1; 3-5 are the same pressed, with the light on).
    static func buttonSize(width: Int) -> (width: Int, height: Int) { (27 + 31 * width + 18, 31) }

    func button(on canvas: Canvas, text: String, x: Int, y: Int, width: Int, pressed: Bool = false, font: Int = 0) {
        guard let (library, palette) = assets.library("buttons") else { return }
        let base = pressed ? 3 : 0
        var cursor = x
        canvas.draw(library.sprites[base], palette: palette, x: cursor, y: y); cursor += library.sprites[base].width
        for _ in 0..<width { canvas.draw(library.sprites[base + 2], palette: palette, x: cursor, y: y); cursor += library.sprites[base + 2].width }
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

    func mainMenu(on canvas: Canvas, pressed: Set<Int> = []) {
        title(on: canvas)
        draw(screen: "MainMenu", script: "a", on: canvas, pressed: pressed)
    }
}
