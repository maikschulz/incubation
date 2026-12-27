import Foundation

/// Who a shot reaches. The attack function of the executable (`0x46b458`) first asks `0x46aa10(weapon, target, shooter, facing)` for a list of cells with a *kind* each, then rolls a hit for every unit
/// standing on one of them. The function is a switch on the weapon's id; its results were read by running it in an emulator (`tools/reverse/area_emulator.py`) and from its listing for the cases that
/// look at the units. Kinds: 0x50 the full damage, 0x51 70 per cent of it, 0x52 half, 0x53 a hundred, 0x54 no damage (a sure hit), 0x55 no damage and the target is paralysed (`0x46cc80`).
public struct Strike: Sendable, Equatable {
    public var cell: GridPoint
    public var kind: Int

    public static let full = 0x50, seventy = 0x51, half = 0x52, field = 0x54, paralysis = 0x55

    /// The share of a weapon's damage the kind passes on (damage 0 for the two that do none).
    public func damage(of weapon: Int) -> Int {
        switch kind {
        case Self.full: weapon
        case Self.seventy: (70 * weapon + 1) / 100
        case Self.half: (50 * weapon + 1) / 100
        case 0x53: 100
        default: 0
        }
    }
}

extension GameState {
    /// The distance the area code measures (`0x44ae10`): the Euclidean one, truncated.
    static func areaDistance(_ a: GridPoint, _ b: GridPoint) -> Int {
        let d = a &- b
        return Int(Double(d.x * d.x + d.y * d.y).squareRoot())
    }

    /// The cells a shot of `weapon` fired by `attacker` at `target` reaches, with their kinds. An empty list means the weapon id has no area (the executable logs an error for them).
    /// `generator` is the random scatter of the Enhanced Mine Thrower's shell.
    func strikes<G: RandomNumberGenerator>(weapon: Int, attacker id: Int, target: GridPoint, using generator: inout G) -> [Strike] {
        guard let from = units[id].position else { return [] }
        let facing = units[id].facing
        func around(_ center: GridPoint, centre: Int, ring: Int) -> [Strike] {
            var list: [Strike] = []
            for dy in -1...1 { for dx in -1...1 { list.append(Strike(cell: center &+ GridPoint(dx, dy), kind: dx == 0 && dy == 0 ? centre : ring)) } }
            return list
        }
        /// The units standing now, with their cells (a dead unit has none).
        let standing = units.filter { $0.isAlive && $0.position != nil }
        switch weapon {
        case 7, 42:
            return [Strike(cell: target, kind: Strike.seventy)]
        case 8, 12, 26, 36:
            return around(target, centre: Strike.full, ring: Strike.seventy)
        case 40:
            return around(target, centre: Strike.seventy, ring: Strike.seventy)
        case 43:
            return [Strike(cell: target, kind: Strike.field)]
        case 45:
            return [Strike(cell: target, kind: Strike.paralysis)]
        case 13:
            // Eighteen shells fall within two cells of the target (`rand (-2, 5)` twice each: -1 on a fifth of the rolls, 0 on two fifths, 1 and 2 on a fifth, -2 never: the truncation), each at full damage, and the target's own cell takes a seventy.
            var list: [Strike] = []
            for _ in 0..<18 {
                list.append(Strike(cell: target &+ GridPoint(EngineRandom.value(-2, 5, using: &generator), EngineRandom.value(-2, 5, using: &generator)), kind: Strike.full))
            }
            list.append(Strike(cell: target, kind: Strike.seventy))
            return list
        case 17, 22:
            // The blast is centred on the shooter: his own cell at full damage and every neighbour that holds a unit (not a barrel or case: owner 252) at seventy.
            var list = [Strike(cell: from, kind: Strike.full)]
            for facing in Facing.allCases {
                let cell = from &+ facing.delta
                guard let unit = standing.first(where: { $0.position == cell }), unit.owner != .equipment else { continue }
                list.append(Strike(cell: unit.position!, kind: Strike.seventy))
            }
            return list
        case 9:
            // The plasma gun (`0x46af38`): every unit within four cells of the target that lies in the three directions ahead of the shooter (his own cell has no direction, `0x46a760` gives 0xff) and has a line to him:
            // both rays from the unit's cell to his, both ends at the unit's own aim height.
            return standing.compactMap { unit -> Strike? in
                let cell = unit.position!
                guard cell != from, Self.areaDistance(cell, target) <= 4, Facing.nearest(to: cell &- from).isWithinOneStep(of: facing) else { return nil }
                if objectHeights.isEmpty { guard cover(from: from, to: cell) != nil else { return nil } }
                else {
                    let aim = aimHeight(of: unit)
                    guard lineCover(from: cell, z1: aim + floorHeight(at: cell), to: from, z2: aim + floorHeight(at: from), single: false) < 255 else { return nil }
                }
                return Strike(cell: cell, kind: Strike.full)
            }
        case 11:
            // The multi-target destroyer: the same without the line test.
            return standing.compactMap { unit -> Strike? in
                let cell = unit.position!
                guard cell != from, Self.areaDistance(cell, target) <= 4, Facing.nearest(to: cell &- from).isWithinOneStep(of: facing) else { return nil }
                return Strike(cell: cell, kind: Strike.full)
            }
        case 44:
            // Its second mode takes every unit nearer than four cells to the target, from any side.
            return standing.compactMap { unit -> Strike? in
                guard Self.areaDistance(unit.position!, target) < 4 else { return nil }
                return Strike(cell: unit.position!, kind: Strike.full)
            }
        case 5, 41:
            // The machine guns sweep (`0x46b1c7`): units within a radius of the target (1, 2 beyond two cells, 3 beyond 25) that lie straight along the line of fire and that the shooter's own shot test passes
            // (`0x46a270`: range, a clear line, a chance above 0). In the order of the map; a unit out of the weapon's range ends the sweep there (`0x46b38e`).
            let distance = Self.areaDistance(from, target)
            let radius = distance > 25 ? 3 : distance > 2 ? 2 : 1
            var list: [Strike] = []
            for unit in standing.sorted(by: { ($0.position!.y, $0.position!.x) < ($1.position!.y, $1.position!.x) }) {
                let cell = unit.position!
                guard cell != from, Self.areaDistance(cell, target) <= radius, Facing.nearest(to: cell &- from) == facing else { continue }
                guard let reach = shotDistance(from: units[id], to: unit), let gun = rules.weapons[units[id].weaponID], reach >= gun.rangeMin, reach <= gun.rangeMax else { break }
                if shotCover(attacker: id, target: unit.id) == 0, hitChance(of: id, weapon: gun, distance: reach) > 0 { list.append(Strike(cell: cell, kind: Strike.full)) }
            }
            return list
        case 18, 19, 28, 33, 34, 35, 37, 38, 39:
            return []
        default:
            return weapon < 0x30 ? [Strike(cell: target, kind: Strike.full)] : []
        }
    }
}
