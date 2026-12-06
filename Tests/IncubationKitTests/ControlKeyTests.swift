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
        #expect(ControlKey.code(forCommand: "\r") == ControlKey.startUpAgain)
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
}
