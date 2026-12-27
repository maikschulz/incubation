import Foundation

/// The executable's line test, ported from `CheckLineOfSightEx` (`0x46c460`) and its ray (`0x46c720`); hit chances (`0x46a270`) and what the squad sees (`0x4794b0`) both ask it.
///
/// The ray runs in 3D from the observer's cell to the target's cell. Its direction (`0x46d400`, unshifted) has the longer of the x and y steps 1 and the other the slope, and climbs `(z2 - z1) / flat` a step, where `flat` is the truncated
/// Euclidean distance between the cells; a climb beyond 4,000 either way is blocked at once. Starting on the first cell the ray adds the direction every step and looks at the cell `(trunc(x + offset), trunc(y + offset))`: **the offset
/// (0.4 and 0.6 for the two rays, 0.5 for the single one) shifts the sampled cell sideways**, it is not a fraction of a height. Reaching the target's cell ends it. A cell whose height (the object word) is above the ray's height makes
/// the cover 255; a unit standing on the cell itself whose top (`0x47ad70`: its height byte x 160, on the cell's height) reaches the ray's height makes it 254 unless it is 255 already. The result is the smallest of the rays' values: **0, 254 or 255 and nothing between**.
/// The terrain classes' cover column is never read by the executable.
extension GameState {
    /// `0x47ad30`: the height a shot aims at and shoots from, in object units: half the unit type's height byte x 160, and 800.
    func aimHeight(of unit: Combatant) -> Int {
        let height = rules.unitTypes[unit.typeID]?.height ?? 18
        return height * 160 / 2 + 800
    }

    /// `0x47ad70`: the top of a unit (its height byte x 160), which the units in the way and the observers use.
    func topHeight(of unit: Combatant) -> Int { (rules.unitTypes[unit.typeID]?.height ?? 18) * 160 }

    /// `0x47b600`: the weapons that shoot over things (8, 13, 42, 46) raise both ends by 3,200 (`0xc80`).
    static func isLobbing(weapon id: Int) -> Bool { [8, 13, 42, 46].contains(id) }

    /// The cell's height for the ray: the object word, with the flag values counted as none (`obstacleHeight`).
    func floorHeight(at cell: GridPoint) -> Int { obstacleHeight(at: cell) }

    /// `0x46c720`: one ray. `z1` and `z2` are the heights at the two ends (floor included).
    func rayCover(from a: GridPoint, z1: Int, to b: GridPoint, z2: Int, offset: Double) -> Int {
        if a == b { return 0 }
        // `0x46d400`: the direction of the two flat steps (the larger 1) and the climb a step.
        let dx = b.x - a.x, dy = b.y - a.y
        var ratio = dx == 0 ? 1.0 : abs(Double(dy) / Double(dx))
        if a.y < b.y {} else if a.y == b.y { ratio = 0 } else { ratio *= -1 }
        let sign: Double = a.x < b.x ? 1 : (a.x == b.x ? 0 : -1)
        let divisor = abs(ratio) <= abs(sign) ? abs(sign) : abs(ratio)
        let step = (x: sign / divisor, y: ratio / divisor)
        var climb = 0.0
        if z2 != z1 {
            let flat = Int(Double(dx * dx + dy * dy).squareRoot())
            climb = Double(z2 - z1) / Double(max(flat, 1))
        }
        if climb > 4000 || climb < -4000 { return 255 }
        var x = Double(a.x), y = Double(a.y), z = Double(z1)
        var cover = 0
        for _ in 0..<1000 {
            x += step.x; y += step.y; z += climb
            let cell = GridPoint(Int(x + offset), Int(y + offset))
            if cell == b { return cover }
            guard contains(cell) else { continue }
            if Double(floorHeight(at: cell)) > z { cover = 255 }
            if cover < 255, let unit = units.first(where: { $0.isAlive && $0.position == cell }),
               Double(topHeight(of: unit) + floorHeight(at: cell)) >= z { cover = 254 }
        }
        return cover
    }

    /// `0x46c460` in the single-player game: one ray at 0.5 from the target to the observer when `single` (an alien shoots), else the rays at 0.4 and 0.6 from the observer toward the target; the smaller value counts.
    func lineCover(from a: GridPoint, z1: Int, to b: GridPoint, z2: Int, single: Bool) -> Int {
        // The single ray (`0x46c683`) is cast the other way, from the target to the observer (found by running the executable: it samples the cells in reverse).
        if single { return rayCover(from: b, z1: z2, to: a, z2: z1, offset: 0.5) }
        return min(rayCover(from: a, z1: z1, to: b, z2: z2, offset: 0.4), rayCover(from: a, z1: z1, to: b, z2: z2, offset: 0.6))
    }

    /// The cover of a shot from `attacker` at `target` as `0x46a270` asks it: both ends at their aim height on their floor, raised for the lobbing weapons; an alien shoots with the single ray, one whose order is 9 (cover) with both (`0x46a3f4`...`0x46a417`). A map without heights (a test field) falls
    /// back to the terrain classes' wall test.
    func shotCover(attacker: Int, target: Int) -> Int {
        guard let from = units[attacker].position, let to = aimedPosition(of: units[target], by: units[attacker]) else { return 255 }
        guard !objectHeights.isEmpty else { return cover(from: from, to: to) == nil ? 255 : 0 }
        let lift = Self.isLobbing(weapon: units[attacker].weaponID) ? 0xc80 : 0
        return lineCover(from: from, z1: aimHeight(of: units[attacker]) + lift + floorHeight(at: from),
                         to: to, z2: aimHeight(of: units[target]) + lift + floorHeight(at: to), single: units[attacker].owner == .computer && units[attacker].orders.order != 9)
    }
}
