import Foundation

/// Mines, the energy field and the second modes that act on a cell: the Mine Thrower's mines (weapon 42), the Enhanced Mine Thrower's spider (46) and the Plasma Gun's energy field (43).
///
/// **From the executable** (read in `0x42fa70`, `0x42fb90`, `0x470790`, `0x4702c0`, `0x46d8a0`, `0x46dd0e`, `0x430ceb`): the cells carry a *ground object state* (the byte at +0x10 of the 23-byte cell record, 0xff none): **2 a mine**
/// (`A_MINE.3DI`, put on a free cell of terrain class 0, 1, 6 or 8 by `0x42fa70`) and **3 a shield** (`A_SHILD.3DI`, `0x42fb90`; the Plasma Gun's second mode, impact `0x40d604`). The script command `ParaBombs (x1, y1, x2, y2, frames,
/// camera)` (`0x470790`) turns the camera to the middle of the rectangle for `frames` draws and makes 60 tries at a random cell of it (`rand(x1, x2)`, `rand(y1, y2)`), laying a mine on each that is free of units and of ground objects.
/// A unit that ends a step on a mine sets it off (`0x46d8a0`: the object goes, the walk ends) with `ExecuteBomb` (`0x4702c0`): weapon 36's blast (the cell and its eight neighbours) hurts every unit there with **30** damage
/// through the damage roll (`0x46c960`), none for a unit on a shielded cell. The move map (`0x430ceb`) refuses a mine cell to every unit but the computer's: the player's soldiers cannot walk onto one, the aliens do. A mine cell is a valid
/// target for a shot (`0x418bfc`, `0x46dd0e`): the shot takes the mine away (`PlayDestroyMineSequence`, `mine.wav`) without a blast. A shield on a cell makes the unit there take no damage (`0x46bbf8`, `0x4703cc`) and goes only when that
/// unit's weapon at its heat limit rolls 30 ("technical problems", `0x46d374` inside the malfunction roll `0x46d1b0`) or wears off with the turns (two turn starts, `0x42ed60`, `Glows.swift`); an ordinary shot leaves it.
///
/// *From the manual, not from the executable:* what lays a mine from the Mine Thrower (42) and what the spider (46) does were not found; the Mine Thrower's mode B is "exact placement of mines", the Enhanced one's "a small
/// robotic spider that you control in subsequent turns until detonating it"; the Plasma Gun's mode B "shields them from all manner of attack and revitalizes exhausted units. The units inside the energy field cannot move, but they
/// can fire their weapons" (the executable's shield is one cell and goes only on a roll-30 malfunction of its unit's weapon; the revitalizing and the standing still are the manual's).
extension GameState {
    /// A mine on a cell. `side` nil: dropped by `ParaBombs`, it goes off under anyone; otherwise laid by that side with the Mine Thrower and it hurts the other side (weapon 37, damage 5, an explosive hit).
    public struct Mine: Sendable, Equatable, Codable {
        public var cell: GridPoint
        public var side: Side?
    }

    /// An energy field: **one cell** (`0x42fb90`), the unit on it takes no damage; it goes when that unit's weapon has technical problems (roll 30) and wears off with the turns: it is made with phase 2 (`0x42fb90`) and the turn start's
    /// `0x42ed60` (see `Glows.swift`) takes the field down when its phase is 1 and counts it down otherwise.
    public struct EnergyField: Sendable, Equatable, Codable {
        public var cell: GridPoint
        public var side: Side
        public var phase: Int = 2
        public static let radius = 0

        public init(cell: GridPoint, side: Side, phase: Int = 2) { self.cell = cell; self.side = side; self.phase = phase }
        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            cell = try values.decode(GridPoint.self, forKey: .cell)
            side = try values.decode(Side.self, forKey: .side)
            phase = try values.decodeIfPresent(Int.self, forKey: .phase) ?? 2   // saves from before the fields wore off
        }
    }

    /// A cell on fire (ground object state 1, `0x42f840`): `phase` 4 is the centre of a flame thrower's mark (the model `A_FIRE1`), 3 its ring (`A_FIRE2`).
    public struct Fire: Sendable, Equatable, Codable {
        public var cell: GridPoint
        public var phase: Int
    }

    /// Whether the direction choice marks a direction as blocked (the overlay `0x418b7d`...`0x418c0a`): the neighbour of `cell` toward `facing` (`0x4308c0`) is in the map and its action points are 10...70, or a unit stands on it (the cell record's word +7 is not 0xffff: a unit, not the map's object), or
    /// a mine lies on it (ground object state 2). Such a mark blinks red (`dir.LIB` +12) in the original.
    public func facingBlocked(from cell: GridPoint, toward facing: Facing) -> Bool {
        let near = cell &+ facing.delta
        guard contains(near) else { return false }
        let index = near.y * width + near.x
        if (10...70).contains(Int(cellPoints[index])) { return true }
        if unit(at: near) != nil { return true }
        return mines.contains { $0.cell == near }
    }

    public static let mineWeapon = 42, sparkWeapon = 43, spiderWeapon = 46, flameWeapon = 40
    public static let spiderTypeID = 24
    static func placesOnCell(weapon id: Int) -> Bool { id == mineWeapon || id == sparkWeapon || id == spiderWeapon }

    /// The cells the unit's weapon can be placed on now: within its range (the distance of `shotDistance`, 1...range), with a clear line (the ray of `LineOfSight`); a mine or a spider needs a free cell without a wall.
    public func placementTargets(for id: Int) -> Set<GridPoint> {
        guard units.indices.contains(id), units[id].isAlive, let from = units[id].position, Self.placesOnCell(weapon: units[id].weaponID),
              let weapon = rules.weapons[units[id].weaponID] else { return [] }
        var cells: Set<GridPoint> = []
        for y in 0..<height {
            for x in 0..<width {
                let cell = GridPoint(x, y)
                let delta = cell &- from
                let distance = Int(Double(delta.x * delta.x + delta.y * delta.y).squareRoot())
                guard cell != from, distance >= weapon.rangeMin, distance <= weapon.rangeMax, delay(at: cell) < 255 else { continue }
                if weapon.id != Self.sparkWeapon, unit(at: cell) != nil { continue }
                if !objectHeights.isEmpty {
                    let z = aimHeight(of: units[id]) + floorHeight(at: from)
                    guard lineCover(from: from, z1: z, to: cell, z2: floorHeight(at: cell) + 800, single: false) < 255 else { continue }
                } else if cover(from: from, to: cell) == nil { continue }
                cells.insert(cell)
            }
        }
        return cells
    }

    /// The cells the Flame Thrower's second mode (weapon 40) marks with the flame (cell type 35, `mp1` 20): `0x42ff30`'s case `0x430077` takes every cell whose terrain class (`+0x0d`) is 0, 1, 6 or 8 (undefined, free place, poison,
    /// ladder: not a wall, a hole, debris or an enormous obstacle) and that passes the reach test `0x46a4e0`:
    /// * a unit on the cell of the types 61 or 35 (`+0x4c`) is no target;
    /// * the distance is the cells' distance cut down to a whole number, one less for a large attacker (`[0x51c09b]` is 1), and `|difference| / 2,400` more when the cell's floor lies more than 2,400 *above* the attacker's;
    /// * it may not exceed the weapon's longest range (no shortest range is asked);
    /// * the line from the attacker's aim height on his floor (`0x47ad30`) to the **floor of the cell itself** must have no cover at all (`0x46c460`: the two rays, the single ray for the computer; a result of 0).
    /// The attacker's own cell passes too. *Only the mark is made so far:* a shot at a marked cell with no unit on it is not an order the project knows.
    public func flameTargets(for id: Int) -> Set<GridPoint> {
        guard units.indices.contains(id), units[id].isAlive, units[id].weaponID == Self.flameWeapon, let from = units[id].position,
              let weapon = rules.weapons[units[id].weaponID] else { return [] }
        let large = rules.unitTypes[units[id].typeID]?.size == 1
        var cells: Set<GridPoint> = []
        for y in 0..<height {
            for x in 0..<width {
                let cell = GridPoint(x, y)
                guard [0, 1, 6, 8].contains(Int(terrain[y * width + x])) else { continue }
                if let other = unit(at: cell), other.typeID == 61 || other.typeID == 35 { continue }
                let delta = cell &- from
                var distance = Int(Double(delta.x * delta.x + delta.y * delta.y).squareRoot())
                if large { distance -= 1 }
                let difference = abs(floorHeight(at: from) - floorHeight(at: cell))
                if difference > 0x960, floorHeight(at: from) < floorHeight(at: cell) { distance += difference / 0x960 }
                guard distance <= weapon.rangeMax else { continue }
                // (A map without heights, a test field, falls back to the terrain classes' wall test, as `shotCover` does.)
                let cover = objectHeights.isEmpty ? (self.cover(from: from, to: cell) == nil ? 255 : 0)
                    : lineCover(from: from, z1: aimHeight(of: units[id]) + floorHeight(at: from), to: cell, z2: floorHeight(at: cell), single: units[id].owner == .computer)
                guard cover == 0 else { continue }
                cells.insert(cell)
            }
        }
        return cells
    }

    /// Fires the second mode at a cell: costs the weapon's action points and one round of ammunition, turns the unit to the cell and does what the weapon does there.
    public mutating func place(_ id: Int, at cell: GridPoint, using generator: inout some RandomNumberGenerator) throws {
        guard phase == .playing else { throw Failure.wrongPhase }
        guard units.indices.contains(id), units[id].isHuman, side == .human else { throw Failure.notYourUnit(id) }
        guard placementTargets(for: id).contains(cell), let weapon = rules.weapons[units[id].weaponID], let from = units[id].position else { throw AttackFailure.outOfRange }
        guard units[id].ammunition > 0 else { throw AttackFailure.noAmmunition }
        guard units[id].actionPoints >= weapon.actionPoints else { throw AttackFailure.notEnoughActionPoints }
        units[id].facing = Facing.nearest(to: cell &- from)
        units[id].actionPoints -= weapon.actionPoints
        if units[id].ammunition != 255 { units[id].ammunition -= 1 }
        switch weapon.id {
        case Self.mineWeapon:
            mines.append(Mine(cell: cell, side: side))
            eventLog.append("\(units[id].name) lays a mine")
        case Self.spiderWeapon:
            let spider = rules.unitTypes[Self.spiderTypeID]
            guard let slot = freeRecord() else { break }
            var combatant = Combatant(id: slot, name: spider?.name ?? "Spider", typeID: Self.spiderTypeID, owner: units[id].owner, position: cell, facing: units[id].facing,
                                      maxActionPoints: spider?.movementPoints ?? 10, actionPoints: 0, hitPoints: spider?.hitPoints ?? 1, maxHitPoints: spider?.hitPoints ?? 1,
                                      weaponID: spider?.defaultWeapon ?? 17, ammunition: 255, frontArmour: 0, rearArmour: 0, firePoints: 255, equipment: [])
            combatant.movementBase = spider?.movementPoints ?? 10
            combatant.awake = true
            store(combatant)
            eventLog.append("\(units[id].name) launches a spider")
        default:
            fields.append(EnergyField(cell: cell, side: side))
            happenings.append(.shielded(cell: cell))
            // "Revitalizes exhausted units" (the manual): the soldier on the cell gets his fighting strength back and his points for the turn.
            if let index = units.indices.first(where: { units[$0].isAlive && units[$0].position == cell && units[$0].isHuman }) {
                units[index].firePoints = max(units[index].firePoints, 3)
                refreshLimits(of: index)
                units[index].actionPoints = max(units[index].actionPoints, units[index].maxActionPoints)
            }
            eventLog.append("\(units[id].name) raises an energy field")
        }
        fire(.moveUnit(x: from.x, y: from.y, actionPoints: units[id].actionPoints, unit: id))
    }

    /// Whether the unit stands on a shielded cell.
    public func inField(_ id: Int) -> Bool {
        guard let position = units[id].position else { return false }
        return fields.contains { $0.cell == position }
    }

    /// `0x42f840` for the nine cells round a flame thrower's aim (called from the impact table `0x40d962`...: phase 4 for the aim, 3 for the others): a cell that is in the map, of terrain class 0, 1, 6 or 8 and within 1600 of
    /// the aim's height gets a fire, unless it is shielded; a mine there is replaced by the fire (the old object is deleted first, `0x42f8f0`). The fire wears off with the turns (`0x42ed60`, see `Glows.swift`: phase 4 at the aim, 3 round it, one less at every turn start, gone at 1).
    mutating func ignite(around aim: GridPoint, single: Bool = false) {
        let level = objectHeights.count == width * height_ ? objectHeights[aim.y * width + aim.x] : 0
        for dy in -1...1 {
            for dx in -1...1 {
                if single, dx != 0 || dy != 0 { continue }
                let cell = aim &+ GridPoint(dx, dy)
                guard contains(cell), [0, 1, 6, 8].contains(Int(terrain[cell.y * width + cell.x])), !fields.contains(where: { $0.cell == cell }) else { continue }
                if objectHeights.count == width * height_, abs(objectHeights[cell.y * width + cell.x] - level) >= 1600 { continue }
                mines.removeAll { $0.cell == cell }
                fires.removeAll { $0.cell == cell }
                fires.append(Fire(cell: cell, phase: dx == 0 && dy == 0 && !single ? 4 : 3))
            }
        }
    }

    /// A shield on a cell (headless pictures and tests).
    public mutating func addShield(at cell: GridPoint) { fields.append(EnergyField(cell: cell, side: .human)) }

    /// The cells of a path up to and including the first with a mine under it (`0x46d8a0`: the step onto a mine ends the walk), for a unit that may step on mines (the computer's).
    private var height_: Int { self.height }

    func pathStoppingAtMine(_ path: [GridPoint]) -> [GridPoint] {
        guard let index = path.firstIndex(where: { cell in mines.contains { $0.cell == cell } }) else { return path }
        return Array(path.prefix(index + 1))
    }

    /// A unit has ended a walk on `cells`: a mine under the last of them goes off (the walk was cut there by `pathStoppingAtMine`; for the jet pack the landing cell is the only one).
    mutating func triggerMines<G: RandomNumberGenerator>(of id: Int, along cells: [GridPoint], using generator: inout G) {
        for cell in cells {
            guard units[id].isAlive, let index = mines.firstIndex(where: { $0.cell == cell && ($0.side == nil || ($0.side == .human) != units[id].isHuman) }) else { continue }
            let mine = mines.remove(at: index)
            if mine.side == nil {
                detonate(at: cell, by: id, using: &generator)
            } else if let weapon = rules.weapons[37] {
                let result = hit(id, by: id, weapon: weapon, damage: weapon.damage, paralysing: false, directionless: true, using: &generator)
                eventLog.append(result.killed ? "\(units[id].name) is killed by a mine" : "\(units[id].name) steps on a mine for \(result.damage)")
                happenings.append(.hurt(unit: id, killed: result.killed, weapon: 37))
            }
        }
    }

    /// `ExecuteBomb` (`0x4702c0`): weapon 36's blast on the cell and its eight neighbours; every unit there takes 30 damage through the damage roll, a unit on a shielded cell none (`inField` in `hit`). No experience goes to anyone.
    mutating func detonate<G: RandomNumberGenerator>(at cell: GridPoint, by id: Int, using generator: inout G) {
        guard let weapon = rules.weapons[36] else { return }
        happenings.append(.blast(cell: cell))   // the shock wave and the fire explosion on the cell
        for target in units.indices where units[target].isAlive {
            guard let position = units[target].position, abs(position.x - cell.x) <= 1, abs(position.y - cell.y) <= 1 else { continue }
            let result = hit(target, by: target, weapon: weapon, damage: 30, paralysing: false, directionless: true, using: &generator)
            eventLog.append(result.killed ? "\(units[target].name) is killed by a mine" : "\(units[target].name) is hit by a mine for \(result.damage)")
            happenings.append(.hurt(unit: target, killed: result.killed, weapon: 36))
        }
    }

    /// `ParaBombs (x, y, w, h, ...)` (`0x470790`, called by `0x442270` with the script's numbers in order): 60 tries at `rand (x, w)` and `rand (y, h)`, i.e. `x + r x w`, `y + r x h`: **an area of w x h cells from (x, y)** (`EngineRandom`; the earlier reading
    /// took the numbers as two corners); a cell free of units, mines and shields, of terrain class 0, 1, 6 or 8, gets a mine (`0x42fa70`).
    public mutating func dropMines<G: RandomNumberGenerator>(x: Int, y: Int, w: Int, h: Int, using generator: inout G) {
        for _ in 0..<60 {
            let cell = GridPoint(EngineRandom.value(x, w, using: &generator), EngineRandom.value(y, h, using: &generator))
            guard contains(cell), unit(at: cell) == nil, !mines.contains(where: { $0.cell == cell }), !fields.contains(where: { $0.cell == cell }),
                  [0, 1, 6, 8].contains(Int(terrain[cell.y * width + cell.x])) else { continue }
            mines.append(Mine(cell: cell, side: nil))
        }
    }

    /// The mine cells a shot can reach now: within the weapon's range with a clear line (`0x418bfc`: a cell without a unit but with a mine is a target like a unit).
    public func mineTargets(for id: Int) -> Set<GridPoint> {
        guard units.indices.contains(id), units[id].isAlive, let from = units[id].position, let weapon = rules.weapons[units[id].weaponID], weapon.damage > 0 || weapon.id == Self.mineWeapon else { return [] }
        var cells: Set<GridPoint> = []
        for mine in mines where mine.cell != from && unit(at: mine.cell) == nil {
            let delta = mine.cell &- from
            let distance = Int(Double(delta.x * delta.x + delta.y * delta.y).squareRoot())
            guard distance >= max(weapon.rangeMin, 1), distance <= weapon.rangeMax else { continue }
            if !objectHeights.isEmpty {
                let z = aimHeight(of: units[id]) + floorHeight(at: from)
                guard lineCover(from: from, z1: z, to: mine.cell, z2: floorHeight(at: mine.cell) + 200, single: false) < 255 else { continue }
            } else if cover(from: from, to: mine.cell) == nil { continue }
            cells.insert(mine.cell)
        }
        return cells
    }

    /// A shot at a mine's cell (`PlayDestroyMineSequence`, `0x46db80`, `mine.wav`): costs what the weapon's shot costs and takes the mine away without a blast.
    public mutating func destroyMine(_ id: Int, at cell: GridPoint) throws {
        guard phase == .playing else { throw Failure.wrongPhase }
        guard units.indices.contains(id), units[id].isHuman, side == .human else { throw Failure.notYourUnit(id) }
        guard mineTargets(for: id).contains(cell), let weapon = rules.weapons[units[id].weaponID], let from = units[id].position else { throw AttackFailure.outOfRange }
        guard units[id].ammunition > 0 else { throw AttackFailure.noAmmunition }
        guard units[id].actionPoints >= weapon.actionPoints else { throw AttackFailure.notEnoughActionPoints }
        units[id].facing = Facing.nearest(to: cell &- from)
        units[id].actionPoints -= weapon.actionPoints
        if units[id].ammunition != 255 { units[id].ammunition -= 1 }
        mines.removeAll { $0.cell == cell }
        eventLog.append("\(units[id].name) destroys a mine")
        happenings.append(.defused(cell: cell))
        fire(.moveUnit(x: from.x, y: from.y, actionPoints: units[id].actionPoints, unit: id))
    }
}
