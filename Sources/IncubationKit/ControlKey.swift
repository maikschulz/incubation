import Foundation

/// The executable's key codes for a Ctrl combination, and the Mac's stand-in for it.
///
/// The executable never asks whether Ctrl is down (it imports no `GetKeyState`); its window procedure (`0x41c0c0`) reads the character of `WM_CHAR`, so a Ctrl+letter arrives as the control character
/// `letter & 0x1f` (Ctrl+E = 5) and the key switch (`0x41c0fc`, the byte map at `0x41d598`) takes it as a code. The Mac has Cmd where Windows has Ctrl, so a Cmd+letter is turned into the same code here.
/// The game shows no shortcut text anywhere (no "Ctrl" in its strings or text modules), so there is nothing to relabel on screen; any label a screen might show says "Cmd".
public enum ControlKey {
    /// The code `0x41d0ba` answers: it runs the battle start-up (`0x419d90`) again. `WM_CHAR` gives it for Ctrl+E, and `0x47efa0` also maps a line feed (Ctrl+Enter, Ctrl+J) to it.
    public static let startUpAgain = 5

    /// The code of a Cmd+key: the control character of a letter ("e" gives 5), 5 for Return (Windows' Ctrl+Enter), nil for anything else.
    public static func code(forCommand characters: String) -> Int? {
        guard characters.count == 1, let scalar = characters.unicodeScalars.first else { return nil }
        if scalar == "\r" || scalar == "\n" { return startUpAgain }
        let v = scalar.value
        guard (0x61...0x7a).contains(v) || (0x41...0x5a).contains(v) else { return nil }
        return Int(v & 0x1f)
    }

    /// How a Windows shortcut is written on the Mac: Ctrl becomes Cmd ("Ctrl+E" gives "Cmd+E").
    public static func macLabel(_ windowsLabel: String) -> String {
        windowsLabel.replacingOccurrences(of: "Ctrl", with: "Cmd").replacingOccurrences(of: "Strg", with: "Cmd")
    }
}
