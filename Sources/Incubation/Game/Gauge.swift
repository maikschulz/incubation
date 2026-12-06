import Foundation
import IncubationKit

/// The soldier's gauge (`0x474850`, used by the battle's unit panel `0x4757e0` and by the Upgrade menu `0x4591c6`): the vertical frame with the star (`uicons.LIB` 8, 33x50) drawn at (x, y), then, with H the frame's
/// height (50):
/// * the **experience** as amber segments (sprite 9, 5x2): experience / 12 of them (at most 12) at (x + 7, y + H - 4 - 4 i), from the bottom up;
/// * the **skill points** as red lamps (sprite 10, 4x4): skill points / 12 rows (at most 12), a lamp at (x + 2, ...) and one at (x + 14, y + H - 5 - 4 i);
/// * above the star, going up by 7 at (x + 23, y + H - 24 - 7 i): one dark ribbon (sprite 18, 11x5) for each **commendation**, then over the first ones the **rank bars**: sprite 16, 15 and 14 for rank 1, 2, 3
///   (`0x475550`: experience 40, 60 and 100).
/// `skillLevels` is the number of skill points to spend (the executable keeps 12 a level in the byte at +0x18).
@MainActor
extension Canvas {
    func drawGauge(assets: GameAssets, x: Int, y: Int, experience: Int, skillLevels: Int, commendations: Int) {
        guard let (lib, palette) = assets.library("uicons"), lib.sprites.count > 18 else { return }
        draw(lib.sprites[8], palette: palette, x: x, y: y)
        let height = lib.sprites[8].height
        for i in 0..<min(experience / 12, 12) { draw(lib.sprites[9], palette: palette, x: x + 7, y: y + height - 4 - 4 * i) }
        for i in 0..<min(skillLevels, 12) {
            draw(lib.sprites[10], palette: palette, x: x + 2, y: y + height - 5 - 4 * i)
            draw(lib.sprites[10], palette: palette, x: x + 14, y: y + height - 5 - 4 * i)
        }
        for i in 0..<max(commendations, 0) { draw(lib.sprites[18], palette: palette, x: x + 23, y: y + height - 24 - 7 * i) }
        for i in 0..<Self.rank(experience: experience) { draw(lib.sprites[16 - i], palette: palette, x: x + 23, y: y + height - 24 - 7 * i) }
    }

    /// `0x475550`: 0 below 40 experience, 1 from 40, 2 from 60, 3 from 100.
    static func rank(experience: Int) -> Int { experience >= 100 ? 3 : experience >= 60 ? 2 : experience >= 40 ? 1 : 0 }
}
