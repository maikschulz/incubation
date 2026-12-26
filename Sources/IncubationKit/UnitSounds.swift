/// The sounds the executable picks by the kind of unit and weapon: the steps of a walk, and the weapon's sound where a shot arrives. The cries are `Cries`.
public enum UnitSounds {
    /// `aStartWalkAnimationSound` (`0x40e640`): a unit type's step file, the number the walk's draws count to between two steps (`[0x4faecc]`) and its `SetVolumeCtrl` entry.
    public struct Step: Equatable, Sendable {
        public let name: String
        public let interval: Int
        public let volumeEntry: Int
    }

    public static func step(type: Int) -> Step? {
        switch type {
        case 0...3, 21...23, 25, 26: Step(name: "mhuman", interval: 4, volumeEntry: 62)
        case 20: Step(name: "mcombot", interval: 8, volumeEntry: 90)
        case 24: Step(name: "mdecther", interval: 2, volumeEntry: 45)   // the Spider: a tap of 0.09 s every 0.15 s
        case 52, 65, 66: Step(name: "mdecther", interval: 2, volumeEntry: 91)
        case 54: Step(name: "msqueether", interval: 5, volumeEntry: 93)
        case 59: Step(name: "malien", interval: 7, volumeEntry: 92)
        case 50, 51, 53, 55...58, 60, 64, 67, 68: Step(name: "malien", interval: 5, volumeEntry: 92)
        default: nil   // barrels, blocks and the Norc'Yn: "no walksound!"
        }
    }

    /// The sound of a weapon's shot where it arrives, hit or miss (`0x40c822`, played at `0x40e217`).
    public static func impact(weapon: Int) -> String? {
        switch weapon {
        case 0...6, 12, 41: "ricochet"
        case 8, 11, 13, 44: "explosion2"
        case 23, 25, 26, 29: "aexplosion"
        default: nil
        }
    }
}

/// The cry of a shot or a blast (`0x40c920`...`0x40cbd6`, played at `0x40e1e8`): one, however many it reaches; its kind by the worst result, its voice by the last unit hit. The three files of a set take turns, a species'
/// hit and kill sharing the turn (`[0x4fc018]` for the humans, `[0x4fc01c]` for the aliens).
public struct Cries: Sendable {
    private var human = 0, alien = 0

    public init() {}

    public mutating func cry(type: Int, species: Int, killed: Bool) -> String? {
        let name: String
        switch species {
        case 0:
            name = "\(killed ? "sp_hum" : "s_hum")_\(human)"
            human = (human + 1) % 3
        case 1:
            name = "\(killed ? "sp_hum" : "s_ali")_\(alien)"   // a killed alien has the soldiers' `SP_HUM` files (`0x40c9b1`)
            alien = (alien + 1) % 3
        case 3: return killed ? "explosion" : nil
        default: return nil
        }
        return [22, 25, 26].contains(type) ? nil : name   // Rutherford, the Scout and Major Rutherford make none (`0x40cbe2`)
    }
}
