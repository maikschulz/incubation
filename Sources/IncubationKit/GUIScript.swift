import Foundation

/// The text of one of the game's text modules (`DATA/TXT/English/GUI/Txtmod_a.lcl` and friends): `%:NNN,"text";;` lines, the
/// number being the "WinText" a GUI script names. (`Campaign.lcl` and `Mission.lcl` use `%:NNN:"text"` the same way.)
public struct TextModule: Sendable, Equatable {
    public let strings: [Int: String]

    public init(text: String) {
        var strings: [Int: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.drop { $0 == " " || $0 == "\t" }
            guard trimmed.hasPrefix("%:") else { continue }
            let afterPrefix = trimmed.dropFirst(2)
            let digits = afterPrefix.prefix { $0.isNumber }
            guard let id = Int(digits) else { continue }
            let rest = afterPrefix.dropFirst(digits.count)
            guard let separator = rest.first, separator == "," || separator == ":" else { continue }
            let body = rest.dropFirst()
            guard body.first == "\"", let end = body.dropFirst().firstIndex(of: "\"") else { continue }
            if strings[id] == nil { strings[id] = String(body[body.index(after: body.startIndex)..<end]) }
        }
        self.strings = strings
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
    public let screens: [String: [GUIElement]]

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
