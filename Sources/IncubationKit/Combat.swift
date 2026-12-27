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

    /// The picture of the target reticle (`mp.LIB` 43...47) the hit chance earns, or nil when there is none: the executable's marking of the targets (`0x42ff30`, the default case `0x4302c0`...`0x430328`) gives a unit the cell type
    /// 30 for a chance of 1...20, 31 for 21...50, 32 for 51...70, 33 for 71...90 and 34 above (the overlay draws 43 plus that); a chance of 0 is not marked at all.
    public var reticle: Int? {
        switch hitChance {
        case ..<1: return nil
        case ...20: return 43
        case ...50: return 44
        case ...70: return 45
        case ...90: return 46
        default: return 47
        }
    }
}

extension GameState {
    public enum AttackFailure: Error, Equatable, CustomStringConvertible {
        case notAvailable
        case outOfRange
        case lineBlocked
        case noAmmunition
        case weaponJammed
        case technicalProblems
        case notEnoughActionPoints
        case inPanic

        public var description: String {
            switch self {
            case .notAvailable: "cannot attack that"
            case .outOfRange: "out of range"
            case .lineBlocked: "the line of fire is blocked"
            case .noAmmunition: "no ammunition"
            case .weaponJammed: "the weapon is out of order"
            case .technicalProblems: "technical problems with the weapon"
            case .notEnoughActionPoints: "not enough action points"
            case .inPanic: "in panic"
            }
        }
    }

    // MARK: Geometry

    /// The distance the game uses for range: the Euclidean distance between the cells, truncated, one less
    /// for each large unit (`Info.lcl` "Size 1": those need weapons with range 2). From `aGetHitProbability`
    /// in the original executable.
    /// Where a shot at `defender` is aimed: its cell, except for a weapon of special 6 (the Spore Cannon: `0x46a2b3`, `0x4302a8`), which aims at the cell the defender stood on when its side's turn began (`+0x51`/`+0x52`). The range, the line,
    /// the heights and the AI's attack map (`0x42ff30`) all use that cell, and the computer's shot lands there (see `shoot`).
    func aimedPosition(of defender: Combatant, by attacker: Combatant) -> GridPoint? {
        guard rules.weapons[attacker.weaponID]?.special == 6 else { return defender.position }
        return defender.turnStart ?? defender.position
    }

    func shotDistance(from attacker: Combatant, to defender: Combatant) -> Int? {
        guard let a = attacker.position, let d = aimedPosition(of: defender, by: attacker) else { return nil }
        let delta = d &- a
        var distance = Int(Double(delta.x * delta.x + delta.y * delta.y).squareRoot())
        for unit in [attacker, defender] where rules.unitTypes[unit.typeID]?.size == 1 { distance -= 1 }
        // Two cells next to each other (distance 1) at heights more than 2,400 apart count as farther: `|difference| x 0x1b4e81b5 >> 40` and one more (`0x46a33f`).
        let difference = abs(floorHeight(at: a) - floorHeight(at: d))
        if distance == 1, difference > 0x960 { distance = Int((Int64(difference) * 0x1b4e_81b5) >> 40) + 1 }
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
    /// The wall test of the terrain classes, for a map without a height table (the test fields). Real maps use the executable's ray (`LineOfSight`).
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

    /// Why the unit has no marks at all (no reticle, no weapon mark), or nil when the attack map goes on to the targets. A press fires only on a marked cell (`0x471740`...`0x471758`), so it fires nothing either.
    /// The tests at the head of `0x42ff30`, before any target is looked at, in its order: a fighting strength (+0x19) of 1 or 0 (in panic); a weapon out of order (+0x40) or empty, unless it has a close-combat weapon
    /// (special 1), which then stands in for it; fewer action points (+0x15) than that weapon costs (`+0x3c`), whatever a shot at an adjacent target would cost; less ammunition than its mode asks for (`+0x41`).
    public func markRefusal(of id: Int) -> AttackFailure? {
        guard units.indices.contains(id), units[id].isAlive, var weapon = rules.weapons[units[id].weaponID] else { return .notAvailable }
        let unit = units[id]
        if unit.firePoints <= 1 { return .inPanic }
        if unit.weaponStatus != 0 || unit.ammunition == 0 {
            guard weapon.special == 1, let close = rules.weapons[weapon.parameter] else { return unit.weaponStatus != 0 ? .weaponJammed : .noAmmunition }
            weapon = close
        }
        if unit.actionPoints < weapon.actionPoints { return .notEnoughActionPoints }
        if weapon.ammunition != 255, unit.ammunition < rules.weaponModeAmmunition[weapon.id] ?? 0 { return .noAmmunition }
        return nil
    }

    /// Whether the weapon can be fired now and with what chance, nil if not (out of range, line blocked).
    public func attackPreview(attacker id: Int, target targetID: Int) -> AttackPreview? {
        // The attack map (`0x430178`, `0x42ff30`), which marks what can be shot at, leaves a concrete block (type 35, `0x4301ee`) and the Norc'Yn's body (type 61, `0x4301e6`) out: they get no reticle, and a press
        // fires only on a cell that has one (`0x471740`...`0x471758`), so no shot is aimed at them. A blast that reaches one still asks `shotPreview`.
        guard units.indices.contains(id), units.indices.contains(targetID), units[targetID].typeID != 35, units[targetID].typeID != 61,
              marks(weapon: units[id].weaponID, units[targetID]) else { return nil }
        return shotPreview(attacker: id, target: targetID)
    }

    /// The two laser modes leave targets out of the attack map (`0x43021b`...`0x430276`); the shot test `0x46a270` does not ask. The paralysing beam (weapon 45) marks no machine (species 3). The take-over (weapon 47) marks only a target with
    /// fewer than 4 hit points that is neither large (size 1) nor inorganic (species 2: a barrel, a case).
    private func marks(weapon id: Int, _ target: Combatant) -> Bool {
        let type = rules.unitTypes[target.typeID]
        switch id {
        case 45: return type?.species != 3
        case 47: return target.hitPoints < 4 && type?.size != 1 && type?.species != 2
        default: return true
        }
    }

    /// The shot test itself (`0x46a270`), for any unit on a cell.
    func shotPreview(attacker id: Int, target targetID: Int) -> AttackPreview? {
        guard units.indices.contains(id), units.indices.contains(targetID), id != targetID else { return nil }
        let attacker = units[id], defender = units[targetID]
        guard !Self.placesOnCell(weapon: attacker.weaponID) else { return nil }   // mines, the spider and the field are placed on a cell (`place`)
        guard attacker.isAlive, defender.isAlive, attacker.position != nil, defender.position != nil,
              attacker.owner != defender.owner,
              let distance = shotDistance(from: attacker, to: defender),
              let weapon = markedWeapon(of: attacker), weapon.rangeMax > 0,
              distance >= weapon.rangeMin, distance <= weapon.rangeMax,
              shotCover(attacker: id, target: targetID) == 0 else { return nil }

        // A shot with any cover at all is no shot (`0x46a48a`: a chance under the cover's 254 or 255 gives 0).
        return AttackPreview(distance: distance, hitChance: hitChance(of: id, weapon: weapon, distance: distance), actionPointCost: weapon.actionPoints)
    }

    /// The range formula of `0x46a270`. Accuracy X: the weapon's (capped at 100), doubled by a Target System (equipment 5); a linear fall-off over the weapon's range: 100 - ((101 - X) / range) * distance.
    func hitChance(of id: Int, weapon: GameRules.Weapon, distance: Int) -> Int {
        var accuracy = min(weapon.accuracy, 100)
        if accuracy < 100, units[id].equipment.contains(5) { accuracy = min(accuracy * 2, 100) }
        return max(0, min(100, 100 - ((101 - accuracy) / max(weapon.rangeMax, 1)) * distance))
    }

    /// The weapon the attack map and the defenders' test judge (`0x42ff7b`; the third argument of `0x46a270`): the unit's own, and its close-combat weapon (special 1: the bayonet the parameter names) only when it is jammed or out
    /// of ammunition. So the chance shown next to an alien is the rifle's.
    func markedWeapon(of unit: Combatant) -> GameRules.Weapon? {
        guard let weapon = rules.weapons[unit.weaponID] else { return nil }
        if weapon.special == 1, unit.weaponStatus != 0 || unit.ammunition == 0, let close = rules.weapons[weapon.parameter] { return close }
        return weapon
    }

    /// The weapon the shot itself uses (`0x46f7e0`, which the shot core runs before every shot, `0x46b5c7`): a weapon of special 1 becomes the one its parameter names when the target is one cell away (`0x44ae10`, less one for each
    /// large unit) and the floors under the two are less than 2,560 apart (`0x46fa8c`); the shot's end puts it back.
    func shotWeapon(of unit: Combatant, at victim: Combatant) -> GameRules.Weapon? {
        guard let weapon = rules.weapons[unit.weaponID] else { return nil }
        guard weapon.special == 1, let close = rules.weapons[weapon.parameter], let a = unit.position, let b = victim.position else { return weapon }
        let delta = b &- a
        var distance = Int(Double(delta.x * delta.x + delta.y * delta.y).squareRoot())
        for one in [unit, victim] where rules.unitTypes[one.typeID]?.size == 1 { distance -= 1 }
        return distance == 1 && abs(floorHeight(at: a) - floorHeight(at: b)) < 2560 ? close : weapon
    }

    /// Fires `attacker`'s weapon at `target`. The attacker turns to face the target first.
    @discardableResult
    public mutating func attack<G: RandomNumberGenerator>(_ id: Int, target targetID: Int, using generator: inout G) throws -> AttackResult {
        guard phase == .playing else { throw Failure.wrongPhase }
        guard units.indices.contains(id), units[id].isHuman, side == .human else { throw Failure.notYourUnit(id) }
        if let refusal = markRefusal(of: id) { throw refusal }
        let result = try shoot(id, at: targetID, using: &generator)
        reactionFire(against: id, using: &generator)   // `0x473224`: the defenders of the other side answer a shot as they answer a move
        return result
    }

    /// Fires the Flame Thrower's second mode (weapon 40) at a marked cell (`flameTargets`) that holds no unit: the marks are the cells the weapon reaches whatever stands there, and a shot at one is the same attack with no aimed target, every unit
    /// on the cells it reaches taking its own roll (`0x46b458`). Its fires follow (`ignite`). The shot's target in the happenings is the cell, coded by `Self.cellTarget`.
    @discardableResult
    public mutating func attack<G: RandomNumberGenerator>(_ id: Int, atCell cell: GridPoint, using generator: inout G) throws -> Int {
        guard phase == .playing else { throw Failure.wrongPhase }
        guard units.indices.contains(id), units[id].isHuman, side == .human else { throw Failure.notYourUnit(id) }
        if let refusal = markRefusal(of: id) { throw refusal }
        guard flameTargets(for: id).contains(cell), let weapon = rules.weapons[units[id].weaponID], let from = units[id].position else { throw AttackFailure.notAvailable }
        let limit = heatLimit(of: id)
        try rollWeaponMalfunction(of: id, limit: limit, using: &generator)
        units[id].facing = Facing.nearest(to: cell &- from)
        units[id].actionPoints -= weapon.actionPoints
        units[id].acted = true
        if units[id].ammunition != 255 { units[id].ammunition -= 1 }
        if let limit, units[id].heat < limit { units[id].heat += 1 }
        let scoreBefore = units[id].skillBase + units[id].experience
        var experience = 0, others: [(unit: Int, killed: Bool)] = [], numbers: [(cell: GridPoint, kind: DamageNumber)] = [], blasts: [Happening] = []
        var survivors: [Int] = []
        for strike in strikes(weapon: weapon.id, attacker: id, target: cell, using: &generator) {
            guard contains(strike.cell), let victim = units.firstIndex(where: { $0.isAlive && $0.position == strike.cell }), victim != id else { continue }
            let chance = rollChance(attacker: id, victim: victim, weapon: weapon)
            let damage = shotDamage(of: strike, weapon: weapon, victim: victim)
            guard isSureHit(strike, damage: damage, victim: victim) || Int.random(in: 0...99, using: &generator) <= chance + 10 else { numbers.append((strike.cell, .missed)); continue }
            let (dealt, killed) = hit(victim, by: id, weapon: weapon, damage: damage, paralysing: strike.kind == Strike.paralysis, using: &generator)
            if !killed { numbers.append((strike.cell, dealt > 0 ? .points(dealt) : strike.kind == Strike.paralysis ? .paralyzed : .nothing)) }
            if !killed, dealt > 0 { survivors.append(victim) }
            if killed { experience += credit(kill: victim, to: id) }
            others.append((victim, killed))
            if killed {
                let before = happenings.count
                detonate(victim, using: &generator)
                blasts.append(contentsOf: happenings[before...])
                happenings.removeSubrange(before...)
            }
        }
        let scorched = ignite(around: cell)
        let levels = (units[id].skillBase + units[id].experience) / 6 - scoreBefore / 6
        happenings.append(.shot(attacker: id, target: Self.cellTarget(cell), hit: true, killed: false, melee: false, weapon: weapon.id, experience: experience, levels: levels))
        if !scorched.lit.isEmpty || !scorched.burned.isEmpty { happenings.append(.ignited(cells: scorched.lit, mines: scorched.burned)) }
        for number in numbers { happenings.append(.damageNumber(cell: number.cell, kind: number.kind)) }
        for other in others { happenings.append(.hurt(unit: other.unit, killed: other.killed, weapon: weapon.id)) }
        happenings.append(contentsOf: blasts)
        transformSpecials(survivors: survivors, attacker: id)
        if units[id].isAlive {
            if units[id].ammunition == 0 { happenings.append(.weaponAlert(unit: id, hot: false)) } else if let limit, units[id].heat >= limit { happenings.append(.weaponAlert(unit: id, hot: true)) }
        }
        settleDeaths(killer: id)
        fire(.attack(x: cell.x, y: cell.y))
        reactionFire(against: id, using: &generator)
        return others.count
    }

    /// The target number a shot at a cell without a unit carries in the happenings (negative: `-(1 + y x 1000 + x)`), and back.
    public static func cellTarget(_ cell: GridPoint) -> Int { -(1 + cell.y * 1000 + cell.x) }
    public static func cell(ofTarget target: Int) -> GridPoint? { target < 0 ? GridPoint((-target - 1) % 1000, (-target - 1) / 1000) : nil }

    /// The weapon's heat limit (`0x475340`: the table's byte, doubled by a Cooler, 255 for none); nil for none.
    func heatLimit(of id: Int) -> Int? {
        guard let weapon = rules.weapons[units[id].weaponID], weapon.heat != 255 else { return nil }
        return weapon.heat * (units[id].equipment.contains(Loadout.Item.cooler) ? 2 : 1)
    }

    /// The malfunction roll of `0x46d1b0`: when the unit's heat is at its limit (the Enhanced Laser Gun's second mode is put there first, `0x46b5df`) a roll of 0...39 (`0x463870 (0, 0x28)`: `a + r x b`) decides: 0...10 a weapon of the types 0, 2, 3 and 4 is **damaged**
    /// (status 5, "Weapon damaged", `Txtmod_h` 16) and any other **jammed** (status 2, "Weapon jammed", 15); 21...24 damaged; 30 "Technical problems with weapon" (14: the shooter dies, and a shield on the cell goes); every other roll clears the status.
    /// The shot is then given up (thrown here) while the status is not 0. A unit not at its limit keeps its status, which only the turns count down.
    mutating func rollWeaponMalfunction<G: RandomNumberGenerator>(of id: Int, limit: Int?, using generator: inout G) throws {
        if let limit {
            if units[id].weaponID == 47 { units[id].heat = limit }
            if units[id].heat == limit {
                let roll = EngineRandom.value(0, 40, using: &generator)   // `0x463870 (0, 0x28)`: 0...39
                var status = 0
                switch roll {
                case 0...10: status = [0, 2, 3, 4].contains(rules.weapons[units[id].weaponID]?.type ?? 1) ? 5 : 2
                case 21...24: status = 5
                case 30:
                    // "Technical problems with weapon" kills the shooter: after the effect sequence `0x46d2d8`...`0x46d3b5` counts the loss (`0x43b8d0`), takes the unit off its cell and sets its hit points to 0 (`0x4779c0`), frees the ground object of state 3
                    // (an energy field) on the cell, and the attack core gives the shot up because the unit's hit points are 0 (`0x46b62a`).
                    eventLog.append("\(units[id].name): technical problems with weapon"); happenings.append(.malfunction(unit: id, kind: 1))
                    if let cell = units[id].position { fields.removeAll { $0.cell == cell } }
                    units[id].hitPoints = 0
                    settleDeaths(scripted: true)
                    throw AttackFailure.technicalProblems
                default: break
                }
                units[id].weaponStatus = status
                if status != 0 { eventLog.append("\(units[id].name): " + (status == 5 ? "weapon damaged" : "weapon jammed")); happenings.append(.malfunction(unit: id, kind: status == 5 ? 3 : 2)) }
            }
        }
        guard units[id].weaponStatus == 0 else { throw AttackFailure.weaponJammed }
    }

    /// The Norc'Yn's body (61) and its two arms (62, 63): units that never turn.
    static func isNorcYnPart(_ typeID: Int) -> Bool { (61...63).contains(typeID) }

    /// One shot by any unit, whichever side; the checks for whose turn it is are the callers'.
    mutating func shoot<G: RandomNumberGenerator>(_ id: Int, at targetID: Int, reaction: Bool = false, using generator: inout G) throws -> AttackResult {
        guard units.indices.contains(id), units.indices.contains(targetID), units[targetID].isAlive, units[id].owner != units[targetID].owner else { throw AttackFailure.notAvailable }
        guard rules.weapons[units[id].weaponID] != nil else { throw AttackFailure.notAvailable }
        guard let preview = attackPreview(attacker: id, target: targetID) else {
            // Distinguish the two reasons for the message.
            if shotCover(attacker: id, target: targetID) != 0 { throw AttackFailure.lineBlocked }
            throw AttackFailure.outOfRange
        }
        guard let weapon = shotWeapon(of: units[id], at: units[targetID]) else { throw AttackFailure.notAvailable }
        let usesAmmunition = weapon.id == units[id].weaponID   // the close-combat weapon (a bayonet) uses none
        guard !usesAmmunition || units[id].ammunition > 0 else { throw AttackFailure.noAmmunition }
        // A Cooler (record byte +0x34) doubles the limit (`0x475340`).
        let heatLimit = usesAmmunition ? self.heatLimit(of: id) : nil
        // A weapon fired at its heat limit may fail (`0x46d1b0`, called by the attack `0x46b5f2`; the shot is given up while the unit's status byte is not 0, `0x46b635`). There is no refusal to fire a hot weapon: the player's click handler
        // and the computer's attack step (`0x40a541`) do not test the heat (the defenders' reaction fire does: it needs the heat under the limit).
        try rollWeaponMalfunction(of: id, limit: heatLimit, using: &generator)
        // Reaction fire (`0x46cca0`) neither asks for action points nor takes them, and the defender keeps its facing.
        guard reaction || units[id].actionPoints >= preview.actionPointCost else { throw AttackFailure.notEnoughActionPoints }

        // A unit of special 1 (the Cy'Coo) opens its armour as it attacks (`0x46b96d` calls `0x46f210 (unit, 0, 0)`, which clears the record's armour bytes +0x36 and +0x37): from its first attack on it can be hurt, which is why the
        // briefing sends the soldiers into defence (their fire answers the attack). The computer's attack step sets the armour back to the type's once the answer is over (`0x40a5bd`; `aiAttack`).
        if rules.unitTypes[units[id].typeID]?.special == 1 { units[id].frontArmour = 0; units[id].rearArmour = 0 }
        // The Norc'Yn's body and arms (types 61...63) stay as they stand: turned about its base an arm swung round like a dropped limb (the user's report of the real game: the arm stays and the spores fly).
        // The cell the shot function is given: the computer's attack step passes its marker's cell (`0x40a56f`), which for the Spore Cannon is where the target stood when its side's turn began; the player's click (`0x473197`)
        // and the defence fire (`0x46cdfe`) pass the unit's own cell, so theirs lands where it stands, at the chance worked out from the old cell (`0x46a270`).
        let marked = units[id].owner == .computer && !reaction
        let cellShotAt = marked ? aimedPosition(of: units[targetID], by: units[id]) : units[targetID].position
        if !reaction, !Self.isNorcYnPart(units[id].typeID), let from = units[id].position, let to = cellShotAt {
            let direction = Facing.nearest(to: to &- from)
            units[id].facing = direction
        }
        if !reaction { units[id].actionPoints -= preview.actionPointCost; units[id].acted = true }
        if usesAmmunition, units[id].ammunition != 255 { units[id].ammunition -= 1 }
        // Every shot heats the weapon by one up to its limit (0x46c2b7).
        if let heatLimit, units[id].heat < heatLimit { units[id].heat += 1 }

        // The Enhanced Laser Gun's second mode overheats the weapon at once (`0x46b5df`: heat to the limit before the shot).
        if usesAmmunition, weapon.id == 47, let heatLimit { units[id].heat = heatLimit }
        func alert() {
            guard usesAmmunition, units[id].isAlive else { return }
            // Out of ammunition first, then the heat (0x46d090).
            if units[id].ammunition == 0 { happenings.append(.weaponAlert(unit: id, hot: false)) }
            else if let heatLimit, units[id].heat >= heatLimit { happenings.append(.weaponAlert(unit: id, hot: true)) }
        }

        let melee = weapon.id != units[id].weaponID
        guard let targetCell = cellShotAt else { throw AttackFailure.notAvailable }
        let scoreBefore = units[id].skillBase + units[id].experience
        var experience = 0
        var result = AttackResult(hitChance: preview.hitChance, hit: false, damage: 0, defenderKilled: false)
        let aimedPositionDiffers = units[targetID].position != targetCell
        var survivors: [Int] = []   // hit, damaged and alive (the cells the executable marks 0x5c)
        var others: [(unit: Int, killed: Bool)] = []
        var numbers: [(cell: GridPoint, kind: DamageNumber)] = []
        var blasts: [Happening] = []
        // Every unit on a cell the weapon reaches gets its own roll (`0x46b458`), the one aimed at and the others alike (`rollChance`).
        var volley: Set<GridPoint> = []
        for strike in strikes(weapon: weapon.id, attacker: id, target: targetCell, using: &generator) {
            guard contains(strike.cell), let victim = units.firstIndex(where: { $0.isAlive && $0.position == strike.cell }), victim != id || [17, 22].contains(weapon.id) else { continue }
            let aimed = victim == targetID
            if [9, 41].contains(weapon.id) { volley.insert(strike.cell) }
            let chance = rollChance(attacker: id, victim: victim, weapon: weapon)
            let damage = shotDamage(of: strike, weapon: weapon, victim: victim)
            // The roll (`0x46ba5b`, `0x46bd12`): `random(0, 100)` is 0...99, and the shot misses when the chance **plus 10** is below it: a chance of 40 hits on 0...50, 51 of 100 rolls; 90 and above never miss.
            guard isSureHit(strike, damage: damage, victim: victim) || Int.random(in: 0...99, using: &generator) <= chance + 10 else {
                numbers.append((strike.cell, .missed))
                continue
            }
            let (dealt, killed) = hit(victim, by: id, weapon: weapon, damage: damage, paralysing: strike.kind == Strike.paralysis, using: &generator)
            if !killed { numbers.append((strike.cell, dealt > 0 ? .points(dealt) : strike.kind == Strike.paralysis ? .paralyzed : .nothing)) }
            if !killed, dealt > 0 { survivors.append(victim) }
            if killed { experience += credit(kill: victim, to: id) }
            if aimed { result = AttackResult(hitChance: preview.hitChance, hit: true, damage: dealt, defenderKilled: killed) } else { others.append((victim, killed)) }
            if killed {
                // The barrel goes up after the shot is seen (`0x40db08`: the kill dispatcher runs once the shot has landed): its happenings follow the shot's, not precede them.
                let before = happenings.count
                detonate(victim, using: &generator)
                blasts.append(contentsOf: happenings[before...])
                happenings.removeSubrange(before...)
            }
        }
        // The Flame Thrower leaves fires where it lands (`0x42f840`, the impact switch `0x40d4df`): weapon 7 one on the target's cell, weapon 40 nine (the target's and its eight neighbours).
        let scorched = weapon.id == 7 ? ignite(around: targetCell, single: true) : weapon.id == 40 ? ignite(around: targetCell) : (lit: [], burned: [])
        let levels = (units[id].skillBase + units[id].experience) / 6 - scoreBefore / 6
        // The attack makes the shooter visible (`0x46b643`); an alien the squad does not see tells the stage where it stands.
        if units[id].owner == .computer, unseenUnits.contains(id), let cell = units[id].position { happenings.append(.stood(unit: id, cell: cell)) }
        if reaction { happenings.append(.defenceFire(unit: id)) }
        // A shell that lands where the target no longer stands is a shot at that cell (at the unit that stands there, if any).
        let shotTarget = !aimedPositionDiffers ? targetID : (units.firstIndex { $0.isAlive && $0.position == targetCell && $0.id != id } ?? Self.cellTarget(targetCell))
        happenings.append(.shot(attacker: id, target: shotTarget, hit: result.hit, killed: result.defenderKilled, melee: melee, weapon: weapon.id, experience: result.hit ? experience : 0, levels: result.hit ? levels : 0))
        if !volley.isEmpty { happenings.append(.volley(cells: volley.sorted { ($0.y, $0.x) < ($1.y, $1.x) })) }
        if !scorched.lit.isEmpty || !scorched.burned.isEmpty { happenings.append(.ignited(cells: scorched.lit, mines: scorched.burned)) }
        for number in numbers { happenings.append(.damageNumber(cell: number.cell, kind: number.kind)) }
        for other in others { happenings.append(.hurt(unit: other.unit, killed: other.killed, weapon: weapon.id)) }
        happenings.append(contentsOf: blasts)
        transformSpecials(survivors: survivors, attacker: id)   // `0x40da52`: a Squee'Coo hit down to 5 or fewer turns into a Squee'Ther
        alert()
        settleDeaths(killer: id)
        if let cell = units[targetID].position ?? Optional(targetCell) { fire(.attack(x: cell.x, y: cell.y)) }
        return result
    }

    /// Whether the weapon-mode button does anything for a unit: its weapon has a second mode (or is one).
    public func canToggleWeapon(_ id: Int) -> Bool {
        guard units.indices.contains(id), units[id].isAlive, let to = rules.weaponToggles[units[id].weaponID] else { return false }
        return to != units[id].weaponID && rules.weapons[to] != nil
    }

    /// The weapon-mode button (the third icon of the unit panel, `0x473250` action 5 calling `0x47a8c0`): the unit's weapon becomes the one the table names, for nothing: no action points, and the
    /// ammunition and the heat stay (they are the unit's, not the mode's). The second modes (ids from 40) go back to the first when the next turn begins.
    public mutating func toggleWeaponMode(_ id: Int) throws {
        guard phase == .playing else { throw Failure.wrongPhase }
        guard units.indices.contains(id), units[id].isHuman, side == .human else { throw Failure.notYourUnit(id) }
        guard canToggleWeapon(id), let to = rules.weaponToggles[units[id].weaponID] else { throw AttackFailure.notAvailable }
        units[id].weaponID = to
    }

    /// The chance the shot function rolls for a unit on a cell it reaches (`0x46ba75`...`0x46baa9`). It asks the shot test `0x46a270` **without** its line test (the fifth argument is 0): the range formula from the shooter to the unit
    /// (its turn-start cell for the Spore Cannon), and only out of the weapon's range the weapon's own accuracy as it stands (`0x46ba81`). With a Banner of his side near, the shooter has that doubled (`0x46fad0`, `0x46baa5`;
    /// the chance shown before the shot does not include it).
    func rollChance(attacker id: Int, victim: Int, weapon: GameRules.Weapon) -> Int {
        var chance = weapon.accuracy
        if let distance = shotDistance(from: units[id], to: units[victim]), distance >= weapon.rangeMin, distance <= weapon.rangeMax, weapon.rangeMax > 0 {
            var accuracy = min(weapon.accuracy, 100)
            if accuracy < 100, units[id].equipment.contains(5) { accuracy = min(accuracy * 2, 100) }
            chance = 100 - ((101 - accuracy) / weapon.rangeMax) * distance
        }
        return hasBannerNear(id) ? chance * 2 : chance
    }

    /// The damage a shot brings to a unit: the weapon's share for the cell, and 1,000 for a weapon of type 2 against unit type 66, the Bea'Coo (`0x46bbd4`).
    func shotDamage(of strike: Strike, weapon: GameRules.Weapon, victim: Int) -> Int {
        units[victim].typeID == 66 && weapon.type == 2 ? 1000 : strike.damage(of: weapon.damage)
    }

    /// Whether the unit is hit without a roll: the two kinds that do no damage (0x54, 0x55: `0x46bb6c`, `0x46bb80`), and a unit of special 12 or 13 (barrels, parabombs, cases) that the shot would damage (`0x46bc04`, `0x46bc2b`).
    func isSureHit(_ strike: Strike, damage: Int, victim: Int) -> Bool {
        if strike.kind >= Strike.field { return true }
        let special = rules.unitTypes[units[victim].typeID]?.special
        return (special == 12 || special == 13) && damage > 0 && !inField(victim)
    }

    /// `0x47b150(unit, amount)`: a soldier's fighting strength (+0x19) goes down by `amount`, to 0 at the least; a unit whose value is 255 (the computer's) keeps it. Below 2 it also cuts the action points (`refreshLimits`).
    mutating func loseFightingStrength(_ unit: Int, by amount: Int) {
        guard units[unit].isHuman, units[unit].firePoints < 255 else { return }
        units[unit].firePoints = max(0, units[unit].firePoints - amount)
        refreshLimits(of: unit)
    }

    /// One unit takes a hit of `damage` (after armour and a damage absorber, `0x46bd73`...): a hit of none does nothing but, for the paralysing kind, takes the victim's action points and
    /// (unless an absorber is up) holds him for the turn; the Enhanced Laser Gun's second mode then takes over a survivor without an absorber left (`0x46bdad`). Returns the damage dealt and whether it killed.
    /// `directionless`: a blast (a mine, a barrel) passes the direction 0xff to the damage roll (`0x4704b6`...`0x4704c9`), which matches neither of the victim's rear facings, so **the front armour always counts**.
    /// The blast's routine (`0x4702c0`) asks no damage absorber, and under an energy shield it rolls a damage of 0, which still costs a fighting point (`0x470510`).
    mutating func hit<G: RandomNumberGenerator>(_ victim: Int, by id: Int, weapon: GameRules.Weapon, damage: Int, paralysing: Bool, directionless: Bool = false, using generator: inout G) -> (damage: Int, killed: Bool) {
        var dealt: (damage: Int, killed: Bool) = (0, false)
        var absorbed = false
        if inField(victim) {   // the energy field shields from every attack
            if directionless { loseFightingStrength(victim, by: 1) }
            return (0, false)
        }
        if damage > 0 {
            dealt = Self.resolveDamage(weapon: weapon.damaging(damage), attacker: units[id], defender: units[victim], rules: rules, difficulty: difficulty, directionless: directionless, using: &generator)
            // A damage absorber takes a hit that would do damage and wears down by one point (`0x46bd8a`).
            if !directionless, dealt.damage > 0 || dealt.killed, units[victim].absorberPoints > 0 {
                units[victim].absorberPoints -= 1
                dealt = (0, false)
                absorbed = true
            }
        } else if paralysing {
            if units[victim].absorberPoints > 0 { units[victim].absorberPoints -= 1 } else { units[victim].actionPoints = 0; units[victim].paralysed = true }   // `0x46cc80`: state 5, no points
        }
        var killed = false
        if dealt.killed || (dealt.damage > 0 && units[victim].hitPoints - dealt.damage <= 0) {
            // A kill costs no fighting strength (`0x46bf3c`: only a survivor goes on to `0x46c011`).
        } else if dealt.damage > 0 {
            loseFightingStrength(victim, by: 2)   // `0x46c017`: a hit that did damage (entry kind 0x5c): `0x47b150(unit, 2)`
        } else if damage > 0, !absorbed {
            loseFightingStrength(victim, by: 1)   // a damaging weapon whose hit was all taken by armour: `0x47b150(unit, 1)`; a paralysing or damageless weapon (damage 0) and an absorbed hit cost nothing
        }
        if dealt.killed || (dealt.damage > 0 && units[victim].hitPoints - dealt.damage <= 0) {
            units[victim].hitPoints = 0
            killed = true
        } else {
            units[victim].hitPoints -= dealt.damage
        }
        if weapon.id == 47, !killed, units[victim].absorberPoints == 0 {
            units[victim].owner = units[id].owner
            units[victim].actionPoints = units[victim].maxActionPoints
            units[victim].awake = true
            units[victim].defending = false
            eventLog.append("\(units[victim].name) is taken over")
        }
        return (dealt.damage, killed)
    }

    /// A soldier gets the kill of an enemy (not of a barrel, a case or one of his own): his count and the experience of its kind go up. Only the shot's own results count (`0x46bfd7`, the one place that awards):
    /// what a barrel's or a mine's blast kills goes to nobody.
    /// Returns the experience points the kill gave.
    @discardableResult
    mutating func credit(kill victim: Int, to shooter: Int) -> Int {
        guard units[shooter].isHuman, !units[victim].isHuman, units[victim].owner == .computer else { return 0 }
        units[shooter].kills += 1
        let kind = rules.unitTypes[units[victim].typeID]?.experience ?? 0
        let before = units[shooter].experienceTotal
        let after = Self.experienceScore(after: kind, total: before, difficulty: difficulty)
        units[shooter].experienceTotal = after
        units[shooter].experience += after - before
        return after - before
    }

    /// What a kill does to the score (`0x47afd0` and `0x47b100`, single-player game): the unit type's experience figure `kind` times a factor that falls with the score, from 4, 3 or 1 (difficulty 0, 1, 2) at nothing down to 0 at 72, the figure itself
    /// from 72 to 108 and half of it above (nothing at all for a figure of 1); the sum is cut to a whole number and to 144.
    static func experienceScore(after kind: Int, total: Int, difficulty: Int) -> Int {
        let top = [4, 3, 1][min(max(difficulty, 0), 2)]
        let gain: Float
        if total < 72 { gain = Float(top - top * total / 72) * Float(kind) }
        else if total > 108 { gain = kind == 1 ? 0 : Float(kind) * 0.5 }
        else { gain = Float(kind) }
        let sum = Float(total) + gain
        return sum >= 144 ? 144 : Int(sum)
    }

    /// The blast of an exploding barrel: raw damage 30 (`0x4702c0` passes 0x1e to the damage function `0x46c960` for every unit on
    /// a neighbouring cell), an explosive hit like any other, so armour and the special rules apply (and a barrel or case beside
    /// it dies at once). The original marks the eight cells around a special 12 unit when it is destroyed. It writes those marks itself
    /// (`0x42f7d0`), so they do not pass the area code's filter that leaves a large unit its middle cell only (`0x46ab1a`): **a large unit
    /// is struck once for every one of the eight cells it covers**. A cell under an energy shield takes raw damage 0 (`0x4703cc`), and no
    /// damage absorber answers a blast (only the shot asks, `0x46bd77`).
    static let explosion = GameRules.Weapon(id: -1, name: "Explosion", rangeMin: 1, rangeMax: 1, accuracy: 100, damage: 30, defenseModifier: 0,
                                            requirement: Skills(), actionPoints: 0, type: 2, techLevel: 0, ammunition: 255, heat: 0, cost: 0,
                                            special: 0, parameter: 0)

    /// A destroyed unit of special 12 or 16 attacks the cells around it. Other barrels and cases there go off in turn.
    mutating func detonate<G: RandomNumberGenerator>(_ id: Int, using generator: inout G) {
        guard let cell = units[id].position, let special = rules.unitTypes[units[id].typeID]?.special, special == 12 || special == 16 else { return }
        eventLog.append("\(units[id].name) explodes")
        if special == 12, let model = rules.unitTypes[units[id].typeID]?.modelFile { happenings.append(.exploded(unit: id, cell: cell, model: model)) }
        for dy in -1...1 {
            for dx in -1...1 where dx != 0 || dy != 0 {
                let neighbour = cell &+ GridPoint(dx, dy)
                guard contains(neighbour), let victim = unit(at: neighbour)?.id else { continue }
                guard units[victim].typeID != 35 else { continue }   // concrete blocks take nothing
                let dealt = fields.contains { $0.cell == neighbour } ? (damage: 0, killed: false)
                    : Self.resolveDamage(weapon: Self.explosion, attacker: units[id], defender: units[victim], rules: rules, difficulty: difficulty, directionless: true, using: &generator)
                if dealt.killed || units[victim].hitPoints - dealt.damage <= 0 {
                    units[victim].hitPoints = 0
                } else {
                    units[victim].hitPoints -= dealt.damage
                    loseFightingStrength(victim, by: dealt.damage > 0 ? 2 : 1)   // `0x470510`: 2 for a hit that did damage (entry kind 0x5c), 1 for every other entry
                }
                // The blast's victims are shown like any area weapon's: a hit or a kill on the unit (the barrels and cases among them go off in turn below).
                happenings.append(.hurt(unit: victim, killed: !units[victim].isAlive, weapon: -1))
                if !units[victim].isAlive {
                    detonate(victim, using: &generator)
                }
            }
        }
    }

    /// Damage of one hit, from the defender's side of the original code (`0x46c960`):
    ///   * (the roll's top is widened by the difficulty setting 0, 1 or 2, as in the original;)
    ///   * base damage 254 means "force" two hit points; otherwise a roll in [(d + 1) / 2, d];
    ///   * defenders with fire points 0 or 1 take extra rolls of 0...d+1 (two, one);
    ///   * armour (front, or rear when the attacker faces within 45 degrees of the defender's own facing; a blast has no direction and always meets the front armour)
    ///     takes a roll in [a / 2, a] off the damage;
    ///   * concrete blocks (type 35) take nothing, "only explosive or energy" units (special 10) take
    ///     damage only from weapon types 2 and 3, and special 12/13 units die on any hit.
    static func resolveDamage<G: RandomNumberGenerator>(weapon: GameRules.Weapon, attacker: Combatant, defender: Combatant,
                                                        rules: GameRules, difficulty: Int = 0, directionless: Bool = false, using generator: inout G) -> (damage: Int, killed: Bool) {
        guard defender.typeID != 35 else { return (0, false) }
        let special = rules.unitTypes[defender.typeID]?.special ?? 0
        if special == 10, weapon.type != 2, weapon.type != 3 { return (0, false) }
        if special == 12 || special == 13 { return (defender.hitPoints, true) }

        let raw = weapon.damage
        if raw == 254 { return (2, false) }
        // The engine's `random(a, b)` (`0x463870`, run in an emulator) is `a + [0, b - 1]`: **b is a count, not a top**. The damage is `(d + 1) / 2 + [0, d - 1]` (`d + 1` and `d + 2` counts at difficulty 1 and 2: `0x46c9e4`...).
        let low = ((raw + 1) & 0xff) >> 1
        var damage = low + (raw + difficulty > 0 ? Int.random(in: 0..<(raw + difficulty), using: &generator) : 0)
        switch defender.firePoints {
        case 0:
            damage += Int.random(in: 0...raw, using: &generator)   // `random(0, d + 1)`
            damage += Int.random(in: 0...raw, using: &generator)
        case 1:
            damage += Int.random(in: 0...raw, using: &generator)
        default: break
        }

        let fromBehind = !directionless && attacker.facing.isWithinOneStep(of: defender.facing)
        let armour = fromBehind ? defender.rearArmour : defender.frontArmour
        let absorbed = armour > 0 ? armour / 2 + Int.random(in: 0..<armour, using: &generator) : 0   // `random(a / 2, a)`: a / 2 ... a / 2 + a - 1
        damage = absorbed > damage ? 0 : damage - absorbed
        return (damage, false)
    }
}

extension Facing {
    /// The facing for a direction vector, by the executable's rule (`0x46a760`, measured by running it on every vector up to 400): the direction is straight along an axis when the slope between the
    /// other two is under 1/2 (nearly flat) or over 3/2 (nearly upright) and diagonal in between; a zero vector gives north.
    public static func nearest(to vector: GridPoint) -> Facing {
        guard vector != .zero else { return .north }
        let (ax, ay) = (abs(vector.x), abs(vector.y))
        let horizontal = vector.y == 0 || 2 * ay < ax, vertical = vector.x == 0 || 2 * ay > 3 * ax
        if horizontal { return vector.x > 0 ? .east : .west }
        if vertical { return vector.y > 0 ? .north : .south }
        switch (vector.x > 0, vector.y > 0) {
        case (true, true): return .northEast
        case (true, false): return .southEast
        case (false, true): return .northWest
        case (false, false): return .southWest
        }
    }

    /// True when the facings are equal or neighbours (45 degrees apart).
    public func isWithinOneStep(of other: Facing) -> Bool {
        let difference = abs(rawValue - other.rawValue)
        return difference <= 1 || difference == 7
    }
}
