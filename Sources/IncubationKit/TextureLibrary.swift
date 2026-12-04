import Foundation

public enum TextureLibraryError: Error, Equatable, CustomStringConvertible {
    case badDirectory(String)
    case notFound(String)

    public var description: String {
        switch self {
        case .badDirectory(let reason): "bad texture directory: \(reason)"
        case .notFound(let name): "no texture named \(name)"
        }
    }
}

/// A world's textures: `WorldSet/World_<X>/Textures/texture.lib` (the `VISN` pictures, back to back) and
/// `texture.dir`, a text directory:
///
///     3DI
///     [DIRECTORY]
///     al040000    2 0 0 31154 869585208     name, type, index, offset, size, time stamp
///     ENDDIR
///     [END3DI]
///
/// Offsets chain with no gaps. Many textures are shared between worlds (`al040000` is in all of them).
public struct TextureLibrary: Sendable {
    public struct Entry: Sendable, Equatable {
        public let name: String
        public let index: Int
        public let offset: Int
        public let size: Int
    }

    public let entries: [Entry]
    private let payload: Data

    public init(directory: String, payload: Data) throws {
        var entries: [Entry] = []
        for line in directory.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard fields.count == 6, let index = Int(fields[2]), let offset = Int(fields[3]), let size = Int(fields[4]) else { continue }
            guard offset >= 0, size > 0, offset + size <= payload.count else {
                throw TextureLibraryError.badDirectory("\(fields[0]) lies outside the archive")
            }
            entries.append(Entry(name: String(fields[0]), index: index, offset: offset, size: size))
        }
        guard !entries.isEmpty else { throw TextureLibraryError.badDirectory("no entries") }
        self.entries = entries
        self.payload = payload
    }

    public var names: [String] { entries.map(\.name) }

    public func data(named name: String) throws -> Data {
        guard let entry = entries.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw TextureLibraryError.notFound(name)
        }
        return payload.subdata(in: (payload.startIndex + entry.offset)..<(payload.startIndex + entry.offset + entry.size))
    }

    public func texture(named name: String) throws -> DecodedTexture {
        try VISNDecoder.decode(data(named: name))
    }

    public func texture(at index: Int) throws -> DecodedTexture {
        guard entries.indices.contains(index) else { throw TextureLibraryError.notFound("#\(index)") }
        return try texture(named: entries[index].name)
    }
}

extension GameData {
    /// The textures of a world set such as "D00".
    public func loadTextureLibrary(worldSet: String) throws -> TextureLibrary {
        let folder = "WorldSet/World_\(worldSet)/Textures"
        return try TextureLibrary(directory: String(decoding: data(for: "\(folder)/texture.dir"), as: UTF8.self),
                                  payload: data(for: "\(folder)/texture.lib"))
    }
}
