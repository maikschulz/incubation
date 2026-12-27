import Foundation

/// What a mission came to, as the report window after it shows (`Menu_c.lcl`, `Txtmod_d`): kills and losses, the "Result", the equipment points found, and the soldiers
/// with the most kills ("Best Units").
///
/// The Kills, Losses and Result are the executable's counters (`MissionStatistics`): Result = kills x (difficulty + 1) - 2 x losses + 100 for a success (one real report shows 10 kills and a Result of 120: difficulty 1, no losses).
/// Kills are those of the soldiers' own shots; what a blast kills goes to nobody (`0x46bfd7`).
public struct MissionReport: Sendable, Equatable {
    public struct Soldier: Sendable, Equatable {
        public let name: String
        public let kills: Int
        public let experience: Int
        public let survived: Bool
        /// A soldier the map placed (not one of the campaign's squad), and what he brings along if he joins the squad (`Casso`, `LevelMap.Unit.joinsSquad`): nil when he does not join or did not survive.
        public let fromMap: Bool
        public let joiner: Joiner?
        public init(name: String, kills: Int, experience: Int, survived: Bool, fromMap: Bool = false, joiner: Joiner? = nil) {
            self.name = name; self.kills = kills; self.experience = experience; self.survived = survived; self.fromMap = fromMap; self.joiner = joiner
        }
    }
    public struct Joiner: Sendable, Equatable {
        public let typeID: Int, name: String, weapon: Int, equipment: [Int], skills: Skills
        /// Skill levels to spend (the code's units / 12) and the experience score at the end of the mission.
        public let skillPoints: Int, experience: Int
        public init(typeID: Int, name: String, weapon: Int, equipment: [Int], skills: Skills, skillPoints: Int, experience: Int) {
            self.typeID = typeID; self.name = name; self.weapon = weapon; self.equipment = equipment; self.skills = skills; self.skillPoints = skillPoints; self.experience = experience
        }
    }

    /// The squad in the order it was deployed.
    public let soldiers: [Soldier]
    public let equipmentGained: Int
    /// The commendations the squad earned: the mission script's `SetGameControl (11, n)` (`0x440770` stores it in the global slot 11, which `0x43bb4a` adds to each player's decorations at the end).
    public let commendations: Int
    /// The executable's counters for the mission, with the difficulty setting and the verdict's bonus (100 for a success, 200 and 300 for the better ones, -100 for a lost mission); nil for a report made by hand.
    public let statistics: MissionStatistics?
    public let difficulty: Int
    public let bonus: Int
    public init(soldiers: [Soldier], equipmentGained: Int, commendations: Int = 0, statistics: MissionStatistics? = nil, difficulty: Int = 0, bonus: Int = 100) {
        self.soldiers = soldiers; self.equipmentGained = equipmentGained; self.commendations = commendations
        self.statistics = statistics; self.difficulty = difficulty; self.bonus = bonus
    }

    public var kills: Int { statistics?.kills ?? soldiers.reduce(0) { $0 + $1.kills } }
    public var losses: Int { statistics?.losses ?? soldiers.filter { !$0.survived }.count }
    /// The soldiers the enemy killed: each is decorated (`0x43b860` adds one to the player's decorations byte `0x509efc`).
    public var fallen: Int { statistics?.fallen ?? 0 }
    /// The decorations the mission adds: the script's commendations and the fallen.
    public var decorations: Int { commendations + fallen }
    public var experience: Int { soldiers.reduce(0) { $0 + $1.experience } }
    public var result: Int { statistics?.result(difficulty: difficulty, bonus: bonus) ?? experience * Roster.pointsPerSkillLevel }
    /// The "Best Units" (`0x45eb90`, with `0x47b1e0` choosing): up to **three** units, the most kills first, a tie going to the lower record (`0x47b1e0` replaces its choice only by a strictly higher number), each with at least one kill
    /// and **hit points left**: the list reads the live records only, so a fallen soldier is not in it.
    public var best: [Soldier] {
        let alive = soldiers.enumerated().filter { $0.element.survived && $0.element.kills > 0 }
        return Array(alive.sorted { ($0.element.kills, -$0.offset) > ($1.element.kills, -$1.offset) }.prefix(3).map(\.element))
    }
}

extension GameState {
    public var report: MissionReport {
        // The script's `SetGameControl (0, n)` sets the verdict (`0x47d924`: 1, 2, 3 are the codes 2, 3, 4 of the success, the outstanding and the glorious one); a lost mission is code 5 (`0x43bb17`: no commendations then).
        let lost = phase != .finished(.won)   // a mission given up counts as lost
        // A fallen soldier's record that the creator reused still stands in its place (`overwrittenSoldiers`).
        let listed = units.indices.compactMap { index -> Combatant? in
            if units[index].isHuman { return units[index].freeRecord ? nil : units[index] }
            return overwrittenSoldiers[index]
        }
        return MissionReport(soldiers: listed.map { soldier in
            let joiner = soldier.joinsSquad && soldier.isAlive && soldier.position != nil
                ? MissionReport.Joiner(typeID: soldier.typeID, name: soldier.name, weapon: soldier.weaponID, equipment: soldier.equipment, skills: soldier.skills,
                                       skillPoints: (soldier.skillBase + soldier.experience) / Roster.pointsPerSkillLevel, experience: soldier.experienceTotal + soldier.experience)
                : nil
            return MissionReport.Soldier(name: soldier.name, kills: soldier.kills, experience: soldier.experience, survived: soldier.isAlive, fromMap: soldier.fromMap, joiner: joiner)
        },
                      equipmentGained: equipmentPoints, commendations: lost ? 0 : scriptGameControl[11] ?? 0,
                      statistics: currentStatistics, difficulty: difficulty, bonus: lost ? -100 : 100 * min(max(scriptGameControl[0] ?? 1, 1), 3))
    }
}

/// The campaign's running totals, shown in the report's "In Campaign" block.
public struct CampaignRecord: Sendable, Equatable, Codable {
    public var kills = 0
    public var losses = 0
    public var result = 0
    public var commendations = 0
    public init() {}
}

extension Roster {
    /// Takes the results of a won mission into the squad: the equipment points found, the experience each soldier earned (the kills' gain in the code's units, which the record's skill points
    /// +0x18 take as well, 12 to a level, `0x47b090`: `gainSkill`), the totals, and the dead leave the squad.
    public mutating func finish(_ report: MissionReport) {
        points += report.equipmentGained
        materializeExperience()
        // The report lists the map's own soldiers too (Casso stands first); the roster's slots are the campaign's squad in the order it was deployed.
        let squad = report.soldiers.filter { !$0.fromMap }
        for (slot, soldier) in squad.enumerated() where slot < count { gainSkill(slot: slot, units: soldier.experience); experienceList?[slot] += soldier.experience }
        record.kills += report.kills
        record.losses += report.losses
        record.commendations += report.decorations
        record.result += report.result
        for (slot, soldier) in squad.enumerated().reversed() where !soldier.survived && slot < count {
            types.remove(at: slot); names.remove(at: slot); skills.remove(at: slot); skillPoints.remove(at: slot); loadouts.remove(at: slot); experienceList?.remove(at: slot); if commendationList?.indices.contains(slot) == true { commendationList?.remove(at: slot) }; if skillRemainders?.indices.contains(slot) == true { skillRemainders?.remove(at: slot) }
        }
        // `0x478e50` takes every soldier of the player still on the field who carries the flag into the pool, at the first free slot: the map's named soldiers join the squad for good.
        for soldier in report.soldiers where soldier.fromMap {
            guard let joiner = soldier.joiner else { continue }
            materializeExperience()
            types.append(joiner.typeID); names.append(joiner.name); skills.append(joiner.skills); skillPoints.append(joiner.skillPoints)
            loadouts.append(Loadout(weapon: joiner.weapon, equipment: joiner.equipment))
            experienceList?.append(joiner.experience)
            commendationList?.append(0)
            skillRemainders?.append(0)
        }
    }
}
