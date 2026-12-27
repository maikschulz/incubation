import Testing
@testable import IncubationKit

@Suite struct ControlKeyTests {
    @Test func commandLettersGiveTheControlCharacter() {
        #expect(ControlKey.code(forCommand: "e") == 5)
        #expect(ControlKey.code(forCommand: "E") == 5)
        #expect(ControlKey.code(forCommand: "a") == 1)
        #expect(ControlKey.code(forCommand: "z") == 26)
    }

    @Test func returnIsTheLineFeedOfCtrlEnter() {
        #expect(ControlKey.code(forCommand: "\r") == 4 && ControlKey.code(forCommand: "j") == 4, "the line feed: no command of the battle's")
        #expect(ControlKey.code(forCommand: "h") == 1 && ControlKey.code(forCommand: "i") == 0 && ControlKey.code(forCommand: "m") == 2)
    }

    @Test func otherKeysHaveNoCode() {
        #expect(ControlKey.code(forCommand: "1") == nil)
        #expect(ControlKey.code(forCommand: "ee") == nil)
        #expect(ControlKey.code(forCommand: "") == nil)
    }

    @Test func labelsSayCmd() {
        #expect(ControlKey.macLabel("Ctrl+E") == "Cmd+E")
        #expect(ControlKey.macLabel("Strg+E") == "Cmd+E")
        #expect(ControlKey.macLabel("F1") == "F1")
    }

    @Test func theButtonsOfABattleHaveTheirOwnKeys() {
        let keys = ["\t", "\u{7F}", "\u{F728}", "\u{F704}", "\u{F705}", "\u{F706}", "\u{F707}", "B", "b", "\u{1B}"]
        #expect(keys.map { ControlKey.battleButton(for: $0) } == ["next unit", "undo turn", "undo mission", "remind position", "recall position", "save game", "load game", "briefing", "briefing", "give up"])
        #expect(["n", "d", "1", "\r", ""].allSatisfy { ControlKey.battleButton(for: $0) == nil })
    }
}
