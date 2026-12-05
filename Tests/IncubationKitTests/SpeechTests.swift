import Testing
@testable import IncubationKit

@Suite struct SpeechTests {
    /// A generator that always draws the same number, so the draws are known.
    struct Fixed: RandomNumberGenerator { var value: UInt64; mutating func next() -> UInt64 { value } }

    @Test func theFirstThreeSoldiersHaveTheirOwnVoices() {
        #expect(Speech.squadVoice(typeID: 23, name: "Bratt", slot: 0) == 10)
        #expect(Speech.squadVoice(typeID: 0, name: "West", slot: 1) == 3)
        #expect(Speech.squadVoice(typeID: 0, name: "Maxon", slot: 2) == 4)
        let recruit = Speech.squadVoice(typeID: 0, name: "Rock", slot: 3)
        #expect((1...5).contains(recruit) && recruit == Speech.squadVoice(typeID: 0, name: "Rock", slot: 5))
    }

    @Test func aLineIsTheSpeakersFileOfTheCategoryAndVariant() {
        var speech = Speech(), generator = Fixed(value: 0)   // a draw of 0
        // Bratt (voice 10, directory 6, prefix brno), selected and strong: category 1, variant 0 (no such file: silent in the game).
        #expect(speech.line(voice: 10, typeID: 23, occasion: .select(strong: true), using: &generator) == "speech/6/brno0100.wav")
        // The attack counter steps 1, 2, 3, 4, 5, 0, 1...
        let lines = (0..<7).map { _ in speech.line(voice: 3, typeID: 0, occasion: .kill, using: &generator) ?? "" }
        #expect(lines == ["speech/3/maco0401.wav", "speech/3/maco0402.wav", "speech/3/maco0403.wav", "speech/3/maco0404.wav", "speech/3/maco0405.wav", "speech/3/maco0400.wav", "speech/3/maco0401.wav"])
        // The order counter is its own.
        #expect(speech.line(voice: 3, typeID: 0, occasion: .order, using: &generator) == "speech/3/maco0301.wav")
    }

    @Test func nobodySpeaksWithoutAVoiceOrAsAComBot() {
        var speech = Speech(), generator = Fixed(value: 0)
        #expect(speech.line(voice: 0, typeID: 0, occasion: .use, using: &generator) == nil)
        #expect(speech.line(voice: 8, typeID: 0, occasion: .use, using: &generator) == nil)
        #expect(speech.line(voice: 3, typeID: 20, occasion: .use, using: &generator) == nil)
    }

    @Test func theSpiderHasNoCategories() {
        var speech = Speech(), generator = Fixed(value: 0)
        #expect(speech.line(voice: 12, typeID: 24, occasion: .kill, using: &generator) == "speech/8/spdy0000.wav")
    }

    @Test func usingAnObjectDrawsFromOneToFive() {
        var speech = Speech(), low = Fixed(value: 0), high = Fixed(value: UInt64.max)
        #expect(speech.line(voice: 3, typeID: 0, occasion: .use, using: &low) == "speech/3/maco0501.wav")
        #expect(speech.line(voice: 3, typeID: 0, occasion: .use, using: &high) == "speech/3/maco0505.wav")
    }

    @Test func theFilesOfEveryVoiceThatTheGameHasAreNamedLikeThis() {
        // The directory listing of the game's own data: category 1 of voice 1 starts at `MANO0101.WAV` in directory 1.
        var speech = Speech(), generator = Fixed(value: UInt64.max)   // a draw just under 1: the last variant
        #expect(speech.line(voice: 1, typeID: 0, occasion: .select(strong: true), using: &generator)?.hasPrefix("speech/1/mano01") == true)
    }
}
