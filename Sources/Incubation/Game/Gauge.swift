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
        for i in 0..<Roster.rank(experience: experience) { draw(lib.sprites[16 - i], palette: palette, x: x + 23, y: y + height - 24 - 7 * i) }
    }
}

/// The lamps of the soldier's profile block (`0x474dd0`, `uicons.LIB` 9 and 10), drawn over the plate whose top left is (x, y): the **rear** armour as a column of amber lamps (sprite 9, 5x2) at (x + 14, y + 2) and the **front** armour as one at
/// (x + 42, y + 23), each going up from there, 3 pixels apart (2 when there are more than ten, and then only ten are drawn); and a row of red lamps (sprite 10, 4x4), one for each of the soldier's fire points as `0x475120` gives them
/// (a twelfth of the experience, 3 at least), at (x + 48 - 4 i, y + 28). The armour is what `0x4754f0` (rear) and `0x475490` (front) give; `firePoints` is nil for a type whose own are 255 (the executable would draw 255 lamps).
@MainActor
extension Canvas {
    /// What a soldier carries, apart from weapons and armour (`0x475a60` in mode 0: small pictures of `Inv.LIB` in a grid 18 by 18 from (x, y), each less its own origin). The battle panel draws it from (335, 415)
    /// (`0x4758d6`), the Upgrade menu from (182, 290), between the weapon and the action points' badge (`0x45925f`).
    func drawCarried(assets: GameAssets, equipment: [Int], x: Int, y: Int) {
        guard let (inventory, palette) = assets.library("inv") else { return }
        for item in equipment {
            guard let place = UnitMenuScreen.battleInventoryPlaces[item], place.sprite < inventory.sprites.count else { continue }
            draw(inventory.sprites[place.sprite], palette: palette, x: x + 18 * place.across, y: y + 18 * place.down, anchored: true)
        }
    }

    func drawProfileLamps(assets: GameAssets, x: Int, y: Int, front: Int, rear: Int, firePoints: Int?) {
        guard let (lib, palette) = assets.library("uicons"), lib.sprites.indices.contains(10) else { return }
        func column(_ count: Int, x: Int, y: Int) {
            let step = count > 10 ? 2 : 3
            for i in 0..<min(max(count, 0), 10) { draw(lib.sprites[9], palette: palette, x: x, y: y - step * i) }
        }
        column(rear, x: x + 14, y: y + 2)
        column(front, x: x + 42, y: y + 23)
        if let firePoints, firePoints != 255 {
            for i in 0..<max(firePoints, 0) { draw(lib.sprites[10], palette: palette, x: x + 48 - 4 * i, y: y + 28) }
        }
    }
}
