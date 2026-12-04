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

    public static let firstStep = [1: 1, 2: 40]
    /// The step after which a campaign is over: 34 ends the first (the spaceport), 79 the second.
    public static let lastStep = [1: 34, 2: 79]

    public static let standard = CampaignTable(steps: generatedSteps, kinds: generatedKinds)

    static let generatedKinds: [Int: Kind] = {
        var kinds: [Int: Kind] = [:]
        for (location, number) in [1: 1, 2: 2, 3: 6, 4: 4, 5: 5, 6: 3, 7: 7, 8: 8, 210: 210, 211: 211, 212: 212, 213: 213, 214: 214, 215: 215, 216: 216] { kinds[location] = .upgrade(number) }
        for (location, sequence) in [10: 2, 11: 3, 12: 7, 13: 7, 14: 7, 15: 7, 16: 1, 17: 1, 18: 1, 19: 1, 20: 1, 21: 1, 22: 14, 23: 15] { kinds[location] = .dialogue(sequence: sequence) }
        // Battle places 51-87 and 90-129 run through the missions `_C_100`... with two swaps (55 is `_C_105`, 58 is `_C_104`).
        for location in 51...87 { kinds[location] = .battle(mission: String(format: "_C_%d", 100 + location - 51)) }
        kinds[55] = .battle(mission: "_C_105"); kinds[58] = .battle(mission: "_C_104")
        for location in 90...129 { kinds[location] = .battle(mission: String(format: "_C_%d", 140 + location - 90)) }
        return kinds
    }()
}
