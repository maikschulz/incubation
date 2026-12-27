import IncubationKit

/// Text in the game's fonts (`Libs/font_0...3.LIB`): the glyph for a character is sprite `code - 0x20` (sprite 0 is the space),
/// glyph pixels are 1 (the letter) and 2 (its edge). The fonts have no palette of their own; the colours are chosen here.
struct TextStyle {
    var main = RGBA8(r: 214, g: 214, b: 208)
    var edge = RGBA8(r: 30, g: 30, b: 28)
    /// The real screens print their text in light grey and white (checked against screenshots of the briefing, the main map and the report); green and red mark
    /// kills and losses.
    static let normal = TextStyle()
    static let bright = TextStyle(main: RGBA8(r: 255, g: 255, b: 255), edge: RGBA8(r: 40, g: 40, b: 38))
    static let amber = TextStyle(main: RGBA8(r: 255, g: 200, b: 90), edge: RGBA8(r: 90, g: 50, b: 10))
    /// Input fields and list rows (`0x43cff0`, `0x43d190`): 0x0780 on 0x02c0, as RGB565.
    static let field = TextStyle(main: RGBA8(r: 0, g: 243, b: 0), edge: RGBA8(r: 0, g: 89, b: 0))
    static let green = TextStyle(main: RGBA8(r: 70, g: 225, b: 70), edge: RGBA8(r: 10, g: 60, b: 10))
    /// The unit panel's status words (`0x474c40`): 0xf800 on 0x6000 ("Out of ammo!") and 0xfcc0 on 0x61e0 ("Weapon is hot"), as RGB565.
    static let alarm = TextStyle(main: RGBA8(r: 255, g: 0, b: 0), edge: RGBA8(r: 99, g: 0, b: 0))
    /// "Light panic" (`Txtmod_h` 71): 0x9980 on 0x60e0.
    static let lightPanic = TextStyle(main: RGBA8(r: 157, g: 49, b: 0), edge: RGBA8(r: 99, g: 28, b: 0))
    /// The action points a shot costs (0xfca0 on 0x6180).
    static let cost = TextStyle(main: RGBA8(r: 255, g: 148, b: 0), edge: RGBA8(r: 99, g: 48, b: 0))
    static let orange = TextStyle(main: RGBA8(r: 255, g: 155, b: 0), edge: RGBA8(r: 99, g: 60, b: 0))
    static let red = TextStyle(main: RGBA8(r: 235, g: 60, b: 45), edge: RGBA8(r: 70, g: 10, b: 5))
}

@MainActor
extension Canvas {
    enum Align { case left, center, right }

    /// The width of `text` in `font`.
    static func width(of text: String, font: SpriteLibrary) -> Int {
        text.unicodeScalars.reduce(0) { total, scalar in total + advance(of: scalar, font: font) }
    }

    private static func advance(of scalar: Unicode.Scalar, font: SpriteLibrary) -> Int {
        let code = Int(scalar.value)
        guard code > 0x20, code - 0x20 < font.sprites.count else { return max(font.sprites[0].width * 3 / 5 + 2, 4) }
        return font.sprites[code - 0x20].width + 1
    }

    /// Draws one line with its baseline at `y + font ascent`; returns its width.
    @discardableResult
    func draw(text: String, font: SpriteLibrary, x: Int, y: Int, align: Align = .left, style: TextStyle = .normal, clipBottom: Int = Canvas.height) -> Int {
        let width = Self.width(of: text, font: font)
        var cursor = switch align { case .left: x; case .center: x - width / 2; case .right: x - width }
        for scalar in text.unicodeScalars {
            let code = Int(scalar.value)
            if code > 0x20, code - 0x20 < font.sprites.count {
                let glyph = font.sprites[code - 0x20]
                draw(glyph: glyph, x: cursor, y: y + 10 - Int(glyph.anchorY), main: style.main, edge: style.edge, clipBottom: clipBottom)
            }
            cursor += Self.advance(of: scalar, font: font)
        }
        return width
    }

    /// Draws `text` in lines of at most `width`, broken at spaces, and `@` as a line break (as the briefings write it). Returns the height.
    @discardableResult
    func draw(paragraph text: String, font: SpriteLibrary, x: Int, y: Int, width: Int, lineHeight: Int, style: TextStyle = .normal, align: Align = .left) -> Int {
        var line = "", top = y
        func flush() { draw(text: line, font: font, x: align == .center ? x + width / 2 : x, y: top, align: align, style: style); top += lineHeight; line = "" }
        for word in text.replacingOccurrences(of: "@", with: " @ ").split(separator: " ", omittingEmptySubsequences: true) {
            if word == "@" { flush(); continue }
            let candidate = line.isEmpty ? String(word) : line + " " + word
            if Self.width(of: candidate, font: font) > width, !line.isEmpty { flush(); line = String(word) } else { line = candidate }
        }
        if !line.isEmpty { flush() }
        return top - y
    }
}
