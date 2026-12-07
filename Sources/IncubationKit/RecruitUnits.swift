import Foundation

/// The soldiers the Recruit window offers, as the executable makes them: **no random candidates, no invented names.** The window (`0x456640`, the refresh `0x455fd0`; the row list is made at `0x456165`...`0x45657b`) fills up to
/// five rows for the button pressed with the unit *types* of the kind, and each row's record is made by `0x476260 (record, type, &price, &...)`, a switch over the 23 types that can be hired: the record gets the name of a text
/// (`Txtmod_h` 140...163: "Squad Leader", "Fast Light Infantry", ...), a weapon bought with `BuyWeapon` (`0x475680`), a few pieces of equipment bought with `BuyEquipment` (`0x4755d0`; each buy raises the skills to the item's
/// requirements, `0x47a600` / `0x47a6e0`), an experience (+0x17, with the fire points +0x19 a twelfth of it) and its **price**: the weapon's cost plus the cost of every piece bought plus a constant of the type, then 0x32
/// (`0x477600`). The window prints the price rounded down to ten (`0x455ec3`: the multiply by 0x66666667) and a click pays that (`0x45bb6d`...`0x45bbea`: `0x43b060 (player, price / 10 * 10)`) and puts the record in the pool
/// (`0x478c10`). The skill points the soldier keeps (+0x18) are the **largest number of levels one buy raised** (`0x477608`: `mov [ebp+0x18], bl`, with bl the largest of the buys' results).
///
/// The kinds' rows, with `[0x509a40]` = 1 (the game is installed; the project always acts so): light 0, 1, 2, 3; storm 10...14; heavy 20...23; special 30, 31, 32, 33, 35; commanders 40...44.
public enum RecruitUnits {
    public struct Spec: Sendable {
        /// The `Txtmod_h` text that names the unit.
        public let nameText: Int
        public let weapon: Int
        /// The pieces of equipment in the order they are bought.
        public let equipment: [Int]
        /// The experience byte (+0x17); 0 where the case sets none.
        public let experience: Int
        /// The constant of the price: what the case adds and subtracts besides the items' costs, with the final 0x32 included.
        public let priceBase: Int
    }

    /// The rows of each of the five buttons.
    public static let kinds: [[Int]] = [[0, 1, 2, 3], [10, 11, 12, 13, 14], [20, 21, 22, 23], [30, 31, 32, 33, 35], [40, 41, 42, 43, 44]]

    public static let specs: [Int: Spec] = [
        0: Spec(nameText: 140, weapon: 2, equipment: [8, 10, 14, 5], experience: 120, priceBase: 170),
        1: Spec(nameText: 141, weapon: 4, equipment: [8, 11, 14, 5], experience: 132, priceBase: 180),
        2: Spec(nameText: 142, weapon: 6, equipment: [8, 12, 14, 5], experience: 0, priceBase: 130),
        3: Spec(nameText: 162, weapon: 15, equipment: [8, 12, 14, 4, 18], experience: 0, priceBase: 150),
        10: Spec(nameText: 143, weapon: 1, equipment: [3, 14], experience: 60, priceBase: 0),
        11: Spec(nameText: 144, weapon: 2, equipment: [10], experience: 96, priceBase: 50),
        12: Spec(nameText: 145, weapon: 3, equipment: [10], experience: 96, priceBase: 80),
        13: Spec(nameText: 146, weapon: 4, equipment: [10], experience: 108, priceBase: 90),
        14: Spec(nameText: 163, weapon: 16, equipment: [11], experience: 96, priceBase: 60),
        20: Spec(nameText: 147, weapon: 2, equipment: [12, 14], experience: 108, priceBase: 120),
        21: Spec(nameText: 148, weapon: 5, equipment: [12, 14, 3], experience: 132, priceBase: 140),
        22: Spec(nameText: 149, weapon: 6, equipment: [12, 4, 14], experience: 0, priceBase: 50),
        23: Spec(nameText: 160, weapon: 14, equipment: [12, 4, 14], experience: 144, priceBase: 210),
        30: Spec(nameText: 150, weapon: 11, equipment: [11, 5, 4, 14], experience: 48, priceBase: 450),
        31: Spec(nameText: 151, weapon: 8, equipment: [11], experience: 0, priceBase: 170),
        32: Spec(nameText: 152, weapon: 7, equipment: [13, 6, 14, 3], experience: 120, priceBase: 160),
        33: Spec(nameText: 153, weapon: 10, equipment: [10, 14, 5], experience: 96, priceBase: 330),
        35: Spec(nameText: 161, weapon: 13, equipment: [11, 14], experience: 120, priceBase: 320),
        40: Spec(nameText: 155, weapon: 2, equipment: [0, 10, 9], experience: 120, priceBase: 110),
        41: Spec(nameText: 156, weapon: 2, equipment: [1, 11], experience: 132, priceBase: 160),
        42: Spec(nameText: 157, weapon: 1, equipment: [15, 10], experience: 84, priceBase: 120),
        43: Spec(nameText: 158, weapon: 1, equipment: [16, 11], experience: 84, priceBase: 120),
        44: Spec(nameText: 159, weapon: 2, equipment: [7, 10, 5, 14], experience: 144, priceBase: 180),
    ]

    /// A soldier for hire.
    public struct Candidate: Sendable, Equatable {
        public let type: Int
        /// The unit's name text (`Txtmod_h`), which the caller fills in.
        public let nameText: Int
        public let skills: Skills
        /// What he starts with to spend (`+0x18` in levels).
        public let skillPoints: Int
        public let experience: Int
        public let weapon: Int
        public let equipment: [Int]
        /// The price as the window prints and charges it: the case's sum rounded down to ten.
        public let cost: Int
    }

    /// Makes the record of a type (`0x476260`). Nil for a type that cannot be hired.
    public static func candidate(type: Int, rules: GameRules) -> Candidate? {
        guard let spec = specs[type] else { return nil }
        var skills = Skills()
        var most = 0
        var price = spec.priceBase
        func raise(to requirement: Skills) {
            let before = skills
            skills = Skills(condition: max(before.condition, requirement.condition), lightWeapon: max(before.lightWeapon, requirement.lightWeapon), heavyWeapon: max(before.heavyWeapon, requirement.heavyWeapon),
                            technical: max(before.technical, requirement.technical), medical: max(before.medical, requirement.medical), leadership: max(before.leadership, requirement.leadership))
            most = max(most, skills.total - before.total)
        }
        if let weapon = rules.weapons[spec.weapon] { raise(to: weapon.requirement); price += weapon.cost }
        var flags = Set<Int>()
        for id in spec.equipment {
            guard let item = rules.equipment[id] else { continue }
            raise(to: item.requirement); price += item.cost
            // `BuyEquipment`'s groups: buying one of a group clears the others (`0x4755fe`...`0x47563d`); the Jet Pack (7) brings the Long Range Scan with it (`0x475603`).
            for group in Roster.exclusiveEquipment where group.contains(id) { flags.subtract(group) }
            flags.insert(id)
            if id == 7 { flags.insert(1) }
        }
        return Candidate(type: type, nameText: spec.nameText, skills: skills, skillPoints: most, experience: spec.experience, weapon: spec.weapon, equipment: flags.sorted(), cost: price / 10 * 10)
    }

    /// The numbers the row prints for a candidate, as the executable's helpers give them for his record: `0x475240` the hit points (the type's plus a twelfth of the experience, 15 at most), `0x475120` the fire points (a twelfth of the experience, 3 at least;
    /// 255 for a type whose own is 255), `0x475160` the action points (`GameState.actionPointLimit`), `0x475490` and `0x4754f0` the armour (the type's own, or the worn armour's for the soldiers whose own is 255).
    public struct Figures: Sendable, Equatable {
        public let hitPoints: Int, firePoints: Int, actionPoints: Int, frontArmour: Int, rearArmour: Int
    }

    public static func figures(of candidate: Candidate, rules: GameRules) -> Figures {
        let type = rules.unitTypes[candidate.type]
        let twelfth = candidate.experience / Roster.pointsPerSkillLevel
        let hitPoints = min(15, (type?.hitPoints ?? 0) + twelfth)
        let fire = type?.firePoints == 255 ? 255 : max(3, twelfth)
        let worn = GameState.armour(for: candidate.equipment)
        let front = type.map { $0.frontArmour == 255 ? worn.front : $0.frontArmour } ?? worn.front
        let rear = type.map { $0.rearArmour == 255 ? worn.rear : $0.rearArmour } ?? worn.rear
        return Figures(hitPoints: hitPoints, firePoints: fire, actionPoints: GameState.actionPointLimit(base: type?.movementPoints ?? 0, equipment: candidate.equipment, firePoints: fire == 255 ? 3 : fire),
                       frontArmour: front, rearArmour: rear)
    }
}
