import Testing
@testable import IncubationKit

/// The briefing voice is numbered by the campaign place, not by the mission (`0x456e4a`, `BriefingVoice`): the four missions the place table reorders (`0x45c538`: 55 `_C_105`, 56 `_C_106`, 57 `_C_107`, 58 `_C_104`).
@Suite struct BriefingVoiceTests {
    @Test func theReorderedMissionsPlayTheirPlacesVoice() {
        #expect(BriefingVoice.number(mission: "_C_105") == 104, "Enter the Power Station: place 55 + 49")
        #expect(BriefingVoice.number(mission: "_C_106") == 105)
        #expect(BriefingVoice.number(mission: "_C_107") == 106)
        #expect(BriefingVoice.number(mission: "_C_104") == 107)
    }

    @Test func theOthersKeepTheirOwnNumber() {
        for name in ["_C_100", "_C_101", "_C_102", "_C_103", "_C_108", "_C_136", "_C_140", "_C_179"] {
            #expect(BriefingVoice.number(mission: name) == Int(name.dropFirst(3)), "\(name)")
        }
        #expect(BriefingVoice.number(mission: "_O_003") == nil)
    }
}
