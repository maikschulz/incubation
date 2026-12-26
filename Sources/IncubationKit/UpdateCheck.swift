import Foundation

/// A release number such as `0.1.7` (a leading `v`, as in the release tags, is accepted): dot-separated whole numbers, compared number by number, so `0.1.10` is newer than `0.1.9`.
public struct AppVersion: Comparable, Sendable, CustomStringConvertible {
    public let components: [Int]

    public init?(_ text: String) {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") { text.removeFirst() }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count >= 2, parts.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        components = parts.map { $0! }
    }

    public var description: String { components.map(String.init).joined(separator: ".") }

    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        let length = max(a.components.count, b.components.count)
        for index in 0..<length {
            let (x, y) = (index < a.components.count ? a.components[index] : 0, index < b.components.count ? b.components[index] : 0)
            if x != y { return x < y }
        }
        return false
    }

    public static func == (a: AppVersion, b: AppVersion) -> Bool { !(a < b) && !(b < a) }
}

/// What the GitHub releases API answers for a release (`/repos/<owner>/<repo>/releases/latest`): the tag, the release page and the first disk image among its files.
public struct ReleaseInfo: Decodable, Sendable, Equatable {
    public let tag: String
    public let page: URL
    public let notes: String
    public let diskImage: URL?

    private enum CodingKeys: String, CodingKey { case tag = "tag_name", page = "html_url", notes = "body", assets }
    private struct Asset: Decodable { let name: String; let url: URL; private enum CodingKeys: String, CodingKey { case name, url = "browser_download_url" } }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tag = try container.decode(String.self, forKey: .tag)
        page = try container.decode(URL.self, forKey: .page)
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        let assets = try container.decodeIfPresent([Asset].self, forKey: .assets) ?? []
        diskImage = assets.first { $0.name.lowercased().hasSuffix(".dmg") }?.url
    }

    public init(tag: String, page: URL, notes: String = "", diskImage: URL? = nil) {
        (self.tag, self.page, self.notes, self.diskImage) = (tag, page, notes, diskImage)
    }

    public var version: AppVersion? { AppVersion(tag) }
}

public enum UpdateCheck {
    public enum Outcome: Sendable, Equatable {
        case upToDate
        case newer(ReleaseInfo)
        /// The release's tag is not a version number: nothing can be said, and it is never offered.
        case unreadable
    }

    public static func outcome(current: AppVersion, release: ReleaseInfo) -> Outcome {
        guard let latest = release.version else { return .unreadable }
        return latest > current ? .newer(release) : .upToDate
    }

    /// The first lines of the release notes, for the dialog: Markdown emphasis and list marks dropped, at most `lines` non-empty lines.
    public static func summary(of notes: String, lines: Int = 6) -> String {
        notes.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .prefix(lines)
            .map { line in
                var text = line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "*", with: "")
                if text.hasPrefix("- ") { text = "• " + text.dropFirst(2) }
                return text
            }
            .joined(separator: "\n")
    }
}
