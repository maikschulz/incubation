import Foundation

/// A saved game: where the campaign (or the instant-action game) stands at the start of a mission, and the squad.
///
/// The executable writes its in-memory state to `Work/Saves/_<n>_.sav` (and `PBM\`, `Scenario\`; the format is that memory dump and was not read). These files are
/// this program's own, JSON in a folder of the user's, and a save taken during a battle keeps the battle (`GameState.Snapshot`: units, turn, cells, script variables), and one made at the main map or before a mission has begun the mission from its briefing.
public struct SaveGame: Sendable, Equatable, Codable {
    public var title: String
    public var savedAt: Date
    /// The map to enter when the game is loaded (`_C_104`).
    public var mission: String
    public var roster: Roster
    public var instant: InstantAction?
    /// The battle in progress, when the game was saved in one (nil for a save at the main map or before the mission begins).
    public var battle: GameState.Snapshot?

    public init(title: String, savedAt: Date = Date(), mission: String, roster: Roster, instant: InstantAction? = nil, battle: GameState.Snapshot? = nil) {
        self.title = title
        self.savedAt = savedAt
        self.mission = mission
        self.roster = roster
        self.instant = instant
        self.battle = battle
    }
}

/// The slots of the load and save window in a folder: `_<n>_.json`. The window shows ten and scrolls to the first thirty (`0x449420`); the executable's table has forty (`0x448a30`).
public struct SaveStore: Sendable {
    public static let slots = 30
    public let directory: URL

    public init(directory: URL) { self.directory = directory }

    public static var standard: SaveStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return SaveStore(directory: base.appendingPathComponent("Incubation/Saves", isDirectory: true))
    }

    private func url(_ slot: Int) -> URL { directory.appendingPathComponent("_\(slot)_.json") }

    public func load(slot: Int) -> SaveGame? {
        guard (0..<Self.slots).contains(slot), let data = try? Data(contentsOf: url(slot)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(SaveGame.self, from: data)
    }

    @discardableResult
    public func save(_ game: SaveGame, slot: Int) -> Bool {
        guard (0..<Self.slots).contains(slot) else { return false }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(game).write(to: url(slot), options: .atomic)
            return true
        } catch { return false }
    }

    public func all() -> [SaveGame?] { (0..<Self.slots).map { load(slot: $0) } }
}
