import Foundation

/// The messages for activated events and the data base (`Info/Data.txt`, same markup, shown by the magnifier: `0x432b20` asks for the section named by the unit type's key letter and `0`, `0x432b70` for an item's letter and `1`, `0x432bd0` for a weapon's and `2`; without one the section `**`) (`Info/Events.txt`, read at `0x4107a8`): a box opened with Use shows the section `{:E<n>}` in a window (`0x410780` calls `0x43e740` with the letter `E` and the
/// digit, as its message number 0x30 + n: `E0` nothing, `E1` ammunition, `E2` 50 equipment points, `E3` weapon skills, `E4` condition, `E5` technical skill, `E6` 20 and `E7` 10 equipment points, `E8` absorber armour, `E9` crowbar, `EA`
/// cooler, `EB` batteries, `EC` explosion pack). In a section `@` ends a line, `{§1}` switches to the heading style until `{§0}`, `{*}` ends it; the line breaks of the file itself mean nothing.
public struct EventMessages: Sendable, Equatable {
    public struct Line: Sendable, Equatable {
        public var text: String
        /// Written between `{§1}` and `{§0}`: the title and the figures.
        public var heading: Bool
    }

    /// Section number (`E<hex digit>`: 0...12) to its lines.
    public let sections: [Int: [Line]]
    /// Every section by its two character tag (`Data.txt`: unit letter and `0`, equipment letter and `1`, weapon letter and `2`, `**` for none; `Events.txt`: `E` and the digit).
    public let tagged: [String: [Line]]

    public init(text: String) {
        var tagged: [String: [Line]] = [:]
        var rest = Substring(text.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: ""))
        while let open = rest.range(of: "{:") {
            let tag = String(rest[open.upperBound...].prefix(2))
            let bodyStart = rest.index(open.upperBound, offsetBy: 3, limitedBy: rest.endIndex) ?? rest.endIndex       // past "xy}"
            guard tag.count == 2, let close = rest.range(of: "{*}", range: bodyStart..<rest.endIndex) else { break }
            var body = String(rest[bodyStart..<close.lowerBound])
            body = body.replacingOccurrences(of: "{§0}", with: "\u{1}").replacingOccurrences(of: "{§1}", with: "\u{2}")
            tagged[tag] = body.components(separatedBy: "@").map { raw in
                Line(text: raw.replacingOccurrences(of: "\u{1}", with: "").replacingOccurrences(of: "\u{2}", with: ""), heading: raw.contains("\u{2}"))
            }
            rest = rest[close.upperBound...]
        }
        self.tagged = tagged
        var sections: [Int: [Line]] = [:]
        for (tag, lines) in tagged where tag.hasPrefix("E") { if let number = Int(tag.dropFirst(), radix: 16) { sections[number] = lines } }
        self.sections = sections
    }

    public subscript(_ message: Int) -> [Line]? { sections[message] }
    public subscript(tag tag: String) -> [Line]? { tagged[tag] }
}
