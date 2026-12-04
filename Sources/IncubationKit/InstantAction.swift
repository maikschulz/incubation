import Foundation

/// The settings of an instant-action game (the "Level Options" window of `Menu_a.lcl`, texts 110-141 of `Txtmod_a`): the map and the numbers the player may change.
///
/// *Assumed:* what the executable starts the numbers at and what they do beyond the first two. Equipment points are the budget for the squad, the technical level
/// is the highest tech level of a weapon or an item that may be bought (the tables have a tech level column); skill points, mercenary mode, solitaire mode,
/// the time limit and cooperative mode are kept and shown but not used by the rules here.
public struct InstantAction: Sendable, Equatable, Codable {
    public var map: String
    public var playerName = "No Name"
    public var mercenaryMode = false
    public var solitaireMode = false
    public var equipmentPoints = 500
    public var skillPoints = 0
    public var techLevel = 9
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
