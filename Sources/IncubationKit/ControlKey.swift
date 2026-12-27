import Foundation

/// The executable's key codes for a Ctrl combination, and the Mac's stand-in for it.
///
/// The executable never asks whether Ctrl is down (it imports no `GetKeyState`); it reads the character of `WM_CHAR` (`0x47efa0`), so a Ctrl+letter arrives as the control character
/// `letter & 0x1f` (Ctrl+E = 5) and is taken as a code. The Mac has Cmd where Windows has Ctrl, so a Cmd+letter is turned into the same code here.
/// The game shows no shortcut text anywhere (no "Ctrl" in its strings or text modules), so there is nothing to relabel on screen; any label a screen might show says "Cmd".
public enum ControlKey {
    /// The code of the give up button's command in a battle (`0x451240`, command 9): Ctrl+E, and Escape, whose character the reader turns into it too.
    public static let giveUp = 5

    /// The code of a Cmd+key, nil for anything but a letter or Return. A letter gives its control character ("e" gives 5), but for those the reader takes for other keys: Ctrl+H is Backspace (1), Ctrl+I Tab (0),
    /// Ctrl+J and Ctrl+Enter the line feed (4), Ctrl+M Return (2).
    public static func code(forCommand characters: String) -> Int? {
        guard characters.count == 1, let scalar = characters.unicodeScalars.first else { return nil }
        if scalar == "\r" || scalar == "\n" { return 4 }
        let v = scalar.value
        guard (0x61...0x7a).contains(v) || (0x41...0x5a).contains(v) else { return nil }
        switch v & 0x1f {
        case 8: return 1
        case 9: return 0
        case 10: return 4
        case 13: return 2
        case let control: return Int(control)
        }
    }

    /// The side button a battle key presses, by the button's name (`0x451240`, byte table `0x451430`): Tab the next unit, Backspace undo turn, Del undo mission, F1 to F4 remind position, recall position, save and load, B the briefing
    /// (a capital in the executable; the project takes either, as for the unit commands) and Esc give up. A key answers only while its button shows.
    public static func battleButton(for characters: String) -> String? {
        switch characters {
        case "\t": "next unit"
        case "\u{7F}", "\u{8}": "undo turn"           // the Mac's Backspace gives the first
        case "\u{F728}": "undo mission"              // forward Delete
        case "\u{F704}": "remind position"
        case "\u{F705}": "recall position"
        case "\u{F706}": "save game"
        case "\u{F707}": "load game"
        case "b", "B": "briefing"
        case "\u{1B}": "give up"
        default: nil
        }
    }

    /// How a Windows shortcut is written on the Mac: Ctrl becomes Cmd ("Ctrl+E" gives "Cmd+E").
    public static func macLabel(_ windowsLabel: String) -> String {
        windowsLabel.replacingOccurrences(of: "Ctrl", with: "Cmd").replacingOccurrences(of: "Strg", with: "Cmd")
    }
}
