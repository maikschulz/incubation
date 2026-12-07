import Foundation

/// The counters the executable keeps for each player and shows in the mission report (`0x509f48`, 40 bytes a player; the report `0x45e3c5`...`0x45e459` prints, for "In Mission" and "In Campaign", the pairs at +0 and +4, +8 and +0xc, +0x10 and +0x14, +0x18 and
/// +0x1c as Kills, Losses, Commendations and Result of `Txtmod_d` 20...23).
///
/// * **Kills** (`0x43b810`, called with the killer): one for the killer's owner when a unit of another owner dies by a shot and the victim is not unorganic (species 2, `0x46bf5f`).
/// * **Losses** (`0x43b8d0`, called with the victim by the shot's kill `0x46bf6e`, the blast's `0x4704fd`, the script's deaths `0x413363`...`0x415653` and a weapon's technical problems `0x46d33c`): one for the victim's owner when it is one of the players' (owner below 4) and
///   of a unit type up to 30 that is not the spider (type 24).
/// * **Fallen** (`0x43b860`, the same filter; by a shot only when the killer is of another owner, by a blast always): the second counter the report prints beside the Losses and the player's decorations byte (`0x509efc`) which "Commend Unit" spends.
/// * **Result** (`0x43ba10`, at the end of the mission): kills x the difficulty (1, 2 or 3 for the settings 0, 1, 2) less twice the losses plus 100 for a won mission (the script's `SetGameControl (player, 1)`; 2 and 3 give 200 and 300, a lost one -100).
public struct MissionStatistics: Sendable, Equatable, Codable {
    public var kills = 0
    public var losses = 0
    public var fallen = 0
    public init(kills: Int = 0, losses: Int = 0, fallen: Int = 0) { self.kills = kills; self.losses = losses; self.fallen = fallen }

    /// The mission's Result (`0x43baeb`...`0x43baf9`): `bonus` is 100 for a success (`SetGameControl (0, 1)`), 200 and 300 for the better ones and -100 for a lost mission.
    public func result(difficulty: Int, bonus: Int) -> Int { kills * (min(max(difficulty, 0), 2) + 1) - 2 * losses + bonus }
}

extension GameState {
    /// Takes in the deaths since the last call (every unit at 0 hit points that has not been counted): `killer` is the unit whose shot caused them (nil for a blast, a mine or a script: no kill and, by a script, no "fallen").
    /// A unit of a species that is unorganic (barrels, cases) is not counted at all (`0x46bf5f`).
    mutating func settleDeaths(killer: Int? = nil, scripted: Bool = false) {
        for index in units.indices where units[index].hitPoints <= 0 && !countedDeaths.contains(index) {
            countedDeaths.insert(index)
            let victim = units[index]
            guard rules.unitTypes[victim.typeID]?.species != 2 else { continue }
            if let killer, units.indices.contains(killer), units[killer].owner != victim.owner, units[killer].isHuman { statistics.kills += 1 }
            guard victim.isHuman, victim.typeID <= 30, victim.typeID != Self.spiderTypeID else { continue }
            statistics.losses += 1
            if scripted { continue }
            if let killer, units.indices.contains(killer), units[killer].owner == victim.owner { continue }
            statistics.fallen += 1
        }
    }

    /// The counters as they stand with every death taken in (a death nobody settled counts as a blast's).
    public var currentStatistics: MissionStatistics {
        var copy = self
        copy.settleDeaths()
        return copy.statistics
    }
}
