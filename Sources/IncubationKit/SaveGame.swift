import Foundation

/// A saved game: where the campaign (or the instant-action game) stands at the start of a mission, and the squad.
///
/// The executable writes its in-memory state to `Work/Saves/_<n>_.sav` (and `PBM\`, `Scenario\`; the format is that memory dump and was not read). These files are
/// this program's own, JSON in a folder of the user's, and a save taken during a battle returns to the start of that mission: the battle's state is not stored.
public struct SaveGame: Sendable, Equatable, Codable {
    public var title: String
    public var savedAt: Date
    /// The map to enter when the game is loaded (`_C_104`).
    public var mission: String
    public var roster: Roster
    public var instant: InstantAction?

    public init(title: String, savedAt: Date = Date(), mission: String, roster: Roster, instant: InstantAction? = nil) {
        self.title = title
        self.savedAt = savedAt
        self.mission = mission
        self.roster = roster
        self.instant = instant
    }
}

/// Ten slots in a folder: `_<n>_.json`.
public struct SaveStore: Sendable {
    public static let slots = 10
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
