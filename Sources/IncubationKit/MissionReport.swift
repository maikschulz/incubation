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
        public init(name: String, kills: Int, experience: Int, survived: Bool) {
            self.name = name; self.kills = kills; self.experience = experience; self.survived = survived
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
        MissionReport(soldiers: squad.map { MissionReport.Soldier(name: $0.name, kills: $0.kills, experience: $0.experience, survived: $0.isAlive) },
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
        for (slot, soldier) in report.soldiers.enumerated() where slot < count { skillPoints[slot] += soldier.experience; experienceList?[slot] += soldier.experience }
        record.kills += report.kills
        record.losses += report.losses
        record.commendations += report.commendations
        record.result += report.result
        for (slot, soldier) in report.soldiers.enumerated().reversed() where !soldier.survived && slot < count {
            types.remove(at: slot); names.remove(at: slot); skills.remove(at: slot); skillPoints.remove(at: slot); loadouts.remove(at: slot); experienceList?.remove(at: slot); if commendationList?.indices.contains(slot) == true { commendationList?.remove(at: slot) }
        }
    }
}
