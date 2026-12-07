import Foundation

/// The text of one of the game's text modules (`DATA/TXT/English/GUI/Txtmod_a.lcl` and friends): `%:NNN,"text";;` lines, the
/// number being the "WinText" a GUI script names. (`Campaign.lcl` and `Mission.lcl` use `%:NNN:"text"` the same way.)
public struct TextModule: Sendable, Equatable {
    public let strings: [Int: String]
    /// The texts the file has commented out (`*%:035,"Your deploy positions";;`): the game's own wording for things this install no longer prints from the module, which the map screen's legend takes.
    public let commented: [Int: String]

    public init(text: String) {
        var strings: [Int: String] = [:]
        var commented: [Int: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            var trimmed = line.drop { $0 == " " || $0 == "\t" }
            var isComment = false
            if trimmed.hasPrefix("*%:") { trimmed = trimmed.dropFirst(); isComment = true }
            guard trimmed.hasPrefix("%:") else { continue }
            let afterPrefix = trimmed.dropFirst(2)
            let digits = afterPrefix.prefix { $0.isNumber }
            guard let id = Int(digits) else { continue }
            let rest = afterPrefix.dropFirst(digits.count)
            guard let separator = rest.first, separator == "," || separator == ":" || separator == ";" else { continue }   // `%:091;"Skills";;` of `Txtmod_b` has a semicolon
            let body = rest.dropFirst()
            guard body.first == "\"", let end = body.dropFirst().firstIndex(of: "\"") else { continue }
            let value = String(body[body.index(after: body.startIndex)..<end])
            if isComment { if commented[id] == nil { commented[id] = value } } else if strings[id] == nil { strings[id] = value }
        }
        self.strings = strings
        self.commented = commented
    }

    public subscript(id: Int) -> String? { strings[id] }
}

/// One element of a screen of a GUI resource script (`DATA/GUI/Menu_a.lcl`: the main menu; `Menu_b.lcl`: mission control, with the
/// briefing, the unit lists and the dialogue; `Menu_c.lcl`: the end of a mission). The numbers are as the scripts name them:
/// `GUI_SetButton (0_gdtID, 0_fntID, 101_WinText, 0_Library, 280_x, 080_y, 6_Width, 1_PressDown)` is a button with the id 0, the font 0,
/// the text 101 of the screen's text module, drawn from library 0 at (280, 80), six tiles wide.
public enum GUIElement: Sendable, Equatable {
    /// `GUI_SetWindow (x, y, width, height)`: the area the screen's coordinates belong to (always the whole 640 x 480 screen).
    case window(x: Int, y: Int, width: Int, height: Int)
    /// `GUI_SetText (id, font, text, x, y, style, cX, cA, cB, cC, format)`.
    case text(id: Int, font: Int, text: Int, x: Int, y: Int, style: Int, colors: [Int], format: Int)
    /// `GUI_SetButton (id, font, text, library, x, y, width, press)`.
    case button(id: Int, font: Int, text: Int, library: Int, x: Int, y: Int, width: Int)
    /// `GUI_SetIcon (id, library, x, y)`.
    case icon(id: Int, library: Int, x: Int, y: Int)
    /// `GUI_SetTextOnly (id, font, text, x, y, width, height)`: a text box that has no picture of its own.
    case textOnly(id: Int, font: Int, text: Int, x: Int, y: Int, width: Int, height: Int)
    /// `GUI_SetTextButton (id, font, text, style, x, y, width)`: an input field (a dark panel `width` tiles wide that holds typed text).
    case textButton(id: Int, font: Int, text: Int, style: Int, x: Int, y: Int, width: Int)
    /// `GUI_SetListbox (id, font, text, style, x, y, width)`: one row of a list (the first row's style is 12, the middle ones' 18, the last one's 24).
    case listbox(id: Int, font: Int, text: Int, style: Int, x: Int, y: Int, width: Int)
}

public struct GUIScript: Sendable, Equatable {
    /// The screens by name (`MainMenu`, `Briefing`, ...), each the elements in the order the script gives them.
    public var screens: [String: [GUIElement]]

    /// The window `Menu_a`'s main menu has when the program does not find `<fixed drive>:\Incubation\Incubation.exe` (`0x449979`...`0x4499bb`: `0x438f20` tries the drives A: to Z: of type fixed, and `0x43bed0` stores the answer in `[0x509a40]`):
    /// `0x44c2a0` then deletes the buttons 1, 2 and 4 (`0x43aaf0`: Network Game, Instant Action, Load PBM Game) and moves 3 (Load Game) to (310, 120) and 5 (Exit Program) to (340, 160) (`0x43ac80`). This is the menu of the real game on a
    /// machine without such an install; the full one has all six.
    public func reducedMainMenu() -> GUIScript {
        var copy = self
        copy.screens["MainMenu"] = (screens["MainMenu"] ?? []).compactMap { element in
            guard case .button(let id, let font, let text, let library, let x, let y, let width) = element else { return element }
            switch id {
            case 1, 2, 4: return nil
            case 3: return .button(id: id, font: font, text: text, library: library, x: 310, y: 120, width: width)
            case 5: return .button(id: id, font: font, text: text, library: library, x: 340, y: 160, width: width)
            default: return .button(id: id, font: font, text: text, library: library, x: x, y: y, width: width)
            }
        }
        return copy
    }

    public init(text: String) {
        var screens: [String: [GUIElement]] = [:]
        var current: String?
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.drop { $0 == " " || $0 == "\t" }
            if trimmed.hasPrefix(":") {
                let name = trimmed.dropFirst().prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                current = String(name)
                if screens[current!] == nil { screens[current!] = [] }
                continue
            }
            guard let current, trimmed.hasPrefix("GUI_"), let open = trimmed.firstIndex(of: "("), let close = trimmed.lastIndex(of: ")") else { continue }
            let name = trimmed[trimmed.startIndex..<open].trimmingCharacters(in: .whitespaces)
            let numbers = trimmed[trimmed.index(after: open)..<close].split(separator: ",").map { argument -> Int in
                let digits = argument.drop { $0 == " " || $0 == "\t" }.prefix { $0.isNumber || $0 == "-" }
                return Int(digits) ?? 0
            }
            if let element = Self.element(named: name, numbers) { screens[current, default: []].append(element) }
        }
        self.screens = screens
    }

    private static func element(named name: String, _ n: [Int]) -> GUIElement? {
        switch name {
        case "GUI_SetWindow" where n.count >= 4: .window(x: n[0], y: n[1], width: n[2], height: n[3])
        case "GUI_SetText" where n.count >= 11: .text(id: n[0], font: n[1], text: n[2], x: n[3], y: n[4], style: n[5], colors: Array(n[6..<10]), format: n[10])
        case "GUI_SetButton" where n.count >= 7: .button(id: n[0], font: n[1], text: n[2], library: n[3], x: n[4], y: n[5], width: n[6])
        case "GUI_SetIcon" where n.count >= 4: .icon(id: n[0], library: n[1], x: n[2], y: n[3])
        case "GUI_SetTextButton" where n.count >= 7: .textButton(id: n[0], font: n[1], text: n[2], style: n[3], x: n[4], y: n[5], width: n[6])
        case "GUI_SetListbox" where n.count >= 7: .listbox(id: n[0], font: n[1], text: n[2], style: n[3], x: n[4], y: n[5], width: n[6])
        case "GUI_SetTextOnly", "GUI_SetTextOnly2": n.count >= 7 ? .textOnly(id: n[0], font: n[1], text: n[2], x: n[3], y: n[4], width: n[5], height: n[6]) : nil
        default: nil
        }
    }

    public subscript(screen: String) -> [GUIElement] { screens[screen] ?? [] }
}

extension GameData {
    /// A text module: "a" is the menu system (`Menu_a.lcl`), "b" mission control, "c"... as in `DATA/TXT/English/GUI/Txtmod_<letter>.lcl`.
    public func loadTextModule(_ letter: String) throws -> TextModule {
        TextModule(text: LCLScript.decode(try data(for: "DATA/TXT/English/GUI/Txtmod_\(letter).lcl")))
    }

    /// The messages of `DATA/TXT/English/Info/Events.txt`, shown when a box is opened.
    public func loadEventMessages() throws -> EventMessages {
        EventMessages(text: LCLScript.decode(try data(for: "DATA/TXT/English/Info/Events.txt")))
    }

    /// The data base texts of `DATA/TXT/English/Info/Data.txt`, shown by the magnifier.
    public func loadDataTexts() throws -> EventMessages {
        EventMessages(text: LCLScript.decode(try data(for: "DATA/TXT/English/Info/Data.txt")))
    }

    /// The GUI script `DATA/GUI/Menu_<letter>.lcl`.
    public func loadGUIScript(_ letter: String) throws -> GUIScript {
        GUIScript(text: LCLScript.decode(try data(for: "DATA/GUI/Menu_\(letter).lcl")))
    }
}
