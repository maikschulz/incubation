import Foundation

/// The result of one shot.
public struct AttackResult: Sendable, Equatable {
    /// The chance to hit in percent that applied.
    public let hitChance: Int
    public let hit: Bool
    /// Hit points taken off (after armour), 0 on a miss or when armour absorbed it all.
    public let damage: Int
    public let defenderKilled: Bool
}

/// A shot that could be taken now.
public struct AttackPreview: Sendable, Equatable {
    /// Distance in cells as the game measures it.
    public let distance: Int
    /// Chance to hit in percent (0...100).
    public let hitChance: Int
    public let actionPointCost: Int
}

extension GameState {
    public enum AttackFailure: Error, Equatable, CustomStringConvertible {
        case notAvailable
        case outOfRange
        case lineBlocked
        case noAmmunition
        case weaponTooHot
        case notEnoughActionPoints

        public var description: String {
            switch self {
            case .notAvailable: "cannot attack that"
            case .outOfRange: "out of range"
            case .lineBlocked: "the line of fire is blocked"
            case .noAmmunition: "no ammunition"
            case .weaponTooHot: "the weapon runs hot"
            case .notEnoughActionPoints: "not enough action points"
            }
        }
    }

    // MARK: Geometry

    /// The distance the game uses for range: the Euclidean distance between the cells, truncated, one less
    /// for each large unit (`Info.lcl` "Size 1": those need weapons with range 2). From `aGetHitProbability`
    /// in the original executable.
    func shotDistance(from attacker: Combatant, to defender: Combatant) -> Int? {
        guard let a = attacker.position, let d = defender.position else { return nil }
        let delta = d &- a
        var distance = Int(Double(delta.x * delta.x + delta.y * delta.y).squareRoot())
        for unit in [attacker, defender] where rules.unitTypes[unit.typeID]?.size == 1 { distance -= 1 }
        return distance
    }

    /// The cells strictly between two cells on the straight line, by stepping along the longer axis.
    func cellsBetween(_ a: GridPoint, _ b: GridPoint) -> [GridPoint] {
        let delta = b &- a
        let steps = max(abs(delta.x), abs(delta.y))
        guard steps > 1 else { return [] }
        return (1..<steps).map { i in
            GridPoint(a.x + Int((Double(delta.x * i) / Double(steps)).rounded()), a.y + Int((Double(delta.y * i) / Double(steps)).rounded()))
        }
    }

    /// Cover along the line of fire in percent: the largest cover of any cell in between (the terrain classes'
    /// `cover`, 40 for an enormous obstacle); nil when the line is blocked by a wall (cover 255).
    ///
    /// *Approximation.* The game traces floating-point rays through its 3D scene (sampling at 0.4 and 0.6 of
    /// the way along), which is not reproduced here.
    func cover(from a: GridPoint, to b: GridPoint) -> Int? {
        var worst = 0
        for cell in cellsBetween(a, b) {
            guard contains(cell) else { continue }
            let cover = coverValue(at: cell)
            if cover >= 255 { return nil }
            worst = max(worst, cover)
        }
        return worst
    }

    func coverValue(at point: GridPoint) -> Int {
        rules.terrainClasses[Int(terrain[point.y * width + point.x])]?.cover ?? 0
    }

    // MARK: Hit chance and damage

    /// Whether the weapon can be fired now and with what chance, nil if not (out of range, line blocked).
    public func attackPreview(attacker id: Int, target targetID: Int) -> AttackPreview? {
        guard units.indices.contains(id), units.indices.contains(targetID), id != targetID else { return nil }
        let attacker = units[id], defender = units[targetID]
        guard attacker.isAlive, defender.isAlive, let from = attacker.position, let to = defender.position,
              attacker.owner != defender.owner,
              let distance = shotDistance(from: attacker, to: defender),
              let weapon = effectiveWeapon(of: attacker, atDistance: distance), weapon.rangeMax > 0,
              distance >= weapon.rangeMin, distance <= weapon.rangeMax,
              let cover = cover(from: from, to: to) else { return nil }

        // Accuracy X: the weapon's (capped at 100), doubled by a Target System (equipment 5).
        var accuracy = min(weapon.accuracy, 100)
        if accuracy < 100, attacker.equipment.contains(5) { accuracy = min(accuracy * 2, 100) }
        // A linear fall-off over the weapon's range: 100 - ((101 - X) / range) * distance.
        let chance = 100 - ((101 - accuracy) / weapon.rangeMax) * distance - cover
        return AttackPreview(distance: distance, hitChance: max(0, min(100, chance)), actionPointCost: weapon.actionPoints)
    }

    /// The weapon actually used at a distance: weapons with special 1 turn into the weapon named by their
    /// parameter in close combat (the bayonet of the assault rifle and the Advanced Combat Gun, `Info.lcl`).
    func effectiveWeapon(of unit: Combatant, atDistance distance: Int) -> GameRules.Weapon? {
        guard let weapon = rules.weapons[unit.weaponID] else { return nil }
        if weapon.special == 1, distance <= 1, let close = rules.weapons[weapon.parameter] { return close }
        return weapon
    }

    /// Fires `attacker`'s weapon at `target`. The attacker turns to face the target first.
    @discardableResult
    public mutating func attack<G: RandomNumberGenerator>(_ id: Int, target targetID: Int, using generator: inout G) throws -> AttackResult {
        guard phase == .playing else { throw Failure.wrongPhase }
        guard units.indices.contains(id), units[id].isHuman, side == .human else { throw Failure.notYourUnit(id) }
        return try shoot(id, at: targetID, using: &generator)
    }

    /// One shot by any unit, whichever side; the checks for whose turn it is are the callers'.
    mutating func shoot<G: RandomNumberGenerator>(_ id: Int, at targetID: Int, using generator: inout G) throws -> AttackResult {
        guard units.indices.contains(id), units.indices.contains(targetID), units[targetID].isAlive, units[id].owner != units[targetID].owner else { throw AttackFailure.notAvailable }
        guard rules.weapons[units[id].weaponID] != nil else { throw AttackFailure.notAvailable }
        guard let preview = attackPreview(attacker: id, target: targetID) else {
            // Distinguish the two reasons for the message.
            if let attackerCell = units[id].position, let targetCell = units[targetID].position,
               cover(from: attackerCell, to: targetCell) == nil { throw AttackFailure.lineBlocked }
            throw AttackFailure.outOfRange
        }
        let distance = shotDistance(from: units[id], to: units[targetID]) ?? 0
        guard let weapon = effectiveWeapon(of: units[id], atDistance: distance) else { throw AttackFailure.notAvailable }
        let usesAmmunition = weapon.id == units[id].weaponID   // the close-combat weapon (a bayonet) uses none
        guard !usesAmmunition || units[id].ammunition > 0 else { throw AttackFailure.noAmmunition }
        // A Cooler (record byte +0x34) doubles the limit (`0x475340`).
        let heatLimit = usesAmmunition ? rules.weapons[units[id].weaponID].flatMap { $0.heat == 255 ? nil : ($0.heat * (units[id].equipment.contains(Loadout.Item.cooler) ? 2 : 1)) } : nil
        // A weapon at its heat limit cannot fire until it has cooled (the computer's attack test at 0x46cd84; assumed for the player too).
        guard heatLimit == nil || units[id].heat < heatLimit! else { throw AttackFailure.weaponTooHot }
        guard units[id].actionPoints >= preview.actionPointCost else { throw AttackFailure.notEnoughActionPoints }

        if let from = units[id].position, let to = units[targetID].position {
            let direction = Facing.nearest(to: to &- from)
            units[id].facing = direction
        }
        units[id].actionPoints -= preview.actionPointCost
        if usesAmmunition, units[id].ammunition != 255 { units[id].ammunition -= 1 }
        // Every shot heats the weapon by one up to its limit (0x46c2b7).
        if let heatLimit, units[id].heat < heatLimit { units[id].heat += 1 }
        func alert() {
            guard usesAmmunition, units[id].isAlive else { return }
            // Out of ammunition first, then the heat (0x46d090).
            if units[id].ammunition == 0 { happenings.append(.weaponAlert(unit: id, hot: false)) }
            else if let heatLimit, units[id].heat == heatLimit { happenings.append(.weaponAlert(unit: id, hot: true)) }
        }

        // The game's own roll is not known; a shot hits when a roll of 1...100 is within the chance.
        let melee = weapon.id != units[id].weaponID
        guard Int.random(in: 1...100, using: &generator) <= preview.hitChance else {
            happenings.append(.shot(attacker: id, target: targetID, hit: false, killed: false, melee: melee, weapon: weapon.id))
            alert()
            if let cell = units[targetID].position { fire(.attack(x: cell.x, y: cell.y)) }
            return AttackResult(hitChance: preview.hitChance, hit: false, damage: 0, defenderKilled: false)
        }
        var dealt = Self.resolveDamage(weapon: weapon, attacker: units[id], defender: units[targetID], rules: rules, difficulty: difficulty, using: &generator)
        // A damage absorber takes a hit that would do damage and wears down by one point (`0x46bd8a`).
        if (dealt.damage > 0 || dealt.killed), units[targetID].absorberPoints > 0 {
            units[targetID].absorberPoints -= 1
            dealt.damage = 0; dealt.killed = false
        }
        var killed = false
        if dealt.damage > 0, units[targetID].isHuman, units[targetID].firePoints > 0, units[targetID].firePoints < 255 {
            // Each injury lowers fighting strength (manual 7.5); at 0 and 1 it also cuts action points.
            units[targetID].firePoints -= 1
            refreshLimits(of: targetID)
        }
        if dealt.killed || (dealt.damage > 0 && units[targetID].hitPoints - dealt.damage <= 0) {
            units[targetID].hitPoints = 0
            killed = true
        } else {
            units[targetID].hitPoints -= dealt.damage
        }
        let scoreBefore = units[id].skillBase + units[id].experience
        let experience = killed ? credit(kill: targetID, to: id) : 0
        let levels = (units[id].skillBase + units[id].experience) / 6 - scoreBefore / 6
        happenings.append(.shot(attacker: id, target: targetID, hit: true, killed: killed, melee: melee, weapon: weapon.id, experience: experience, levels: levels))
        alert()
        if killed { detonate(targetID, credit: id, using: &generator) }
        if let cell = units[targetID].position { fire(.attack(x: cell.x, y: cell.y)) }
        return AttackResult(hitChance: preview.hitChance, hit: true, damage: dealt.damage, defenderKilled: killed)
    }

    /// A soldier gets the kill of an enemy (not of a barrel, a case or one of his own): his count and the experience of its kind go up. *Assumed:* a blast
    /// counts for the soldier whose shot set it off.
    /// Returns the experience points the kill gave.
    @discardableResult
    mutating func credit(kill victim: Int, to shooter: Int) -> Int {
        guard units[shooter].isHuman, !units[victim].isHuman, units[victim].owner == .computer else { return 0 }
        units[shooter].kills += 1
        let points = rules.unitTypes[units[victim].typeID]?.experience ?? 0
        units[shooter].experience += points
        return points
    }

    /// The blast of an exploding barrel: raw damage 30 (`0x4702c0` passes 0x1e to the damage function `0x46c960` for every unit on
    /// a neighbouring cell), an explosive hit like any other, so armour and the special rules apply (and a barrel or case beside
    /// it dies at once). The original marks the eight cells around a special 12 unit when it is destroyed.
    static let explosion = GameRules.Weapon(id: -1, name: "Explosion", rangeMin: 1, rangeMax: 1, accuracy: 100, damage: 30, defenseModifier: 0,
                                            requirement: Skills(), actionPoints: 0, type: 2, techLevel: 0, ammunition: 255, heat: 0, cost: 0,
                                            special: 0, parameter: 0)

    /// A destroyed unit of special 12 or 16 attacks the cells around it. Other barrels and cases there go off in turn.
    mutating func detonate<G: RandomNumberGenerator>(_ id: Int, credit shooter: Int? = nil, using generator: inout G) {
        guard let cell = units[id].position, let special = rules.unitTypes[units[id].typeID]?.special, special == 12 || special == 16 else { return }
        eventLog.append("\(units[id].name) explodes")
        for dy in -1...1 {
            for dx in -1...1 where dx != 0 || dy != 0 {
                let neighbour = cell &+ GridPoint(dx, dy)
                guard contains(neighbour), let victim = units.firstIndex(where: { $0.isAlive && $0.position == neighbour }) else { continue }
                guard units[victim].typeID != 35 else { continue }   // concrete blocks take nothing
                let dealt = Self.resolveDamage(weapon: Self.explosion, attacker: units[id], defender: units[victim], rules: rules, difficulty: difficulty, using: &generator)
                if dealt.killed || units[victim].hitPoints - dealt.damage <= 0 {
                    units[victim].hitPoints = 0
                } else {
                    units[victim].hitPoints -= dealt.damage
                    if dealt.damage > 0, units[victim].isHuman, units[victim].firePoints > 0, units[victim].firePoints < 255 {
                        units[victim].firePoints -= 1
                        refreshLimits(of: victim)
                    }
                }
                if !units[victim].isAlive {
                    if let shooter { credit(kill: victim, to: shooter) }
                    detonate(victim, credit: shooter, using: &generator)
                }
            }
        }
    }

    /// Damage of one hit, from the defender's side of the original code (`0x46c960`):
    ///   * (the roll's top is widened by the difficulty setting 0, 1 or 2, as in the original;)
    ///   * base damage 254 means "force" two hit points; otherwise a roll in [(d + 1) / 2, d];
    ///   * defenders with fire points 0 or 1 take extra rolls of 0...d+1 (two, one);
    ///   * armour (front, or rear when the attacker faces within 45 degrees of the defender's own facing)
    ///     takes a roll in [a / 2, a] off the damage;
    ///   * concrete blocks (type 35) take nothing, "only explosive or energy" units (special 10) take
    ///     damage only from weapon types 2 and 3, and special 12/13 units die on any hit.
    static func resolveDamage<G: RandomNumberGenerator>(weapon: GameRules.Weapon, attacker: Combatant, defender: Combatant,
                                                        rules: GameRules, difficulty: Int = 0, using generator: inout G) -> (damage: Int, killed: Bool) {
        guard defender.typeID != 35 else { return (0, false) }
        let special = rules.unitTypes[defender.typeID]?.special ?? 0
        if special == 10, weapon.type != 2, weapon.type != 3 { return (0, false) }
        if special == 12 || special == 13 { return (defender.hitPoints, true) }

        let raw = weapon.damage
        if raw == 254 { return (2, false) }
        var damage = Int.random(in: ((raw + 1) / 2)...max((raw + 1) / 2, raw + difficulty), using: &generator)
        switch defender.firePoints {
        case 0:
            damage += Int.random(in: 0...(raw + 1), using: &generator)
            damage += Int.random(in: 0...(raw + 1), using: &generator)
        case 1:
            damage += Int.random(in: 0...(raw + 1), using: &generator)
        default: break
        }

        let fromBehind = attacker.facing.isWithinOneStep(of: defender.facing)
        let armour = fromBehind ? defender.rearArmour : defender.frontArmour
        let absorbed = armour > 0 ? Int.random(in: (armour / 2)...armour, using: &generator) : 0
        damage = absorbed > damage ? 0 : damage - absorbed
        return (damage, false)
    }
}

extension Facing {
    /// The facing closest to a direction vector.
    public static func nearest(to vector: GridPoint) -> Facing {
        guard vector != .zero else { return .north }
        let angle = atan2(Double(vector.x), Double(vector.y))   // 0 = north, clockwise
        let steps = Int((angle / (Double.pi / 4)).rounded())
        return Facing(rawValue: (steps % 8 + 8) % 8)!
    }

    /// True when the facings are equal or neighbours (45 degrees apart).
    public func isWithinOneStep(of other: Facing) -> Bool {
        let difference = abs(rawValue - other.rawValue)
        return difference <= 1 || difference == 7
    }
}
