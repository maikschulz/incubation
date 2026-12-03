import Foundation

public enum GameDataError: Error, CustomStringConvertible {
    case rootNotFound(URL)
    case notAGameFolder(URL)
    case fileNotFound(String)

    public var description: String {
        switch self {
        case .rootNotFound(let url):
            "Game folder not found: \(url.path)"
        case .notAGameFolder(let url):
            "\(url.path) does not look like an Incubation install (DATA/Version.gcl is missing)"
        case .fileNotFound(let path):
            "File not found in game data: \(path)"
        }
    }
}

/// The user's own copy of the original game files. Nothing from it is ever copied into this repository.
///
/// The Windows game does not care about letter case (`Missions/_C_100.lev` vs `MISSIONS/_c_100.LEV`)
/// and its files are not consistent about it, so every lookup here is case-insensitive even on a
/// case-sensitive volume.
public struct GameData: Sendable {
    public static let defaultRoot = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Games/incubation-original/app", isDirectory: true)

    public let root: URL

    public init(root: URL) throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw GameDataError.rootNotFound(root)
        }
        self.root = root
        do {
            _ = try url(for: "DATA/Version.gcl")
        } catch {
            throw GameDataError.notAGameFolder(root)
        }
    }

    /// Resolves a path relative to the game folder, ignoring letter case in every component.
    public func url(for relativePath: String) throws -> URL {
        var current = root
        for component in relativePath.split(separator: "/") {
            let name = String(component)
            if name == "." { continue }
            let siblings = (try? FileManager.default.contentsOfDirectory(atPath: current.path)) ?? []
            guard let match = siblings.first(where: { $0 == name })
                ?? siblings.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame })
            else { throw GameDataError.fileNotFound(relativePath) }
            current = current.appendingPathComponent(match)
        }
        return current
    }

    public func data(for relativePath: String) throws -> Data {
        try Data(contentsOf: url(for: relativePath))
    }

    public func loadImage(_ relativePath: String) throws -> IndexedImage {
        try BMPDecoder.decode(data(for: relativePath))
    }

    /// Relative paths of every file below `directory` with one of `extensions` (compared
    /// case-insensitively, without the dot), sorted by path.
    public func files(under directory: String, extensions: Set<String>) throws -> [String] {
        let base = try url(for: directory)
        let wanted = Set(extensions.map { $0.lowercased() })
        guard let walker = FileManager.default.enumerator(
            at: base, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]
        ) else { return [] }

        var result: [String] = []
        for case let fileURL as URL in walker {
            guard wanted.contains(fileURL.pathExtension.lowercased()),
                  (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
            else { continue }
            result.append(relativePath(of: fileURL))
        }
        return result.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public func relativePath(of url: URL) -> String {
        let rootPath = root.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(rootPath + "/") else { return path }
        return String(path.dropFirst(rootPath.count + 1))
    }
}
