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

    /// A weapon's damage as the windows print it: 254 ("forced", two hit points whatever the armour) is "2*" (`0x474282`, `0x457ef3`).
    static func damageText(_ damage: Int) -> String { damage == 254 ? "2*" : String(damage) }

    /// The weapon's block of a soldier's panel, `0x474220`, with its frame's top left at (x, y): the frame (`uicons` 7), the weapon's picture, the mode lamps, the action points a shot costs (orange), its damage and the
    /// ammunition `current/maximum` (red when empty; `-/-` for a weapon that uses none), and the icon of a weapon in trouble (`status`, the unit's byte +0x40). The heat ramp is the battle panel's own to draw.
    /// The battle panel calls it with the frame at (206, 417), the Recruit row at (x + 90, y - 9), the Upgrade menu at (90, 289).
    func drawWeaponBlock(assets: GameAssets, rules: GameRules, x: Int, y: Int, weaponID: Int, ammunition: Int, maximum: Int, status: Int) {
        let icons = assets.library("uicons")
        func icon(_ index: Int, _ dx: Int, _ dy: Int) {
            guard let (library, palette) = icons, library.sprites.indices.contains(index) else { return }
            draw(library.sprites[index], palette: palette, x: x + dx, y: y + dy)
        }
        icon(7, 0, 0)
        guard let weapon = rules.weapons[weaponID] else { return }
        // The picture is sprite `+0x42` of the weapon's record (0 when the library has fewer), drawn with its anchor on (x + 33, y + 7).
        if let (library, palette) = assets.library("uweapons"), !library.sprites.isEmpty {
            let wanted = rules.weaponPictures[weapon.id] ?? weapon.id
            let sprite = library.sprites[library.sprites.indices.contains(wanted) ? wanted : 0]
            draw(sprite, palette: palette, x: x + 33 - Int(sprite.anchorX), y: y + 7 - Int(sprite.anchorY))
        }
        // A weapon with a second mode (its toggle is another weapon) has the lamps of `uicons` 25 (the first mode, weapons below 40) or 24.
        if let toggle = rules.weaponToggles[weapon.id], toggle != weapon.id { icon(weapon.id < 40 ? 25 : 24, -22, 31) }
        guard let small = assets.font(0) else { return }
        // The three numbers end at their columns (the text routine's alignment 2) with the baseline 36 below the frame's top.
        draw(text: "\(weapon.actionPoints)", font: small, x: x + 14, y: y + 26, align: .right, style: .cost)
        draw(text: Self.damageText(weapon.damage), font: small, x: x + 37, y: y + 26, align: .right, style: .bright)
        draw(text: maximum == 255 ? "-/-" : "\(ammunition)/\(maximum)", font: small, x: x + 72, y: y + 26, align: .right, style: maximum != 255 && ammunition == 0 ? .red : .bright)
        // `0x474784`: 1 the green ring, 2 the yellow, 3 to 5 the red (`uicons` 21, 22, 23).
        if status >= 1, status <= 5 { icon(20 + min(status, 3), 26, 24) }
    }
}
