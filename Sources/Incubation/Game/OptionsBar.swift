import Foundation
import IncubationKit

/// The row of eight option buttons that appears at the bottom left of every window while the pointer is in the bottom 30 pixels (`0x460d30` draws it and its tooltip, `0x460700` tests the pointer: y from 450,
/// x from 11, 35 pixels a button). The icons are `options.LIB`; button i stands at x = 10 + 35 i, y = 450, and its sprite follows its setting. The settings are the executable's globals: the speaker position
/// (`[0x5129d8]` 1 or -1: sprites 6 and 7), the music volume (`[0x5129dc]`: 0, 10000, 25000, 50000: sprites 2...5), the effects volume (`[0x5129e4]`: -10000, -1024, -512, 0: 8...11), the speech volume
/// (`[0x5129ec]`, the same: 19...22), the cursor and animation level (`[0x5129f8]` 1...3: 12...14), "Enemy Move" (`[0x5129f4]`: 15 on, 16 off), the animation resolution (`[0x5129fc]` 1 or 2: 17, 18) and the difficulty
/// (`[0x5129f0]` 0...2: the skulls 23...25).
/// Sprite 26 over a button greys it, and its handler returns at once: the cursor level and the animation resolution under the 3dfx driver (graphics mode `0x461e80` = 3: `0x460820`, `0x460900`), the one this project
/// reproduces, so both stay at their defaults; the difficulty in a battle (game state `0x42e8a0` = 3: `0x460780`). The music, effects and speech buttons are greyed only without a sound device (`0x437540`).
/// The tooltips are `Txtmod_h` 50, 51, 52, 57, 55, 54, 56 and 58 in that order of buttons.
@MainActor
final class OptionsBar {
    static let top = 450, buttons = 8
    static let tooltips = [50, 51, 52, 57, 55, 54, 56, 58]

    /// -1 or 1 (the speaker position).
    var speaker = 1
    /// 0...3 for the three volumes. The executable's own defaults (`0x460179`, no options file): the music 25000 (step 2), the effects -512 (step 2), the speech -512 (step 2), the cursor and animation level 2,
    /// the animation resolution 2, Enemy Move on, the difficulty 0. **Speech starts off here**, as asked.
    var music = 2, effects = 2, speech = 0
    let cursor = 2, resolution = 2
    var enemyMove = true
    /// 0, 1 or 2 (the damage roll's widening, see `GameState.difficulty`).
    var difficulty = 0

    /// Called after a setting changed.
    var onChange: (() -> Void)?

    /// The button under the pointer (`0x460700`), nil outside the bar.
    static func button(atX x: Int, y: Int) -> Int? {
        guard y >= top, x > 10, x < 0x276 else { return nil }
        let index = (x - 6) / 35
        return index < buttons ? index : nil
    }

    /// Whether the bar is on show for a pointer at y.
    static func isShown(pointerY y: Int) -> Bool { y >= top }

    /// Whether the button is greyed and takes no click.
    static func isDisabled(_ button: Int, inBattle: Bool) -> Bool { button == 4 || button == 6 || (button == 7 && inBattle) }

    func sprite(of button: Int) -> Int {
        switch button {
        case 0: speaker == 1 ? 6 : 7
        case 1: 2 + music
        case 2: 8 + effects
        case 3: 19 + speech
        case 4: 12 + cursor
        case 5: enemyMove ? 15 : 16
        case 6: resolution == 1 ? 17 : 18
        default: 23 + difficulty
        }
    }

    /// A click on a button steps its setting on; the right button steps it back (the executable's two handler sets: `0x4605e6` for the left button, `0x460549` for the right, each passing 0 or 1 on to the handlers
    /// `0x460a10`...`0x460c30`, which cycle the volumes 0 -> -10000 -> -1024 -> -512 -> 0 with the left and the other way round with the right; the music 0 -> 10000 -> 25000 -> 50000; the difficulty 0 -> 1 -> 2 -> 0).
    func click(_ button: Int, reverse: Bool = false, inBattle: Bool = false) {
        guard !Self.isDisabled(button, inBattle: inBattle) else { return }
        let step = reverse ? -1 : 1
        func wrap(_ value: Int, _ count: Int) -> Int { ((value + step) % count + count) % count }
        switch button {
        case 0: speaker = -speaker
        case 1: music = wrap(music, 4)
        case 2: effects = wrap(effects, 4)
        case 3: speech = wrap(speech, 4)
        case 5: enemyMove.toggle()
        default: difficulty = wrap(difficulty, 3)
        }
        onChange?()
    }

    func draw(on canvas: Canvas, assets: GameAssets, pointer: (x: Int, y: Int), inBattle: Bool) {
        guard Self.isShown(pointerY: pointer.y), let (library, palette) = assets.library("options") else { return }
        for button in 0..<Self.buttons {
            let index = sprite(of: button)
            guard index < library.sprites.count else { continue }
            canvas.draw(library.sprites[index], palette: palette, x: 10 + 35 * button, y: Self.top)
            // The icons go through the blit that skips index 0 (`0x4475d0`), the grey-out through the one that skips its first pixel's colour (`0x447760`, as at `0x460ffd`): every other pixel, so the icon shows through.
            if Self.isDisabled(button, inBattle: inBattle), library.sprites.indices.contains(26) { canvas.draw(library.sprites[26], palette: palette, x: 10 + 35 * button, y: Self.top, keyedOnCorner: true) }
        }
        if let hovered = Self.button(atX: pointer.x, y: pointer.y), let font = assets.font(0), let text = assets.textModule("h")[Self.tooltips[hovered]] {
            // The text of the button under the pointer stands above it, at the button's left edge, moved left if it would leave the screen (`0x460e1c`).
            let width = Canvas.width(of: text, font: font)
            let x = 12 + 35 * hovered + width + 4 > 640 ? 0x27c - width : 12 + 35 * hovered
            canvas.draw(text: text, font: font, x: x, y: 433, style: .bright)
        }
    }
}
