import Foundation

/// What a unit carries into a mission: its weapon (an id of `GameRules.weapons`, nil for the type's
/// default) and equipment ids. The real game lets the player buy these with equipment points, which are
/// earned in missions and are not in the data, so the slice gives the default squad a fixed loadout.
public struct Loadout: Sendable, Equatable, Codable {
    public var weapon: Int?
    public var equipment: [Int]

    public init(weapon: Int? = nil, equipment: [Int] = []) {
        self.weapon = weapon
        self.equipment = equipment
    }

    /// Ids named in `Info.lcl`.
    public enum Item {
        public static let scanModule = 0, longRangeScan = 1, lightStimulant = 3, heavyStimulant = 4, targetSystem = 5, ammoPack = 6, jetPack = 7, banner = 8
        public static let lightArmour = 10, standardArmour = 11, attackArmour = 12, heavyArmour = 13
        public static let servoSystem = 14, smallMedicKit = 15, largeMedicKit = 16
        /// Found in boxes (`ExecuteUse`): the explosion pack (record byte +0x2a), the hydraulic crowbar (+0x32), the damage absorber (+0x33, with 4 points at +0x3a) and the cooler (+0x34).
        public static let explosionPack = 9, crowbar = 17, absorber = 18, cooler = 19
    }

    /// The slice's default squad (a stand-in; the real one comes from the campaign): Bratt leads with the assault rifle, standard armour, a medic kit and the Scan Module (the Long Range Scan is a later purchase: it would show aliens outright within 5 cells through walls); the
    /// first soldier carries the Advanced Combat Gun with light armour, the second the Light Combat Gun and a
    /// stimulant, unarmoured.
    public static func standard(forSlot slot: Int) -> Loadout {
        switch slot {
        case 0: Loadout(weapon: 2, equipment: [Item.scanModule, Item.standardArmour, Item.smallMedicKit])
        case 1: Loadout(weapon: 1, equipment: [Item.lightArmour])
        default: Loadout(weapon: 0, equipment: [Item.lightStimulant])
        }
    }
}

extension GameState {
    /// Armour a unit gets from its equipment, for unit types whose own armour is 255 ("none"). From the
    /// original's `0x475490` (front) and `0x4754f0` (rear): heavy 6/4, standard 4/2, attack 5/0, light 3/2.
    public static func armour(for equipment: [Int]) -> (front: Int, rear: Int) {
        if equipment.contains(Loadout.Item.heavyArmour) { return (6, 4) }
        if equipment.contains(Loadout.Item.standardArmour) { return (4, 2) }
        if equipment.contains(Loadout.Item.attackArmour) { return (5, 0) }
        if equipment.contains(Loadout.Item.lightArmour) { return (3, 2) }
        return (0, 0)
    }

    /// Action points per turn (the original's `0x475160`): the movement points, one more with a Servo System,
    /// one fewer in Heavy Armor, but a unit whose fighting strength has sunk to 0 gets only 1 and at 1 only 2.
    static func actionPointLimit(base: Int, equipment: [Int], firePoints: Int) -> Int {
        var points = base
        if equipment.contains(Loadout.Item.servoSystem) { points += 1 }
        if equipment.contains(Loadout.Item.heavyArmour) { points -= 1 }
        if firePoints == 0 { points = 1 } else if firePoints == 1 { points = 2 }
        return max(0, points)
    }

    /// Recomputes `maxActionPoints` after equipment or fighting strength changed; current points never
    /// exceed the new limit unless a stimulant added to them.
    mutating func refreshLimits(of id: Int, keepingBonus: Bool = false) {
        let base = units[id].movementBase ?? units[id].maxActionPoints
        units[id].movementBase = base
        let limit = Self.actionPointLimit(base: base, equipment: units[id].equipment, firePoints: units[id].firePoints)
        units[id].maxActionPoints = limit
        if !keepingBonus { units[id].actionPoints = min(units[id].actionPoints, limit) }
    }

    // MARK: Actions

    public enum ActionFailure: Error, Equatable, CustomStringConvertible {
        case needsActionPoints(Int)
        case noDefendMode
        case noAmmunition
        case alreadyMoved
        case noStimulant
        case noMedicKit
        case nothingToHeal

        public var description: String {
            switch self {
            case .needsActionPoints(let n): "needs \(n) action points"
            case .noDefendMode: "this weapon has no defense mode"
            case .noAmmunition: "no ammunition"
            case .alreadyMoved: "a unit that has acted cannot rest"
            case .noStimulant: "no stimulant"
            case .noMedicKit: "no medic kit"
            case .nothingToHeal: "nobody there to heal"
            }
        }
    }

    private func humanUnit(_ id: Int) throws {
        guard phase == .playing else { throw Failure.wrongPhase }
        guard units.indices.contains(id), units[id].isHuman, units[id].isAlive, side == .human else { throw Failure.notYourUnit(id) }
    }

    /// Defense mode (manual 7.4): two action points; during the computer's turn the unit fires at opponents
    /// that come into range in front of it. The handbook lists defense mode for the projectile weapons
    /// only (Light and Advanced Combat Gun, rifles, machine guns), which is how weapon type 1 is used here.
    public mutating func defend(_ id: Int) throws {
        try humanUnit(id)
        guard let weapon = rules.weapons[units[id].weaponID], weapon.type == 1 else { throw ActionFailure.noDefendMode }
        guard units[id].ammunition > 0 else { throw ActionFailure.noAmmunition }
        guard units[id].actionPoints >= 2 else { throw ActionFailure.needsActionPoints(2) }
        units[id].actionPoints -= 2
        units[id].defending = true
    }

    /// Rest (manual): only a unit that has not acted this turn; it spends all its points and starts the next
    /// turn with one more. *The size of the bonus is a guess.*
    public mutating func rest(_ id: Int) throws {
        try humanUnit(id)
        guard units[id].actionPoints == units[id].maxActionPoints, units[id].actionPoints > 0 else { throw ActionFailure.alreadyMoved }
        units[id].actionPoints = 0
        units[id].rested = true
    }

    /// Takes a stimulant: light adds one action point, heavy two and restores fighting strength to 3
    /// (handbook). The item is used up. Free of action points.
    public mutating func takeStimulant(_ id: Int) throws {
        try humanUnit(id)
        if let index = units[id].equipment.firstIndex(of: Loadout.Item.heavyStimulant) {
            units[id].equipment.remove(at: index)
            units[id].firePoints = max(units[id].firePoints, 3)
            refreshLimits(of: id, keepingBonus: true)
            units[id].actionPoints += 2
        } else if let index = units[id].equipment.firstIndex(of: Loadout.Item.lightStimulant) {
            units[id].equipment.remove(at: index)
            units[id].actionPoints += 1
        } else {
            throw ActionFailure.noStimulant
        }
    }

    /// First aid (manual): one action point; heals the unit itself, or the unit it faces next to it. A small
    /// medic kit heals one hit point, a large one all of them. *Unlimited uses is a guess.*
    public mutating func heal(_ id: Int, target: Int? = nil) throws {
        try humanUnit(id)
        let large = units[id].equipment.contains(Loadout.Item.largeMedicKit)
        guard large || units[id].equipment.contains(Loadout.Item.smallMedicKit) else { throw ActionFailure.noMedicKit }
        guard units[id].actionPoints >= 1 else { throw ActionFailure.needsActionPoints(1) }
        var patient = target ?? id
        if target == nil, units[id].hitPoints >= units[id].maxHitPoints, let position = units[id].position,
           let neighbour = unit(at: position &+ units[id].facing.delta), neighbour.isHuman {
            patient = neighbour.id
        }
        guard units.indices.contains(patient), units[patient].isAlive, units[patient].isHuman,
              units[patient].hitPoints < units[patient].maxHitPoints else { throw ActionFailure.nothingToHeal }
        if patient != id {
            guard let a = units[id].position, let b = units[patient].position, max(abs(a.x - b.x), abs(a.y - b.y)) == 1,
                  units[id].facing == Facing.nearest(to: b &- a) else { throw ActionFailure.nothingToHeal }
        }
        units[id].actionPoints -= 1
        let before = units[patient].hitPoints
        units[patient].hitPoints = large ? units[patient].maxHitPoints : min(units[patient].maxHitPoints, units[patient].hitPoints + 1)
        happenings.append(.healed(unit: patient, amount: units[patient].hitPoints - before))
    }

    /// Humans in defense mode shoot at `intruder` (an alien that just moved) if it is in range and in front.
    mutating func defendAgainst<G: RandomNumberGenerator>(_ intruder: Int, using generator: inout G) {
        for defender in units.indices where units[defender].isHuman && units[defender].defending && units[defender].isAlive {
            while units[intruder].isAlive, units[defender].ammunition > 0,
                  let from = units[defender].position, let to = units[intruder].position,
                  Facing.nearest(to: to &- from).isWithinOneStep(of: units[defender].facing),
                  let preview = attackPreview(attacker: defender, target: intruder), units[defender].actionPoints >= preview.actionPointCost {
                guard let result = try? shoot(defender, at: intruder, using: &generator) else { break }
                units[defender].facing = Facing.nearest(to: to &- from)
                eventLog.append(result.hit
                    ? "\(units[defender].name) fires in defense: hits \(units[intruder].name) for \(result.damage)\(result.defenderKilled ? " and kills it" : "") (\(result.hitChance)%)"
                    : "\(units[defender].name) fires in defense and misses \(units[intruder].name) (\(result.hitChance)%)")
            }
        }
    }

    /// The reaction fire after a soldier's move (`0x46cca0`, run after a walk `0x472ee1` and a jump `0x473049`): every alien in defence (`aiDefend`) with ammunition and a weapon that is not too hot fires once at him if it has a shot at him (range, line of fire) and he is in front of it (the same one-step arc as
    /// the soldiers' own defence). *The order in which several defenders fire (the executable counts them in the order they went into defence, `+0x59`) is that of the unit list here.*
    mutating func reactToMove<G: RandomNumberGenerator>(of mover: Int, using generator: inout G) {
        guard units[mover].isHuman else { return }
        for defender in units.indices where units[defender].owner == .computer && units[defender].defending && units[defender].isAlive && units[mover].isAlive && units[defender].ammunition > 0 {
            guard let from = units[defender].position, let to = units[mover].position,
                  Facing.nearest(to: to &- from).isWithinOneStep(of: units[defender].facing),
                  attackPreview(attacker: defender, target: mover) != nil else { continue }
            guard let result = try? shoot(defender, at: mover, using: &generator) else { continue }
            eventLog.append(result.hit
                ? "\(units[defender].name) fires in defense: hits \(units[mover].name) for \(result.damage)\(result.defenderKilled ? " and kills them" : "") (\(result.hitChance)%)"
                : "\(units[defender].name) fires in defense and misses \(units[mover].name) (\(result.hitChance)%)")
        }
    }
}
