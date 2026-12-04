import Foundation

/// The messages for activated events (`Info/Events.txt`, read at `0x4107a8`): a box opened with Use shows the section `{:E<n>}` in a window (`0x410780` calls `0x43e740` with the letter `E` and the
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

    public init(text: String) {
        var sections: [Int: [Line]] = [:]
        var rest = Substring(text.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: ""))
        while let open = rest.range(of: "{:E") {
            let digit = rest[open.upperBound...].prefix(1)
            guard let number = Int(digit, radix: 16), let close = rest.range(of: "{*}", range: open.upperBound..<rest.endIndex) else { break }
            var body = String(rest[rest.index(open.upperBound, offsetBy: 2)..<close.lowerBound])      // past "x}"
            body = body.replacingOccurrences(of: "{§0}", with: "\u{1}").replacingOccurrences(of: "{§1}", with: "\u{2}")
            sections[number] = body.components(separatedBy: "@").map { raw in
                Line(text: raw.replacingOccurrences(of: "\u{1}", with: "").replacingOccurrences(of: "\u{2}", with: ""), heading: raw.contains("\u{2}"))
            }
            rest = rest[close.upperBound...]
        }
        self.sections = sections
    }

    public subscript(_ message: Int) -> [Line]? { sections[message] }
}
