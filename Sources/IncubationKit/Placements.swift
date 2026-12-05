import Foundation

/// The second modes that act on a cell instead of on a unit: the Mine Thrower's mines (weapon 42), the Enhanced Mine Thrower's spider (46) and the Plasma Gun's energy field (43).
///
/// *From the manual, not from the executable:* the executable has the strike lists of these weapons (a shot without damage, `AreaOfEffect`) but no code that lays a mine, makes a spider or raises a field was found (see "Weapon modes and area weapons"). The manual says:
/// the Mine Thrower's mode B is "exact placement of mines"; the Enhanced Mine Thrower's mode B "shoots a small robotic spider that you control in subsequent turns until detonating it"; the Plasma Gun's mode B "can blanket an entire squad with an energy
/// field that shields them from all manner of attack and revitalizes exhausted units. The units inside the energy field cannot move, but they can fire their weapons." The sizes and the durations below are guesses.
extension GameState {
    /// A mine on a cell: the first enemy that steps on it takes the Mine's damage (weapon 37: 5, an explosive hit) and it is gone.
    public struct Mine: Sendable, Equatable, Codable {
        public var cell: GridPoint
        public var side: Side
    }

    /// An energy field: the units of its side within `radius` cells of its centre take no damage and cannot move, until the side's next turn begins.
    public struct EnergyField: Sendable, Equatable, Codable {
        public var cell: GridPoint
        public var side: Side
        public var until: Int
        /// *A guess:* two cells all round (a 5 x 5 block, "an entire squad").
        public static let radius = 2
    }

    public static let mineWeapon = 42, sparkWeapon = 43, spiderWeapon = 46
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
            var combatant = Combatant(id: units.count, name: spider?.name ?? "Spider", typeID: Self.spiderTypeID, owner: units[id].owner, position: cell, facing: units[id].facing,
                                      maxActionPoints: spider?.movementPoints ?? 10, actionPoints: 0, hitPoints: spider?.hitPoints ?? 1, maxHitPoints: spider?.hitPoints ?? 1,
                                      weaponID: spider?.defaultWeapon ?? 17, ammunition: 255, frontArmour: 0, rearArmour: 0, firePoints: 255, equipment: [])
            combatant.movementBase = spider?.movementPoints ?? 10
            combatant.awake = true
            units.append(combatant)
            eventLog.append("\(units[id].name) launches a spider")
        default:
            fields.append(EnergyField(cell: cell, side: side, until: turn))
            // "Revitalizes exhausted units": the soldiers inside get their fighting strength back and their points for the turn.
            for index in units.indices where units[index].isAlive && units[index].owner == units[id].owner && inField(index) && index != id {
                units[index].firePoints = max(units[index].firePoints, 3)
                refreshLimits(of: index)
                units[index].actionPoints = max(units[index].actionPoints, units[index].maxActionPoints)
            }
            eventLog.append("\(units[id].name) raises an energy field")
        }
        fire(.moveUnit(x: from.x, y: from.y, actionPoints: units[id].actionPoints, unit: id))
    }

    /// Whether the unit stands in an energy field of its own side.
    public func inField(_ id: Int) -> Bool {
        guard let position = units[id].position else { return false }
        return fields.contains { field in
            (field.side == .human) == units[id].isHuman && max(abs(field.cell.x - position.x), abs(field.cell.y - position.y)) <= EnergyField.radius
        }
    }

    /// A unit walks over cells: every enemy mine on one goes off under it (damage of the Mine, weapon 37, once) and is gone; the walk ends there if it dies.
    mutating func triggerMines<G: RandomNumberGenerator>(of id: Int, along cells: [GridPoint], using generator: inout G) {
        guard let weapon = rules.weapons[37] else { return }
        for cell in cells {
            guard units[id].isAlive, let index = mines.firstIndex(where: { $0.cell == cell && ($0.side == .human) != units[id].isHuman }) else { continue }
            mines.remove(at: index)
            let result = hit(id, by: id, weapon: weapon, damage: weapon.damage, paralysing: false, using: &generator)
            eventLog.append(result.killed ? "\(units[id].name) is killed by a mine" : "\(units[id].name) steps on a mine for \(result.damage)")
            happenings.append(.hurt(unit: id, killed: result.killed, weapon: 37))
        }
    }
}
