import Foundation

public enum LCLArgument: Sendable, Equatable {
    case number(Int)
    case text(String)
}

/// One `Name(arg, arg, ...);` statement of a script.
public struct LCLStatement: Sendable, Equatable {
    public let name: String
    public let arguments: [LCLArgument]

    public var numbers: [Int] {
        arguments.compactMap { if case .number(let value) = $0 { value } else { nil } }
    }

    public func text(at index: Int) -> String? {
        guard arguments.indices.contains(index), case .text(let value) = arguments[index] else { return nil }
        return value
    }

    public func number(at index: Int) -> Int? {
        guard arguments.indices.contains(index), case .number(let value) = arguments[index] else { return nil }
        return value
    }
}

/// The game's `.lcl` scripts: data definitions (`DATA/Info.lcl`), mission scripts and text.
///
/// On disk the text is stored with every byte inverted (`~byte`), so the file starts with the bytes
/// of `\u{01}[LCL]` flipped. Plain `.gcl` files use the same syntax without the inversion.
/// Syntax: a line is a comment when its first non-blank character is `*`; a statement is
/// `Identifier ( args );` on one line, where an argument is an integer or a "quoted string"; anything
/// after the `;` is a comment. Statements split over several lines are not supported yet.
public enum LCLScript {
    /// Turns the file's bytes into text, undoing the inversion when the file is inverted.
    public static func decode(_ data: Data) -> String {
        let bytes = [UInt8](data)
        let sample = bytes.prefix(64)
        let inverted = !sample.isEmpty && sample.filter { $0 >= 0x80 }.count * 2 > sample.count
        let plain = inverted ? bytes.map { ~$0 } : bytes
        let raw = Data(plain)
        // The original tools are Windows programs, so non-ASCII text (German umlauts) is Windows-1252.
        return String(data: raw, encoding: .windowsCP1252) ?? String(data: raw, encoding: .isoLatin1) ?? ""
    }

    public static func statements(in text: String) -> [LCLStatement] {
        text.split(whereSeparator: \.isNewline).compactMap { parseStatement(String($0)) }
    }

    static func parseStatement(_ line: String) -> LCLStatement? {
        let trimmed = line.drop { $0 == " " || $0 == "\t" }
        guard let first = trimmed.first, first != "*", first != "[" else { return nil }

        let name = trimmed.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
        guard !name.isEmpty else { return nil }
        var rest = trimmed.dropFirst(name.count).drop { $0 == " " || $0 == "\t" }
        guard rest.first == "(" else { return nil }
        rest = rest.dropFirst()
        guard let (arguments, _) = parseArguments(rest) else { return nil }
        return LCLStatement(name: String(name), arguments: arguments)
    }

    /// Reads arguments up to the closing `)`, given the text just after the opening `(`. Returns the
    /// arguments and the text after the `)`, or nil when the parenthesis is never closed.
    static func parseArguments(_ text: Substring) -> (arguments: [LCLArgument], remainder: Substring)? {
        var arguments: [LCLArgument] = []
        var current = ""
        var inQuotes = false
        var wasQuoted = false

        func finishArgument() {
            let token = current.trimmingCharacters(in: .whitespaces)
            if wasQuoted {
                arguments.append(.text(token))
            } else if let number = Int(token) {
                arguments.append(.number(number))
            } else if !token.isEmpty {
                arguments.append(.text(token))
            }
            current = ""
            wasQuoted = false
        }

        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            index = text.index(after: index)
            if inQuotes {
                if character == "\"" { inQuotes = false } else { current.append(character) }
            } else if character == "\"" {
                inQuotes = true
                wasQuoted = true
                current = ""
            } else if character == "," {
                finishArgument()
            } else if character == ")" {
                finishArgument()
                return (arguments, text[index...])
            } else if !wasQuoted {
                current.append(character)
            }
        }
        return nil
    }
}
