import Foundation

/// A world's object catalogue, `WorldDesc/<world set>.lcl`: a plain-text list (not inverted, unlike the
/// other `.lcl` files) of the world's objects with a type and a description, in a fixed order:
///
///     OBJ ("L040EA00.3DI",    "Equipment",    "Tube wall - 4 m");
///
/// The order matters: a map cell's object number is a 0-based position in this list (see
/// `Battlefield.objectName`).
public struct WorldCatalogue: Sendable, Equatable {
    public struct Entry: Sendable, Equatable {
        public let fileName: String
        public let type: String
        public let description: String
    }

    public let entries: [Entry]

    public init(text: String) {
        var entries: [Entry] = []
        for statement in LCLScript.statements(in: text) where statement.name == "OBJ" {
            guard let file = statement.text(at: 0), let type = statement.text(at: 1), let description = statement.text(at: 2) else { continue }
            entries.append(Entry(fileName: file, type: type, description: description))
        }
        self.entries = entries
    }
}

extension GameData {
    /// The catalogue of a world set such as "A00".
    public func loadCatalogue(worldSet: String) throws -> WorldCatalogue {
        WorldCatalogue(text: String(decoding: try data(for: "WorldDesc/\(worldSet).lcl"), as: UTF8.self))
    }
}
