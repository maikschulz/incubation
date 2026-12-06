import Foundation

/// What a mission came to, as the report window after it shows (`Menu_c.lcl`, `Txtmod_d`): kills and losses, the "Result", the equipment points found, and the soldiers
/// with the most kills ("Best Units").
///
/// *Assumed:* the Result is 12 times the experience of the enemies killed (one real report shows 10 kills and a Result of 120; the 12 is the cost of a skill level in
/// skill points), and a blast's kills count for the soldier who set it off.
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
    public init(soldiers: [Soldier], equipmentGained: Int, commendations: Int = 0) { self.soldiers = soldiers; self.equipmentGained = equipmentGained; self.commendations = commendations }

    public var kills: Int { soldiers.reduce(0) { $0 + $1.kills } }
    public var losses: Int { soldiers.filter { !$0.survived }.count }
    public var experience: Int { soldiers.reduce(0) { $0 + $1.experience } }
    public var result: Int { experience * Roster.pointsPerSkillLevel }
    /// The soldiers with kills, the most first.
    public var best: [Soldier] { soldiers.filter { $0.kills > 0 }.sorted { $0.kills > $1.kills } }
}

extension GameState {
    public var report: MissionReport {
        MissionReport(soldiers: squad.map { soldier in
            let joiner = soldier.joinsSquad && soldier.isAlive && soldier.position != nil
                ? MissionReport.Joiner(typeID: soldier.typeID, name: soldier.name, weapon: soldier.weaponID, equipment: soldier.equipment, skills: soldier.skills,
                                       skillPoints: (soldier.skillBase + soldier.experience) / Roster.pointsPerSkillLevel, experience: soldier.experienceTotal + soldier.experience)
                : nil
            return MissionReport.Soldier(name: soldier.name, kills: soldier.kills, experience: soldier.experience, survived: soldier.isAlive, fromMap: soldier.fromMap, joiner: joiner)
        },
                      equipmentGained: equipmentPoints, commendations: scriptGameControl[11] ?? 0)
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
    /// Takes the results of a won mission into the squad: the equipment points found, skill points for the experience each soldier earned (*assumed:* one a point of
    /// experience: the Result of 120 in a real report is 10 points of the code's 12 units), the totals, and the dead leave the squad.
    public mutating func finish(_ report: MissionReport) {
        points += report.equipmentGained
        materializeExperience()
        // The report lists the map's own soldiers too (Casso stands first); the roster's slots are the campaign's squad in the order it was deployed.
        let squad = report.soldiers.filter { !$0.fromMap }
        for (slot, soldier) in squad.enumerated() where slot < count { skillPoints[slot] += soldier.experience; experienceList?[slot] += soldier.experience }
        record.kills += report.kills
        record.losses += report.losses
        record.commendations += report.commendations
        record.result += report.result
        for (slot, soldier) in squad.enumerated().reversed() where !soldier.survived && slot < count {
            types.remove(at: slot); names.remove(at: slot); skills.remove(at: slot); skillPoints.remove(at: slot); loadouts.remove(at: slot); experienceList?.remove(at: slot); if commendationList?.indices.contains(slot) == true { commendationList?.remove(at: slot) }
        }
        // `0x478e50` takes every soldier of the player still on the field who carries the flag into the pool, at the first free slot: the map's named soldiers join the squad for good.
        for soldier in report.soldiers where soldier.fromMap {
            guard let joiner = soldier.joiner else { continue }
            materializeExperience()
            types.append(joiner.typeID); names.append(joiner.name); skills.append(joiner.skills); skillPoints.append(joiner.skillPoints)
            loadouts.append(Loadout(weapon: joiner.weapon, equipment: joiner.equipment))
            experienceList?.append(joiner.experience)
            commendationList?.append(0)
        }
    }
}
