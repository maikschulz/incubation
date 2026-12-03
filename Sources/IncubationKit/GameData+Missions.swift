import Foundation

extension GameData {
    public func loadLevelMap(_ relativePath: String) throws -> LevelMap {
        try LevelMap(data: data(for: relativePath))
    }

    /// Every mission map (`Missions/*.lev`), without the editor's backup copies.
    public func missionPaths() throws -> [String] {
        try files(under: "Missions", extensions: ["lev"]).filter { !$0.lowercased().contains("/backup/") }
    }
}
