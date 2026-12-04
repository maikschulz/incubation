import Foundation

/// The player's squad between missions: which unit types, who they are, what each carries and the equipment points to spend on them.
///
/// The campaign's own start is in the executable (`CreateUnitPoolForCampaign` 0x478710, which fills the unit pool at 0x51f2a0 with three soldiers whose names
/// are `Txtmod_h` 60-62): Bratt (type 23: light weapon 1, leadership 2), West (medical 2) and Maxon (heavy weapon 1). *Assumed:* the points a campaign starts with
/// (the executable's start value was not found), the soldiers' unit types other than Bratt's (their type byte is left 0, `Human Soldier (1)`, which is also the type of 388 of the
/// maps' 440 human units) and what a recruit costs.
public struct Roster: Sendable, Equatable, Codable {
    public static let startingPoints = 150
    /// Most pieces of equipment one soldier carries: seven, the most any of the 600 human units in the maps carries (the skill requirements limit it in practice).
    public static let equipmentSlots = 7

    public var types: [Int]
    public var names: [String]
    public var skills: [Skills]
    public var loadouts: [Loadout]
    public var points: Int

    public init(squad: [Int], points: Int = Roster.startingPoints) {
        types = squad
        names = squad.map { _ in "" }
        skills = squad.map { _ in Skills() }
        loadouts = squad.indices.map { Loadout.standard(forSlot: $0) }
        self.points = points
    }

    /// The squad the executable starts a campaign with, limited to `places` soldiers.
    public static func campaignStart(rules: GameRules, names: [String], places: Int) -> Roster {
        var roster = Roster(squad: [23, 0, 0].prefix(max(places, 0)).map { rules.unitTypes[$0] == nil ? 0 : $0 })
        let given = [Skills(lightWeapon: 1, leadership: 2), Skills(medical: 2), Skills(heavyWeapon: 1)]
        for slot in roster.types.indices {
            roster.names[slot] = slot < names.count ? names[slot] : ""
            roster.skills[slot] = given[slot]
        }
        return roster
    }

    public var count: Int { types.count }

    /// The unit's name: its own, or its type's.
    public func name(of slot: Int, rules: GameRules) -> String {
        names[slot].isEmpty ? rules.unitTypes[types[slot]]?.name ?? "" : names[slot]
    }

    public mutating func add(type: Int, name: String, skills newSkills: Skills, loadout: Loadout = Loadout()) {
        types.append(type); names.append(name); skills.append(newSkills); loadouts.append(loadout)
    }

    /// Weapons a soldier can be given: the human ones (ids 0-16, the ones with a picture in `uweapons.LIB`), up to a technical level.
    public static func weaponIDs(_ rules: GameRules, techLevel: Int = 98) -> [Int] {
        rules.weapons.filter { $0.key <= 16 && $0.value.techLevel <= techLevel }.keys.sorted()
    }

    /// Equipment a soldier can carry (the entries with tech level 99 are the aliens' own), up to a technical level.
    public static func equipmentIDs(_ rules: GameRules, techLevel: Int = 98) -> [Int] {
        rules.equipment.filter { $0.value.techLevel < 99 && $0.value.techLevel <= techLevel }.keys.sorted()
    }

    public func weapon(of slot: Int, rules: GameRules) -> Int { loadouts[slot].weapon ?? rules.unitTypes[types[slot]]?.defaultWeapon ?? 0 }

    /// Buys `id` for the soldier: a weapon replaces the one carried (its cost comes back), equipment is added. False when it cannot be
    /// afforded or carried.
    public mutating func buyWeapon(_ id: Int, slot: Int, rules: GameRules) -> Bool {
        guard let new = rules.weapons[id], slot < loadouts.count else { return false }
        let old = rules.weapons[weapon(of: slot, rules: rules)]?.cost ?? 0
        guard id != weapon(of: slot, rules: rules), points + old >= new.cost else { return false }
        points += old - new.cost
        loadouts[slot].weapon = id
        return true
    }

    public mutating func buyEquipment(_ id: Int, slot: Int, rules: GameRules) -> Bool {
        guard let item = rules.equipment[id], slot < loadouts.count, !loadouts[slot].equipment.contains(id),
              loadouts[slot].equipment.count < Self.equipmentSlots, points >= item.cost else { return false }
        points -= item.cost
        loadouts[slot].equipment.append(id)
        return true
    }

    /// Gives the equipment back for its cost.
    public mutating func sellEquipment(_ id: Int, slot: Int, rules: GameRules) -> Bool {
        guard slot < loadouts.count, let index = loadouts[slot].equipment.firstIndex(of: id) else { return false }
        points += rules.equipment[id]?.cost ?? 0
        loadouts[slot].equipment.remove(at: index)
        return true
    }

    // MARK: Recruiting

    /// The five kinds of unit of the recruit window (`Menu_b.lcl` `Recruit`: light, storm, heavy, special, commanders). *Assumed:* which unit types they are: the four
    /// `Human Soldier` types for the first four and the named characters for the commanders.
    public static let recruitKinds: [[Int]] = [[0], [1], [2], [3], [22, 25, 26]]

    /// A soldier for hire.
    public struct Candidate: Sendable, Equatable {
        public let type: Int
        public let name: String
        public let skills: Skills
        public let cost: Int
    }

    private static let firstNames = ["Adams", "Baker", "Chen", "Duran", "Evers", "Fox", "Grant", "Hale", "Ivers", "Jansen", "Keller", "Lopez", "Moss", "Nash", "Ortiz",
                                     "Pike", "Quinn", "Reyes", "Stone", "Tate", "Ulrich", "Voss", "Wade", "Yates", "Zane"]

    /// Five soldiers of a kind to choose from, the same every time (made from the kind and the number of soldiers hired so far). *Assumed:* the executable makes them
    /// at random with a rule that was not read; the cost here is 40 points plus 25 for every skill level, and a commander costs twice that.
    public func candidates(kind: Int, rules: GameRules, hired: Int = 0) -> [Candidate] {
        guard Self.recruitKinds.indices.contains(kind) else { return [] }
        let types = Self.recruitKinds[kind]
        var seed = UInt64(kind * 7919 + (hired + count) * 104_729 + 17)
        func next(_ range: Int) -> Int { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int((seed >> 33) % UInt64(range)) }
        return (0..<5).map { index in
            let type = types[index % types.count]
            let level = kind + 1 > 4 ? 3 : kind
            func skill() -> Int { min(6, next(2 + level)) }
            let skills = Skills(condition: skill(), lightWeapon: skill(), heavyWeapon: skill(), technical: skill(), medical: skill(), leadership: skill())
            let cost = (40 + 25 * skills.total) * (kind == 4 ? 2 : 1)
            let name = rules.unitTypes[type]?.name.hasPrefix("Human Soldier") == false ? rules.unitTypes[type]?.name ?? "" : Self.firstNames[next(Self.firstNames.count)]
            return Candidate(type: type, name: name, skills: skills, cost: cost)
        }
    }

    /// Hires a candidate into the squad if the points and the places allow.
    public mutating func hire(_ candidate: Candidate, places: Int) -> Bool {
        guard count < places, points >= candidate.cost else { return false }
        points -= candidate.cost
        add(type: candidate.type, name: candidate.name, skills: candidate.skills)
        return true
    }
}
