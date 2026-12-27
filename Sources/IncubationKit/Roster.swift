import Foundation

/// The player's squad between missions: which unit types, who they are, what each carries and the equipment points to spend on them.
///
/// **Skills are bought with the items** (`BuyWeapon` 0x475680, `BuyEquipment` 0x4755d0, the skill checks 0x47a600 and 0x47a6e0): giving a soldier a weapon or an item
/// whose skill requirements are above his raises his skills to them and takes 12 of his skill points (the byte at +0x18 of his record) for every level it raised.
/// Equipment comes in exclusive groups, and a second buy of the same item takes it away again.
///
/// The campaign's own start is in the executable (`CreateUnitPoolForCampaign` 0x478710, which fills the unit pool at 0x51f2a0 with three soldiers whose names
/// are `Txtmod_h` 60-62): Bratt (type 23: light weapon 1, leadership 2), West (medical 2) and Maxon (heavy weapon 1). The other two keep the type byte 0, `Human Soldier (1)`.
public struct Roster: Sendable, Equatable, Codable {
    /// 100: the executable's start-up code stores 0x64 in the player's record (0x43ae96) and a real upgrade window at the start of a campaign shows `Equipment Points: 100`.
    public static let startingPoints = 100

    public var types: [Int]
    public var names: [String]
    public var skills: [Skills]
    /// The skill points each soldier has left to spend on raising skills (`+0x18` of his record).
    public var skillPoints: [Int]
    /// The experience each soldier has (the Unit Menu's "Exp"): a campaign starts Bratt with 17 and the others with 12 (a screenshot of the real menu); nil in a save from before it was kept.
    public var experienceList: [Int]?
    /// The commendations each soldier has (the byte at +0x38 of his record, shown as ribbons by the gauge); nil in a save from before they were kept.
    public var commendationList: [Int]?
    /// The part of a skill level a soldier has earned (0...11 of the code's units, `+0x18` is in units of 12 to the level): `skillPoints` counts whole levels, a mission's gain is in units. nil in a save from before they were kept.
    public var skillRemainders: [Int]?
    public static let heroStartExperience = 17, startExperience = 12
    public var loadouts: [Loadout]
    public var points: Int
    /// The totals of the campaign so far.
    public var record = CampaignRecord()
    /// Where the campaign stands: which campaign (1 or 2, 0 for none), its step (`CampaignTable`) and the places already done.
    public var campaign = 0
    public var step = 1
    public var done: Set<Int> = []
    /// The tech levels of the weapons and equipment on offer: the range the upgrade place last visited sets (`[0x510c5c]` and `[0x510c5d]`, `CampaignTable.techRanges`). A campaign starts at 0...0 (a real item
    /// list at the first place shows only the Scan Module and the Light Armor, the two tech-0 items).
    public var techRange: ClosedRange<Int> = 0...0
    /// Whether the Unit Menu offers "Recruit unit": the flag `[0x510c5e]`, set at place 8 and cleared at place 216 (`CampaignTable.recruitPlaces`); the executable destroys that button (`0x459bb1`) when it is 0.
    public var recruitAllowed = false

    /// What the code counts in for one skill level: 12 (the multiplier in 0x4756ab and 0x475658, 3 · 4). The windows show skill points in levels (a real upgrade window asks "Skill
    /// points: 1" for the Light Armor, whose requirement is one level), so a point here is 12 of the code's units; the report's Result is in the code's units.
    public static let pointsPerSkillLevel = 12

    public init(squad: [Int], points: Int = Roster.startingPoints) {
        types = squad
        names = squad.map { _ in "" }
        skills = squad.map { _ in Skills() }
        skillPoints = squad.map { _ in 0 }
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
            roster.skillPoints[slot] = slot == 2 ? 1 : 0
            // `CreateUnitPoolForCampaign` sets no weapon (the Light Combat Gun, 0) and only one piece of equipment: West's byte +0x30 (the medic kits) is 1. Experience is the byte +0x17 (17, 12, 12), skill points +0x18 (Maxon 12: one level).
            // No scanner: the pool sets neither flag (+0x21/+0x22). The hidden aliens still show as markers once a soldier stands on the field (the second loop of `0x4794b0`).
            roster.loadouts[slot] = Loadout(weapon: 0, equipment: slot == 1 ? [Loadout.Item.smallMedicKit] : [])
        }
        roster.experienceList = roster.types.indices.map { $0 == 0 ? Roster.heroStartExperience : Roster.startExperience }
        return roster
    }

    /// Starts a campaign at its first step.
    public mutating func begin(campaign number: Int) {
        campaign = number
        step = CampaignTable.firstStep[number] ?? 1
        done = []
        record = CampaignRecord()
    }

    /// The squad visits an upgrade place (`LocationHandling` `0x45c7d0` sets the range of tech levels on offer there; the place's own number, `CampaignTable.Kind.upgrade`).
    public mutating func visitUpgradePlace(number: Int) {
        techRange = CampaignTable.techRanges[number] ?? 0...0
        // `[0x510c5e]` has two writers in `LocationHandling`: place 8 sets it (`0x45cae1`) and place 216 clears it (`0x45cde3`); every other place leaves it as it was, so "Recruit unit" stays once the squad has been to place 8.
        if CampaignTable.recruitPlaces.contains(number) { recruitAllowed = true } else if CampaignTable.recruitClearingPlaces.contains(number) { recruitAllowed = false }
    }

    /// A battle place was won: it is done and the campaign moves one step on (or past its alternative). Returns true when that was the last step of the campaign.
    /// `nextMission` is a mission's follow-up from its script, for the alternatives (`CampaignTable.stepAfterWin`).
    public mutating func completeBattle(at location: Int, nextMission: (String) -> String? = { _ in nil }) -> Bool {
        done.insert(location)
        step = CampaignTable.standard.stepAfterWin(at: location, step: step, nextMission: nextMission)
        return step > (CampaignTable.lastStep[campaign] ?? Int.max)
    }

    public var count: Int { types.count }

    /// Whether the campaign can start the mission on `map`: the pool has a soldier, or the map has a living one, who then fights without a deployment (`0x41a067`: with an empty pool the battle begins at turn 1).
    /// The second campaign starts so, with the four soldiers of The Two Gore'Ther, who join the pool when they live to its end (`0x478e50`).
    public func canStart(_ map: LevelMap) -> Bool {
        count > 0 || map.units.contains { unit in if case .human = unit.owner { unit.hitPoints > 0 } else { false } }
    }

    /// The unit's name: its own, or its type's; nothing for a name the player emptied.
    public func name(of slot: Int, rules: GameRules) -> String {
        names[slot].isEmpty ? rules.unitTypes[types[slot]]?.name ?? "" : Self.shownName(names[slot])
    }

    /// What `names` holds for a name the player emptied (the original stores the empty string, which here stands for the type's name). The name field takes no underscore, its caret, so it is never typed.
    public static let blankName = "_"
    public static func shownName(_ stored: String) -> String { stored == blankName ? "" : stored }

    /// Return on the name field (`0x4390d0`): what was typed is the name, also when it is nothing.
    public mutating func rename(slot: Int, to name: String) {
        guard names.indices.contains(slot) else { return }
        names[slot] = name.isEmpty ? Self.blankName : name
    }

    /// The experience of a soldier: the kept figure, else the one a soldier of his kind starts with.
    public func experience(of slot: Int) -> Int {
        if let experienceList, experienceList.indices.contains(slot) { return experienceList[slot] }
        return types.indices.contains(slot) && types[slot] == GameState.heroTypeID ? Self.heroStartExperience : Self.startExperience
    }

    /// The commendations of a soldier.
    public func commendations(of slot: Int) -> Int { commendationList.flatMap { $0.indices.contains(slot) ? $0[slot] : nil } ?? 0 }

    /// Adds what a mission's experience gave a soldier to his skill points (`+0x18` takes the same gain as `+0x17`, `0x47b090`, in units of 12 to the level, capped at 144): whole levels go to `skillPoints`, the rest is kept.
    mutating func gainSkill(slot: Int, units gain: Int) {
        if skillRemainders?.count != types.count { skillRemainders = types.indices.map { skillRemainders?.indices.contains($0) == true ? skillRemainders![$0] : 0 } }
        let total = skillRemainders![slot] + max(gain, 0)
        skillPoints[slot] += total / Self.pointsPerSkillLevel
        skillRemainders![slot] = total % Self.pointsPerSkillLevel
        if skillPoints[slot] * Self.pointsPerSkillLevel + skillRemainders![slot] > Self.skillUnitCap { skillPoints[slot] = Self.skillUnitCap / Self.pointsPerSkillLevel; skillRemainders![slot] = 0 }
    }
    /// The most skill units a record holds (a kill's gain is cut at 144, `0x47b090`).
    public static let skillUnitCap = 144

    /// A soldier's rank (`0x475550`): 0 below 40 experience, 1 from 40, 2 from 60, 3 from 100. It limits his commendations.
    public static func rank(experience: Int) -> Int { experience >= 100 ? 3 : experience >= 60 ? 2 : experience >= 40 ? 1 : 0 }

    /// The most skill points a soldier can hold: the byte at +0x18 stops the "Commend Unit" button at 120 (`0x458416`), which is 10 of the project's points (12 to a point).
    public static let skillPointCap = 10

    /// Whether "Commend Unit" is offered for the soldier (the gadget is destroyed otherwise, `0x45837a`...`0x45842a`): the player has a decoration left, the soldier has fewer commendations than his rank and under 120 skill points.
    public func canCommend(slot: Int) -> Bool {
        types.indices.contains(slot) && record.commendations > 0 && commendations(of: slot) < Self.rank(experience: experience(of: slot)) && skillPoints[slot] < Self.skillPointCap
    }

    /// "Commend Unit" (`0x45ae00`): the soldier gets a commendation and 12 skill points (a point of the project's), and the player's decorations go down by one.
    @discardableResult
    public mutating func commend(slot: Int) -> Bool {
        guard canCommend(slot: slot) else { return false }
        commendationList = types.indices.map { commendations(of: $0) }
        commendationList?[slot] += 1
        skillPoints[slot] += 1
        record.commendations -= 1
        return true
    }

    /// Writes the list out in full so that it can be changed.
    mutating func materializeExperience() { experienceList = types.indices.map { experience(of: $0) } }

    public mutating func add(type: Int, name: String, skills newSkills: Skills, loadout: Loadout = Loadout()) {
        materializeExperience()
        experienceList?.append(Self.startExperience)
        if commendationList != nil { commendationList?.append(0) }
        skillRemainders?.append(0)
        types.append(type); names.append(name); skills.append(newSkills); skillPoints.append(0); loadouts.append(loadout)
    }

    /// The skill levels a soldier lacks for something that needs `requirement`, summed over the six skills.
    public func skillDeficit(_ requirement: Skills, slot: Int) -> Int {
        let have = skills[slot]
        return max(0, requirement.condition - have.condition) + max(0, requirement.lightWeapon - have.lightWeapon) + max(0, requirement.heavyWeapon - have.heavyWeapon)
            + max(0, requirement.technical - have.technical) + max(0, requirement.medical - have.medical) + max(0, requirement.leadership - have.leadership)
    }

    /// The skill points it takes to give the soldier what needs `requirement`: one for every level he lacks.
    public func skillCost(_ requirement: Skills, slot: Int) -> Int { skillDeficit(requirement, slot: slot) }

    private mutating func raiseSkills(to requirement: Skills, slot: Int) {
        skillPoints[slot] -= skillCost(requirement, slot: slot)
        func up(_ have: inout Int, _ need: Int) { have = max(have, need) }
        up(&skills[slot].condition, requirement.condition); up(&skills[slot].lightWeapon, requirement.lightWeapon); up(&skills[slot].heavyWeapon, requirement.heavyWeapon)
        up(&skills[slot].technical, requirement.technical); up(&skills[slot].medical, requirement.medical); up(&skills[slot].leadership, requirement.leadership)
    }

    /// The groups of equipment of which a soldier carries one (`BuyEquipment` clears the others): the two scanners, the two stimulants, the four armours, the two medic kits.
    public static let exclusiveEquipment: [Set<Int>] = [[0, 1], [3, 4], [10, 11, 12, 13], [15, 16]]

    /// Weapons a soldier can be given: the human ones (ids 0-16, the ones with a picture in `uweapons.LIB`), up to a technical level.
    public static func weaponIDs(_ rules: GameRules, tech: ClosedRange<Int> = 0...98) -> [Int] {
        rules.weapons.filter { $0.key <= 16 && tech.contains($0.value.techLevel) }.keys.sorted()
    }

    /// Equipment a soldier can carry (the entries with tech level 99 are the aliens' own), up to a technical level.
    public static func equipmentIDs(_ rules: GameRules, tech: ClosedRange<Int> = 0...98) -> [Int] {
        rules.equipment.filter { $0.value.techLevel < 99 && tech.contains($0.value.techLevel) }.keys.sorted()
    }

    public func weapon(of slot: Int, rules: GameRules) -> Int { loadouts[slot].weapon ?? rules.unitTypes[types[slot]]?.defaultWeapon ?? 0 }

    /// Buys `id` for the soldier: a weapon replaces the one carried (its cost comes back, `0x45aac7`) and raises his skills to its requirements for skill points. False when the
    /// equipment points or the skill points do not reach.
    public mutating func buyWeapon(_ id: Int, slot: Int, rules: GameRules) -> Bool {
        guard let new = rules.weapons[id], slot < loadouts.count else { return false }
        let old = rules.weapons[weapon(of: slot, rules: rules)]?.cost ?? 0
        guard id != weapon(of: slot, rules: rules), points + old >= new.cost, skillPoints[slot] >= skillCost(new.requirement, slot: slot) else { return false }
        points += old - new.cost
        raiseSkills(to: new.requirement, slot: slot)
        loadouts[slot].weapon = id
        loadouts[slot].hiredFor = nil
        return true
    }

    /// Buys equipment. Another item of the same exclusive group goes (the executable clears the group's flags, `0x475611`...`0x47563d`) **without a refund**: the window pays only the new item's cost (`0x45a9dd` ->
    /// `0x43b060`; the refund of `0x43b010` exists only on the weapon path, `0x45aac7`). The Jet Pack brings the Long Range Scan with it (the code sets that flag, 0x475603, while buying item 7), and a soldier with the Jet Pack
    /// cannot swap it for the Scan Module: that buy does nothing and costs nothing (`0x45a9b6`). There is no limit on the number of pieces. False when nothing was bought.
    public mutating func buyEquipment(_ id: Int, slot: Int, rules: GameRules) -> Bool {
        guard let item = rules.equipment[id], slot < loadouts.count, !loadouts[slot].equipment.contains(id), skillPoints[slot] >= skillCost(item.requirement, slot: slot) else { return false }
        var kit = loadouts[slot].equipment
        if id == Loadout.Item.scanModule, kit.contains(Loadout.Item.jetPack) { return false }
        for group in Self.exclusiveEquipment where group.contains(id) { kit.removeAll { group.contains($0) } }
        guard points >= item.cost else { return false }
        points -= item.cost
        raiseSkills(to: item.requirement, slot: slot)
        kit.append(id)
        if id == 7, !kit.contains(1) { kit.append(1) }
        loadouts[slot].equipment = kit
        loadouts[slot].hiredFor = nil
        return true
    }

    /// Gives the equipment back for its cost (buying an item twice does the same in the executable). The skills it raised stay.
    public mutating func sellEquipment(_ id: Int, slot: Int, rules: GameRules) -> Bool {
        guard slot < loadouts.count, let index = loadouts[slot].equipment.firstIndex(of: id) else { return false }
        points += rules.equipment[id]?.cost ?? 0
        loadouts[slot].equipment.remove(at: index)
        loadouts[slot].hiredFor = nil
        return true
    }

    // MARK: Recruiting

    /// The rows of the recruit window's five buttons (light, storm, heavy, special, commanders), the unit types the executable lists (`0x456165`...; see `RecruitUnits`).
    public static let recruitKinds: [[Int]] = RecruitUnits.kinds

    public typealias Candidate = RecruitUnits.Candidate

    /// The soldiers of a kind: the same every time, as the executable's switch makes them (`RecruitUnits.candidate`).
    public func candidates(kind: Int, rules: GameRules) -> [Candidate] {
        guard Self.recruitKinds.indices.contains(kind) else { return [] }
        return Self.recruitKinds[kind].compactMap { RecruitUnits.candidate(type: $0, rules: rules) }
    }

    /// Hires a candidate into the squad if the points and the places allow: `name` is the text of his type; he comes with his weapon, his equipment, his skills and experience, and the skill points the buys left him.
    public mutating func hire(_ candidate: Candidate, name: String, places: Int) -> Bool {
        guard count < places, points >= candidate.cost else { return false }
        points -= candidate.cost
        materializeExperience()
        experienceList?.append(candidate.experience)
        if commendationList != nil { commendationList?.append(0) }
        skillRemainders?.append(0)
        types.append(candidate.type); names.append(name); skills.append(candidate.skills); skillPoints.append(candidate.skillPoints)
        loadouts.append(Loadout(weapon: candidate.weapon, equipment: candidate.equipment, hiredFor: candidate.cost))
        return true
    }

    /// The most soldiers of one player the pool holds (`0x1e`, `0x4789cx`: the scan for a free record stops at 30).
    public static let poolSize = 30

    /// What a soldier fetches when he is sold back (`0x45b713`: ten times the byte +0x5a of his record). A hired mercenary's byte is the price he was hired for in tens (`0x45bb6d`, written as the window puts him into the pool); the
    /// basic recruit's creator (`0x478b30`) and every purchase in the Upgrade menu (`0x45abd4`) write the value `0x4776e0` works out, (weapon + equipment + 50) / 10, a jet pack taking the cost of item 1 off again (`0x47771b`).
    public func saleValue(of slot: Int, rules: GameRules) -> Int {
        if let price = loadouts[slot].hiredFor { return price }
        let kit = loadouts[slot].equipment
        var sum = rules.weapons[weapon(of: slot, rules: rules)]?.cost ?? 0
        sum += kit.reduce(0) { $0 + (rules.equipment[$1]?.cost ?? 0) }
        if kit.contains(Loadout.Item.jetPack) { sum -= rules.equipment[Loadout.Item.longRangeScan]?.cost ?? 0 }
        return (sum + 50) / 10 * 10
    }

    /// The Unit Menu's row icon, outside a campaign only (`0x459c29`): the soldier leaves the squad for his value in equipment points, at once and without a question (`0x45b713`, then `0x478b70`, which closes the pool up).
    public mutating func sell(slot: Int, rules: GameRules) {
        guard types.indices.contains(slot) else { return }
        points += saleValue(of: slot, rules: rules)
        materializeExperience()
        types.remove(at: slot); names.remove(at: slot); skills.remove(at: slot); skillPoints.remove(at: slot); loadouts.remove(at: slot)
        experienceList?.remove(at: slot)
        if commendationList?.indices.contains(slot) == true { commendationList?.remove(at: slot) }
        if skillRemainders?.indices.contains(slot) == true { skillRemainders?.remove(at: slot) }
    }

    /// What "Recruit unit" of the Unit Menu costs when it makes a basic soldier (`0x45b81f`: the cost of the first weapon, `[0x51b2fe]`, plus 0x32).
    public func basicRecruitCost(rules: GameRules) -> Int { (rules.weapons[0]?.cost ?? 0) + 0x32 }

    /// "Recruit unit" without the window (`0x45b81f`...`0x45b868`, the creator `0x4789b0`): in a campaign always, in an instant-action game with mercenary mode off. It costs `basicRecruitCost` (nothing happens if the points
    /// do not reach, or the pool is full) and makes a `Human Soldier` of the player's number (`[+0x4c]` = the player: type 0 for the first player), named by `"Soldier %d"` with his place in the pool, with no skills, the unit
    /// type's own weapon and no equipment. **The skill points of the game's options come in here only:** for a game that is not a campaign the soldier gets experience and skill points of 12 for every point of the option, and fire points of
    /// that many or 3 at least (`0x478a73`...`0x478a95`); in a campaign the number is 0. `levels` is that option (6 at the start of an instant-action game).
    @discardableResult
    public mutating func recruitBasic(rules: GameRules, levels: Int, player: Int = 0) -> Bool {
        guard count < Self.poolSize, points >= basicRecruitCost(rules: rules), rules.unitTypes[player] != nil else { return false }
        points -= basicRecruitCost(rules: rules)
        let number = count + 1
        materializeExperience()
        experienceList?.append(levels * Self.pointsPerSkillLevel)
        if commendationList != nil { commendationList?.append(0) }
        skillRemainders?.append(0)
        types.append(player); names.append("Soldier \(number)"); skills.append(Skills()); skillPoints.append(levels); loadouts.append(Loadout())
        return true
    }
}
