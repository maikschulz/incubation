import Foundation

/// The settings of an instant-action game (the "Level Options" window of `Menu_a.lcl`, texts 110-141 of `Txtmod_a`): the map and the numbers the player may change.
///
/// **The defaults are the executable's** (`0x43ad20`, the reset for the game types 2...4): 2000 equipment points (`[0x509eec]`), 6 skill points (`[0x509f00]`), technical level 4 (`[0x509f04]`), mercenary mode on
/// (`[0x509f10]`), no time limit (`[0x509f14]`), solitaire and cooperative mode off (`[0x509f08]`, `[0x509f0c]`). What they do: the equipment points are the player's budget; the technical level is the highest tech level
/// on offer; **mercenary mode** decides what "Recruit unit" of the Unit Menu does (`0x45b7f8`: on, it opens the Recruit window; off, it makes a basic soldier for the first weapon's cost plus 50); the **skill points** are used
/// by that basic soldier only (`0x4789b0`: experience and skill points 12 per point, fire points at least 3). With one human player the arena window switches mercenary mode off (`0x44fac1`...`0x44facd`)
/// and Level Options hides every option, so the map's values are played. Solitaire mode, the time limit and cooperative mode are kept but not used here.
public struct InstantAction: Sendable, Equatable, Codable {
    public var map: String
    public var playerName = "No Name"
    public var mercenaryMode = true
    public var solitaireMode = false
    public var equipmentPoints = 2000
    public var skillPoints = 6
    public var techLevel = 4
    public var timeLimit = 0
    public var cooperative = false

    public init(map: String) { self.map = map }
}

/// The names of the maps (`DATA/TXT/English/GUI/Mission.lcl`): `_M_010` is "Halls 0", `_O_059` "Meeting Point"; the number after the second
/// underscore is the text's number.
public struct MissionNames: Sendable {
    private let texts: TextModule
    public init(texts: TextModule) { self.texts = texts }

    public func name(of mapID: String) -> String {
        guard let number = mapID.split(separator: "_").last.flatMap({ Int($0) }) else { return mapID }
        return texts[number] ?? mapID
    }
}

extension GameData {
    public func loadMissionNames() -> MissionNames {
        let module = (try? TextModule(text: LCLScript.decode(data(for: "DATA/TXT/English/GUI/Mission.lcl")))) ?? TextModule(text: "")
        return MissionNames(texts: module)
    }

    /// The maps an instant-action game can be played on: the multiplayer maps (`_M_`) and the ones with computer opponents (`_O_`), in name order.
    public func instantActionMaps() -> [String] {
        let files = (try? self.files(under: "Missions", extensions: ["lev"])) ?? []
        return files.compactMap { path -> String? in
            let id = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            return id.hasPrefix("_M_") || id.hasPrefix("_O_") ? id : nil
        }.sorted()
    }
}
