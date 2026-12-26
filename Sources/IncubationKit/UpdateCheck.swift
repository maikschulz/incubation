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

/// What the GitHub releases API answers for a release (`/repos/<owner>/<repo>/releases/latest`): the tag and the release page (which lists the disk image).
public struct ReleaseInfo: Decodable, Sendable, Equatable {
    public let tag: String
    public let page: URL

    private enum CodingKeys: String, CodingKey { case tag = "tag_name", page = "html_url" }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tag = try container.decode(String.self, forKey: .tag)
        page = try container.decode(URL.self, forKey: .page)
    }

    public init(tag: String, page: URL) { (self.tag, self.page) = (tag, page) }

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
}
