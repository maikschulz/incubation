import Foundation

/// The soldiers' voices, as the executable plays them (`0x47b660(x, y, kind)`, read from the code; see the notes in `docs/data-survey.md`).
///
/// A unit's **voice** is byte +0x55 of its record (1...12, 0 for none). It names a speaker: the file is `Waves/Speech/<directory>/<prefix><cc><vv>.wav` with the category `cc` (1...7) and the variant `vv`. The
/// voices of the campaign's first three soldiers are fixed when the unit pool is made (`CreateUnitPoolForCampaign` 0x478710: Bratt 10, West 3, Maxon 4); a recruit gets a random one of 1...5 (`0x478b36`: a
/// random number from 1 up to, not including, 6); a map's units carry theirs in the record; the script command `LinkChrWithGroup` sets it for a group.
///
/// Only a soldier of the player whose turn it is speaks (never the computer's units, never type 20, the ComBot), and the file is played at the speech volume of the options bar (`[0x5129ec]`, the button with
/// the speech icon; -10000 is silent). A file that does not exist is silent: the variants run from 0 (the counters) or are drawn from 0...5, while the files start at 1 and stop at 3 or 4, so a share of the draws is silent.
public struct Speech: Sendable {
    /// What the soldier did, and the category of his line (what the callers of `0x47b660` are):
    ///   * **1 and 2, selected** (the press on a soldier of the player with points left, `0x4714b0`; and `0x471f00`, the select-next and the like, only while he has all his points): category 1 when he has at least
    ///     3 hit points and 3 fire points, category 2 when he is below either: a soldier who is fit, and one who is hurt or worn;
    ///   * **3, an order carried out** (`0x471ad0`, the release of the button: after a move the soldier stands on the cell that was clicked, and says it if he still has action points; with none the
    ///     soldier is let go and says nothing);
    ///   * **4, a kill** (`0x46c15e`, at the end of the attack's loop over the targets: a flag set when a target died, or an object was destroyed, spoken by the attacker);
    ///   * **5, an object used** (`ExecuteUse` `0x46dc60`, every use that works: doors, switches, boxes, tubes).
    ///   * 6 and 7 (files exist) are not asked for by any call in the executable.
    public enum Occasion: Sendable, Equatable { case select(strong: Bool), order, kill, use }

    /// The speaker of each voice: its directory and file prefix (the table at `0x47bc28`). Voices 8 and 9 have no files; 12 is the Spider's, with its own numbering.
    public static let speakers: [Int: (directory: String, prefix: String)] = [
        1: ("1", "mano"), 2: ("2", "mano"), 3: ("3", "maco"), 4: ("4", "mami"), 5: ("7", "mara"), 6: ("9", "mrd"),
        7: ("A", "feno"), 10: ("6", "brno"), 11: ("5", "Rrd"), 12: ("8", "spdy"),
    ]

    /// The voices the campaign's first soldiers start with (`0x47889e` and the stores before it: bytes +0x55 of the first three records of the pool).
    public static let heroVoice = 10, westVoice = 3, maxonVoice = 4

    /// The voice a squad member has: Bratt his own, West and Maxon theirs by name, any other (a recruit) one of 1...5 that the name decides (the game draws it once, when the soldier is made; this
    /// stand-in keeps it the same from mission to mission without keeping it in the roster).
    public static func squadVoice(typeID: Int, name: String, slot: Int) -> Int {
        if typeID == GameState.heroTypeID { return heroVoice }
        if name == "West" { return westVoice }
        if name == "Maxon" { return maxonVoice }
        if name.isEmpty { return slot == 1 ? westVoice : slot == 2 ? maxonVoice : 1 + slot % 5 }
        return 1 + Int(name.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value } % 5)
    }

    /// The counters of categories 3 and 4 (`[0x518358]`, `[0x51835c]`): each steps 1, 2, 3, 4, 5, 0, 1...; a variant of 0 or 5 has no file.
    private var orderCounter = 0, attackCounter = 0

    public init() {}

    private static func step(_ counter: inout Int) -> Int { counter = counter == 5 ? 0 : counter + 1; return counter }
    private static func draw<G: RandomNumberGenerator>(_ n: Int, using generator: inout G) -> Int { Int(Double.random(in: 0..<1, using: &generator) * Double(n)) }

    /// The file (lower case, relative to `Waves/`) a soldier says, nil when he says nothing.
    public mutating func line<G: RandomNumberGenerator>(voice: Int, typeID: Int, occasion: Occasion, using generator: inout G) -> String? {
        guard typeID != 20, let speaker = Self.speakers[voice] else { return nil }
        if voice == 12 {
            // The Spider (`0x47bad5`): no category, a draw of 0...4: `spdy0000.wav`...
            return String(format: "speech/8/spdy00%02d.wav", Self.draw(5, using: &generator))
        }
        let category: Int, variant: Int
        switch occasion {
        case .select(let strong): category = strong ? 1 : 2; variant = Self.draw(strong ? 6 : 5, using: &generator)
        case .order: category = 3; variant = Self.step(&orderCounter)
        case .kill: category = 4; variant = Self.step(&attackCounter)
        case .use: category = 5; variant = 1 + Self.draw(5, using: &generator)   // `0x47b78c`: a draw from 1 up to 6, not including it
        }
        return "speech/\(speaker.directory.lowercased())/\(speaker.prefix.lowercased())" + String(format: "%02d%02d.wav", category, variant)
    }
}
