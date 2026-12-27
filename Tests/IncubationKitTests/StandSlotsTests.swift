import Testing
@testable import IncubationKit

/// The stand animations of the battle (`0x4060b0`): four slots, a random unit record each.
@Suite struct StandSlotsTests {
    /// Countdowns of 0, so that the first draw fills the slots.
    private func slots() -> StandSlots { StandSlots(random: { _ in 0 }) }

    /// Hands out the records given, in turn.
    private func records(_ list: [Int]) -> (Int) -> Int {
        var next = 0
        return { _ in defer { next += 1 }; return list[next % list.count] }
    }

    @Test func atMostFourUnitsMoveAtATime() {
        var stand = slots()
        stand.draw(length: { _ in 90 }, random: records([0, 1, 2, 3, 4, 5]))
        for unit in 0..<4 { #expect(stand.frame(of: unit) == 1.5, "a draw moves it on by 1.5 frames") }
        #expect(stand.frame(of: 4) == 0, "the fifth unit stands still")
    }

    @Test func aStandPlaysOnceHoldsItsLastFrameAndGivesUpTheSlot() {
        var stand = slots()
        var asked = 0
        let pick: (Int) -> Int = { _ in asked += 1; return asked == 1 ? 7 : 199 }
        let length: (Int) -> Float? = { $0 == 7 ? 90 : nil }
        for _ in 0..<60 { stand.draw(length: length, random: pick) }
        #expect(stand.frame(of: 7) == 90, "60 draws of 1.5 frames")
        for _ in 0..<31 { stand.draw(length: length, random: pick) }
        #expect(stand.frame(of: 7) == 90, "held until the countdown of 90 draws is over")
        stand.draw(length: length, random: pick)
        #expect(stand.frame(of: 7) == 0)
    }

    @Test func anEmptyRecordLeavesTheSlotToTheNextDraw() {
        var stand = slots()
        let length: (Int) -> Float? = { $0 == 3 ? 90 : nil }
        stand.draw(length: length, random: { _ in 100 })
        #expect(stand.frame(of: 3) == 0)
        stand.draw(length: length, random: { _ in 3 })
        #expect(stand.frame(of: 3) == 1.5)
    }

    @Test func aUnitThatWalksOrFightsLeavesItsSlot() {
        var stand = slots()
        stand.draw(length: { $0 == 1 ? 90 : nil }, random: { _ in 1 })
        stand.draw(length: { _ in nil }, random: { _ in 1 })
        #expect(stand.frame(of: 1) == 0)
    }

    @Test func theFirstSlotOfTheNestIsKeptForTheNorcYn() {
        var stand = slots()
        stand.favourite = 0
        stand.draw(length: { _ in 90 }, random: records([10, 11, 12]))
        #expect(stand.frame(of: 0) == 1.5)
        for unit in 10...12 { #expect(stand.frame(of: unit) == 1.5) }
    }
}
