import Foundation

/// A mission briefing (`DATA/TXT/English/Briefing/_C_100.txt`): the full briefing, the short one, the tips, and the pictures that go with
/// them. The text is marked up with `{§n}` (style: 1 is a heading), `{#n}` (the colour of the text that follows: 0 white, 1 grey, 2 red, `0x43e445`) and `@` (a line break); a part
/// starts at `{:A0}`, `{:B0}` or `{:C0}` and ends at `{*}`. Pictures are lines `PIC {:00}name| X {:01}430| Y {:02}100| DESC1 {:03}caption|`,
/// numbered 0-40 for the briefing and 50-90 for the tips.
public struct Briefing: Sendable, Equatable {
    public struct Line: Sendable, Equatable {
        public let text: String
        public let isHeading: Bool
        /// The text colour set by the last `{#n}` before the line (`0x43e445`: 0 white, the window's own, 1 grey, 2 red); 0 where no tag came yet.
        public let colour: Int
    }

    public struct Picture: Sendable, Equatable {
        public let name: String
        public let x: Int
        public let y: Int
        public let caption: String
        /// True for the pictures of the tips (numbers 50 and up).
        public let isTip: Bool
    }

    public let full: [Line]
    public let short: [Line]
    public let tips: [Line]
    public let pictures: [Picture]

    public init(text: String) {
        var parts: [String: String] = [:]
        var pictures: [Picture] = []
        let lines = text.components(separatedBy: .newlines)
        var currentPart: String?
        var buffer = ""
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("*") && currentPart == nil { continue }
            if trimmed.hasPrefix("PIC "), let picture = Self.picture(trimmed) { pictures.append(picture); continue }
            var rest = Substring(line)
            if currentPart == nil, let range = rest.range(of: "{:") {
                let id = rest[range.upperBound...].prefix { $0 != "}" }
                if id.count == 2, id.hasSuffix("0"), let first = id.first, "ABC".contains(first) {
                    currentPart = String(first)
                    buffer = ""
                    rest = rest[rest.index(range.upperBound, offsetBy: 3)...]   // past "A0}"
                }
            }
            guard currentPart != nil else { continue }
            if let end = rest.range(of: "{*}") {
                buffer += rest[..<end.lowerBound]
                parts[currentPart!] = buffer
                currentPart = nil
            } else {
                buffer += rest + " "
            }
        }
        self.full = Self.lines(parts["A"] ?? "")
        self.short = Self.lines(parts["B"] ?? "")
        self.tips = Self.lines(parts["C"] ?? "")
        self.pictures = pictures
    }

    /// Splits marked-up text into lines at `@`, dropping the tags and remembering which lines are headings.
    static func lines(_ markup: String) -> [Line] {
        var result: [Line] = []
        var heading = false, text = "", lineHeading = false
        var colour = 0, lineColour = 0
        func flush() { result.append(Line(text: text.trimmingCharacters(in: .whitespaces), isHeading: lineHeading, colour: lineColour)); text = ""; lineHeading = heading; lineColour = colour }
        var index = markup.startIndex
        while index < markup.endIndex {
            let c = markup[index]
            if c == "{", let close = markup[index...].firstIndex(of: "}") {
                let tag = markup[markup.index(after: index)..<close]
                if tag.hasPrefix("§") {
                    heading = tag.dropFirst() == "1"
                    if text.trimmingCharacters(in: .whitespaces).isEmpty { lineHeading = heading }
                }
                if tag.hasPrefix("#"), let n = tag.dropFirst().first?.wholeNumberValue {
                    colour = n
                    if text.trimmingCharacters(in: .whitespaces).isEmpty { lineColour = colour }
                }
                index = markup.index(after: close)
                continue
            }
            if c == "@" { flush() } else if c != "\n" && c != "\r" { text.append(c == "\t" ? " " : c) }
            index = markup.index(after: index)
        }
        if !text.trimmingCharacters(in: .whitespaces).isEmpty { flush() }
        // Collapse the doubled spaces left where the source wraps lines.
        return result.map { Line(text: $0.text.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " "), isHeading: $0.isHeading, colour: $0.colour) }
    }

    private static func picture(_ line: String) -> Picture? {
        func field(_ key: String) -> (id: Int, value: String)? {
            guard let range = line.range(of: key + " {:") else { return nil }
            let rest = line[range.upperBound...]
            guard let close = rest.firstIndex(of: "}"), let id = Int(rest[..<close]) else { return nil }
            let value = rest[rest.index(after: close)...].prefix { $0 != "|" }
            return (id, String(value).trimmingCharacters(in: .whitespaces))
        }
        guard let name = field("PIC"), let x = field("X"), let y = field("Y"), let xv = Int(x.value), let yv = Int(y.value) else { return nil }
        return Picture(name: name.value, x: xv, y: yv, caption: field("DESC1")?.value ?? "", isTip: name.id >= 50)
    }
}

extension GameData {
    /// The briefing of a mission (`_C_100`), or the default one when the mission has none.
    public func loadBriefing(forMission id: String) throws -> Briefing {
        let folder = "DATA/TXT/English/Briefing/"
        let file: Data
        if let own = try? data(for: folder + id + ".txt") { file = own } else { file = try data(for: folder + "Default.txt") }
        return Briefing(text: LCLScript.decode(file))
    }
}
