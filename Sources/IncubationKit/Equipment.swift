import Foundation

/// What a unit carries into a mission: its weapon (an id of `GameRules.weapons`, nil for the type's
/// default) and equipment ids. The real game lets the player buy these with equipment points, which are
/// earned in missions and are not in the data, so the slice gives the default squad a fixed loadout.
public struct Loadout: Sendable, Equatable, Codable {
    public var weapon: Int?
    public var equipment: [Int]
    /// The price a mercenary was hired for, which is what he is sold back for while nothing is bought for him (the record's byte +0x5a holds it in tens); nil for a soldier whose value is worked out from what he carries.
    public var hiredFor: Int?

    public init(weapon: Int? = nil, equipment: [Int] = [], hiredFor: Int? = nil) {
        self.weapon = weapon
        self.equipment = equipment
        self.hiredFor = hiredFor
    }

    /// Ids named in `Info.lcl`.
    public enum Item {
        public static let scanModule = 0, longRangeScan = 1, lightStimulant = 3, heavyStimulant = 4, targetSystem = 5, ammoPack = 6, jetPack = 7, banner = 8
        public static let lightArmour = 10, standardArmour = 11, attackArmour = 12, heavyArmour = 13
        public static let servoSystem = 14, smallMedicKit = 15, largeMedicKit = 16
        /// Found in boxes (`ExecuteUse`): the explosion pack (record byte +0x2a), the hydraulic crowbar (+0x32), the damage absorber (+0x33, with 4 points at +0x3a) and the cooler (+0x34).
        public static let explosionPack = 9, crowbar = 17, absorber = 18, cooler = 19
    }

    /// The slice's default squad (a stand-in; the real one comes from the campaign): Bratt leads with the assault rifle, standard armour and a medic kit; the
    /// first soldier carries the Advanced Combat Gun with light armour, the second the Light Combat Gun and a
    /// stimulant, unarmoured.
    public static func standard(forSlot slot: Int) -> Loadout {
        switch slot {
        case 0: Loadout(weapon: 2, equipment: [Item.standardArmour, Item.smallMedicKit])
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
    public static func actionPointLimit(base: Int, equipment: [Int], firePoints: Int) -> Int {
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

    /// Defense mode: the unit needs two action points, ammunition and a projectile weapon and is not in defence already (`0x4753e0`); `0x478500` puts it in the defence state with the next number in its owner's order, and the caller then
    /// takes **all** its action points (`0x473341`, `0x40a744`). From then on it fires once, at no cost in points, at every enemy that moves, jumps or shoots in front of it (`reactionFire`), as long as it has ammunition and its weapon is not hot.
    /// The weapon must allow defence (`Weapon.allowsDefence`: the odd "Def" column, `0x475426`'s `and 1`). The handbook's "projectile weapons only" is close but not the rule: the Heavy Machine Gun does not, the lasers do.
    public mutating func defend(_ id: Int) throws {
        try humanUnit(id)
        guard let weapon = rules.weapons[units[id].weaponID], weapon.allowsDefence else { throw ActionFailure.noDefendMode }
        guard units[id].ammunition > 0, units[id].weaponStatus == 0 else { throw ActionFailure.noAmmunition }   // `0x4753e0`: no status effect either
        guard units[id].actionPoints >= 2 else { throw ActionFailure.needsActionPoints(2) }
        guard !units[id].defending else { return }
        enterDefence(id)
    }

    /// `0x478500` and the caller's `+0x15 = 0`: the defence state, the next place in the owner's order, no action points left.
    mutating func enterDefence(_ id: Int) {
        let order = units.filter { $0.owner == units[id].owner && $0.defending }.map(\.defenceOrder).max() ?? 0
        units[id].defending = true
        units[id].acted = true
        units[id].defenceOrder = order + 1
        units[id].actionPoints = 0
    }

    /// Rest (`0x4725d9`..`0x472641` decides, `0x478570` does it): allowed for a unit whose state byte +0x39 is still 0, i.e. one that has done nothing this turn (`acted`), and that is not a machine (species 3); no action points are
    /// asked for. It sets the state to 7 and the points to 0, and the next turn gives one more point (`0x475160`, from fighting strength 2). Before: "has all its points", from the manual.
    public mutating func rest(_ id: Int) throws {
        try humanUnit(id)
        guard !units[id].acted, rules.unitTypes[units[id].typeID]?.species != 3 else { throw ActionFailure.alreadyMoved }
        units[id].actionPoints = 0
        units[id].acted = true
        units[id].rested = true
    }

    /// Takes a stimulant (the order of `0x4725f4`, run by `0x47334f`): the unit carries the stimulant's size in byte `+0x58` (`0x475320`: 1 for the light one, 2 for the heavy one) and the order is offered **only while the unit has action points**
    /// left (`+0x15` above 0); `0x4785b0` adds the size to them once and marks the byte used (0xff), and the unit's state goes to 3 (`0x473357`: it has acted). **Nothing else:** no write to the fire points follows (the executable was read for it; the
    /// handbook's "restores fighting strength" for the strong one is not in the code and is not done).
    public mutating func takeStimulant(_ id: Int) throws {
        try humanUnit(id)
        let size: Int
        let item: Int
        if units[id].equipment.contains(Loadout.Item.heavyStimulant) { size = 2; item = Loadout.Item.heavyStimulant }
        else if units[id].equipment.contains(Loadout.Item.lightStimulant) { size = 1; item = Loadout.Item.lightStimulant }
        else { throw ActionFailure.noStimulant }
        guard units[id].actionPoints > 0 else { throw ActionFailure.needsActionPoints(1) }
        if let index = units[id].equipment.firstIndex(of: item) { units[id].equipment.remove(at: index) }
        units[id].actionPoints += size
        units[id].acted = true
    }

    /// First aid (`0x470890`, run for the heal button; one action point if it healed anyone): the amount is 3 with a large medic kit (`+0x31`) and 1 with a small one (`+0x30`, `0x4753c0`), not "all of them" as the
    /// handbook's summary had it. The unit **in front** (the cell `0x4308c0` gives for the facing) is healed first when it is of the healer's side and below its maximum; otherwise the healer himself, if hurt
    /// (`0x470a20` falls through to the second heal with the healer as patient); with neither hurt nothing happens and nothing is paid. `0x47b180` adds the amount up to the maximum. The kit is not used up: neither `0x470890` nor the button that runs it (`0x4733bb`) writes `+0x30`/`+0x31`.
    public mutating func heal(_ id: Int, target: Int? = nil) throws {
        try humanUnit(id)
        let large = units[id].equipment.contains(Loadout.Item.largeMedicKit)
        guard large || units[id].equipment.contains(Loadout.Item.smallMedicKit) else { throw ActionFailure.noMedicKit }
        guard units[id].actionPoints >= 1 else { throw ActionFailure.needsActionPoints(1) }
        var patient = target ?? id
        if target == nil, let position = units[id].position,
           let neighbour = unit(at: position &+ units[id].facing.delta), neighbour.isAlive, neighbour.owner == units[id].owner, neighbour.hitPoints < neighbour.maxHitPoints {
            patient = neighbour.id
        }
        guard units.indices.contains(patient), units[patient].isAlive, units[patient].isHuman,
              units[patient].hitPoints < units[patient].maxHitPoints else { throw ActionFailure.nothingToHeal }
        units[id].actionPoints -= 1
        units[id].acted = true
        let before = units[patient].hitPoints
        units[patient].hitPoints = min(units[patient].maxHitPoints, units[patient].hitPoints + (large ? 3 : 1))
        happenings.append(.healed(unit: patient, amount: units[patient].hitPoints - before))
    }

    /// The reaction fire (`0x46cca0`), run after every move (`0x472ee1`, `0x40ac80`), jump (`0x47304e`) and shot (`0x473224`, `0x40a5ac`) of `actor`: the defenders of the other side go through in the order they went into defence (`+0x59`), and each that has
    /// ammunition, a weapon below its heat limit, the actor in its arc (its facing within one step of the direction to him, `0x4790f0`) and a shot at him with a chance above 0 fires **once**, for no action points (the shot `0x46b450` itself asks for none);
    /// a defender that then has no ammunition left or a hot weapon leaves defence (`0x4104a0`, order 0). A defender with a **banner** (equipment 8, flag +0x29) of its own side within four cells, itself included, fires in every direction (`0x46fad0`, `hasBannerNear`).
    /// The movement allowance of `0x475160` as it stands now: the stored limit (type, Servo System, Heavy Armour, fighting strength) and one more for a unit with a banner carrier of its side within three cells, itself included (`0x4751f1`: the call of `0x46fad0` and `inc bl`). A unit whose fighting strength has sunk to 0 or 1 gets 1 or 2 whatever else holds.
    func movementAllowance(of id: Int) -> Int {
        var limit = units[id].maxActionPoints
        // `0x475160` starts from the unit type's movement (`[0x51c021 + 126 * type]`), not from the record's byte: for the computer's units the type's figure counts (1669 of the maps' 1760 agree anyway), and
        // a Ray'Ther (type 50, 0x32) has one point fewer on the easiest difficulty setting (0).
        if units[id].owner == .computer, let type = rules.unitTypes[units[id].typeID] { limit = type.movementPoints }
        if units[id].owner == .computer, units[id].typeID == 50, difficulty == 0 { limit = max(0, limit - 1) }
        guard units[id].firePoints >= 2, hasBannerNear(id) else { return limit }
        return limit + 1
    }

    /// The most fighting strength a unit can have (`0x475120`): 255 for a type whose own value is 255, otherwise the experience total (+0x17) / 12, at least 3 (a total of 36 gives 3, 48 gives 4, the cap of 144 gives 12).
    func maxFirePoints(of id: Int) -> Int { max(3, units[id].experienceTotal / 12) }

    /// The turn-start recovery of fighting strength (`0x478230`): a unit below its maximum (`maxFirePoints`) gains one after a rest (`+0x41` = 7), then one more
    /// point a turn (two with a banner of its side within three cells; a unit at 0 recovers only with the banner), never past the maximum.
    mutating func recoverFightingStrength(of id: Int) {
        let maximum = maxFirePoints(of: id)
        guard units[id].isHuman, units[id].firePoints < maximum else { return }
        var points = units[id].firePoints
        if units[id].rested, points + 1 < maximum { points += 1 }
        if hasBannerNear(id) { points = points + 2 < maximum ? points + 2 : maximum }
        else if points > 0 { points = points + 1 < maximum ? points + 1 : maximum }
        units[id].firePoints = points
        refreshLimits(of: id, keepingBonus: true)
    }

    /// `0x46fad0` (single-player branch): a living unit of the defender's owner with the banner (flag +0x29) at a truncated Euclidean distance under 4, the defender itself counted (distance 0).
    func hasBannerNear(_ defender: Int) -> Bool {
        guard let here = units[defender].position else { return false }
        return units.contains { unit in
            guard unit.isAlive, unit.owner == units[defender].owner, unit.equipment.contains(Loadout.Item.banner), let there = unit.position else { return false }
            let d = there &- here
            return Int(Double(d.x * d.x + d.y * d.y).squareRoot()) < 4
        }
    }

    mutating func reactionFire<G: RandomNumberGenerator>(against actor: Int, using generator: inout G) {
        let defenders = units.indices.filter { units[$0].defending && units[$0].defenceOrder > 0 && units[$0].isAlive && units[$0].owner != units[actor].owner }.sorted { units[$0].defenceOrder < units[$1].defenceOrder }
        for defender in defenders {
            guard units[actor].isAlive else { return }
            guard units[defender].isAlive, units[defender].defending, units[defender].ammunition > 0,
                  heatLimit(of: defender).map({ units[defender].heat < $0 }) ?? true,
                  let from = units[defender].position, let to = units[actor].position,
                  Facing.nearest(to: to &- from).isWithinOneStep(of: units[defender].facing) || hasBannerNear(defender),
                  let preview = shotPreview(attacker: defender, target: actor), preview.hitChance > 0,   // `0x46cda0`: the shot test, not the attack map
                  let result = try? shoot(defender, at: actor, reaction: true, using: &generator) else { continue }
            eventLog.append(result.hit
                ? "\(units[defender].name) fires in defense: hits \(units[actor].name) for \(result.damage)\(result.defenderKilled ? " and kills \(units[actor].isHuman ? "them" : "it")" : "") (\(result.hitChance)%)"
                : "\(units[defender].name) fires in defense and misses \(units[actor].name) (\(result.hitChance)%)")
            if units[defender].ammunition == 0 || heatLimit(of: defender).map({ units[defender].heat >= $0 }) ?? false {
                units[defender].defending = false
                units[defender].defenceOrder = 0
            }
        }
    }
}
