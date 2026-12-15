import Foundation

/// What a place on the campaign map is and what it does, as the executable has it (`LocationHandling` 0x45c7d0: location number to action; `CreateLocationMap`
/// 0x431420: which places are open at each step of a campaign).
public struct CampaignTable: Sendable {
    public enum Kind: Sendable, Equatable {
        /// An upgrade place (the supply shuttle, the fort...): the soldiers are equipped there. The number is the executable's (`upgrade_<n>` maps).
        case upgrade(Int)
        /// A dialogue: a cut-scene (`Video/Dialog_<nn>`, or 1 for the closing sequence) plays.
        case dialogue(sequence: Int)
        case battle(mission: String)
        case unused

        public var isBattle: Bool { if case .battle = self { true } else { false } }
        public var isUpgrade: Bool { if case .upgrade = self { true } else { false } }
    }

    /// The places open at each step; step 1 starts the first campaign, step 40 the second. A battle won moves the campaign one step on.
    public let steps: [Int: [Int]]
    private let kinds: [Int: Kind]

    init(steps: [Int: [Int]], kinds: [Int: Kind]) { self.steps = steps; self.kinds = kinds }

    public func kind(of location: Int) -> Kind { kinds[location] ?? .unused }

    /// The mission map of a battle place.
    public func mission(of location: Int) -> String? { if case .battle(let mission) = kind(of: location) { mission } else { nil } }

    /// The tech levels on offer at each upgrade place, from `LocationHandling` (`0x45c7d0`): each place's case stores a minimum and a maximum in `[0x510c5c]` / `[0x510c5d]`, and the item iterators `0x47a120` (weapons, tech byte at
    /// +0x38 of a 99-byte record at `0x51b2c0`) and `0x47a000` (equipment) list the entries whose tech level lies in it, both ends included. The key is the place's own number (`upgrade_<n>`), not its place on the map.
    public static let techRanges: [Int: ClosedRange<Int>] = [
        1: 0...0, 2: 0...3, 3: 0...4, 4: 1...1, 5: 9...9, 6: 0...5, 7: 0...9, 8: 0...2,
        210: 0...0, 211: 0...1, 212: 0...2, 213: 0...3, 214: 3...3, 215: 0...4, 216: 0...9,
    ]

    /// The place whose case in `LocationHandling` sets `[0x510c5e]` to 1 (`0x45cae1`, the case of place 8, found through the jump table `0x45cf2c` and the index bytes `0x45cf8c`): the Unit Menu keeps its "Recruit unit" button (gadget 27 of
    /// `SelectUnits`) while the flag is set, and the executable removes it (`0x459bb1`) when it is 0. Only place 216 clears it again (`0x45cde3`); no other place writes it, so it stays set through the places after 8 (and is 0 at the start of a campaign).
    public static let recruitPlaces: Set<Int> = [8]
    public static let recruitClearingPlaces: Set<Int> = [216]

    /// The step after a battle is won: **the one that offers the place of the mission the won mission's script names next** (`EnterNameOfNextMap`), the step after it where the script names no campaign place. So the missions follow each other
    /// as the scripts chain them: *Way to the Power Station* and *Street Fight Area* (both name `_C_104`) are each followed by *The Portal* (place 58, step 8), the one by *Enter the Power Station* (place 55, step 5: **backwards**, the step
    /// numbers are only labels of what the map shows), and *Way to the Fort A* and *B* (both `_C_112`) by *In Front of the Fort* (the user's reports of the real game). *The executable's own rule was not found*: its step counter only
    /// counts up by one (`0x455481`) and the place numbers 55-58 are out of the order of the missions (`_C_105`-`_C_107`, `_C_104`); this is read from the scripts, which agree with the reports. `nextMission` gives a mission's follow-up.
    public func stepAfterWin(at location: Int, step: Int, nextMission: (String) -> String?) -> Int {
        guard let mission = mission(of: location), let next = nextMission(mission),
              let target = steps.values.joined().first(where: { self.mission(of: $0) == next }),
              let reached = steps.keys.sorted().first(where: { (steps[$0] ?? []).contains(target) }) else { return step + 1 }
        return reached
    }

    public static let firstStep = [1: 1, 2: 40]
    /// The step after which a campaign is over: 34 ends the first (the spaceport), 79 the second.
    public static let lastStep = [1: 34, 2: 79]

    public static let standard = CampaignTable(steps: generatedSteps, kinds: generatedKinds)

    static let generatedKinds: [Int: Kind] = {
        var kinds: [Int: Kind] = [:]
        for (location, number) in [1: 1, 2: 2, 3: 6, 4: 4, 5: 5, 6: 3, 7: 7, 8: 8, 210: 210, 211: 211, 212: 212, 213: 213, 214: 214, 215: 215, 216: 216] { kinds[location] = .upgrade(number) }
        for (location, sequence) in [10: 2, 11: 3, 12: 7, 13: 7, 14: 7, 15: 7, 16: 1, 17: 1, 18: 1, 19: 1, 20: 1, 21: 1, 22: 14, 23: 15] { kinds[location] = .dialogue(sequence: sequence) }
        // Battle places 51-87 and 90-129 run through the missions `_C_100`... except 55-58: 55 is `_C_105`, 56 `_C_106`, 57 `_C_107` and 58 `_C_104` (the table at 0x45c538 read case by case, 2026-12-08;
        // this was `_C_105` for both 55 and 56, `_C_106` for 57 and no `_C_107` at all).
        for location in 51...87 { kinds[location] = .battle(mission: String(format: "_C_%d", 100 + location - 51)) }
        kinds[55] = .battle(mission: "_C_105"); kinds[56] = .battle(mission: "_C_106"); kinds[57] = .battle(mission: "_C_107"); kinds[58] = .battle(mission: "_C_104")
        for location in 90...129 { kinds[location] = .battle(mission: String(format: "_C_%d", 140 + location - 90)) }
        return kinds
    }()
}
