import Foundation
import IncubationKit

/// The commendation screen, between "Mission completed" and the mission report (`Menu_c.lcl` `Decoration`, texts 70, 71 and 73 of `Txtmod_d`): the title (font 2, y = 26), "Your squad earned a commendation." (font 1, centred at y = 280),
/// the button "Continue" (x = 220, y = 360), and in the middle the medal turning: the frame function at `0x45d7a0` draws sprite (frame / 2) of `medal.LIB` (palette `Medal.pal`) with its middle at (320, 180) (`0x140` less half its width, `0xb4` less
/// half its height), counts one frame up each time and starts again when the sprites are used up. The original calls no frame limiter for this screen (`0x45d7b0`), so its rate is the machine's; here it is 30 frames a second.
@MainActor
final class CommendationScreen: MenuScreen {
    override var buttonScript: (screen: String, script: String)? { ("Decoration", "c") }
    private var started: Double?
    static let framesPerSecond = 30.0

    override func draw(on canvas: Canvas, now: Double) {
        let start = started ?? now
        started = start
        background("plate_1", on: canvas)
        painter.draw(screen: "Decoration", script: "c", texts: "d", on: canvas)
        guard let (library, palette) = assets.library("medal"), !library.sprites.isEmpty else { return }
        let frame = Int((now - start) * Self.framesPerSecond)
        let sprite = library.sprites[(frame / 2) % library.sprites.count]
        canvas.draw(sprite, palette: palette, x: 320 - sprite.width / 2, y: 180 - sprite.height / 2)
    }

    override func click(x: Int, y: Int) -> MenuAction { button(in: "Decoration", script: "c", x: x, y: y) != nil ? .ok : .none }
    override func key(_ characters: String, code: UInt16) -> MenuAction { characters == "\r" ? .ok : .none }
}
