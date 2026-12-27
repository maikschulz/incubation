import Testing
@testable import IncubationKit

@Suite struct SlotScrollTests {
    @Test func aWheelStepMovesARow() {
        var list = SlotScroll()
        list.wheel(-1, precise: false)
        #expect(list.first == 1)
        list.wheel(-0.1, precise: false)
        #expect(list.first == 2)
        list.wheel(-3, precise: false)
        #expect(list.first == 5)
        list.wheel(1, precise: false)
        #expect(list.first == 4)
    }

    @Test func aTrackpadMovesARowForARowsHeight() {
        var list = SlotScroll()
        for _ in 0..<7 { list.wheel(-2, precise: true) }
        #expect(list.first == 0)
        list.wheel(-2, precise: true)
        #expect(list.first == 1)
        list.wheel(-31, precise: true)
        #expect(list.first == 3)
    }

    @Test func theListStopsAtItsEnds() {
        var list = SlotScroll()
        list.wheel(5, precise: false)
        #expect(list == SlotScroll())
        list.wheel(-100, precise: false)
        #expect(list.first == 20)
        // Nothing is left over from scrolling past an end: the way back starts at once.
        list.wheel(-200, precise: true)
        list.wheel(15, precise: true)
        #expect(list.first == 19)
    }

    @Test func noMovementScrollsNothing() {
        var list = SlotScroll()
        list.wheel(-3, precise: false)
        let before = list
        list.wheel(0, precise: false)
        list.wheel(0, precise: true)
        #expect(list == before)
    }

    @Test func theThumbStandsWhereADragShowsTheSameSlots() {
        for slot in 0...20 {
            var list = SlotScroll()
            for _ in 0..<slot { list.wheel(-1, precise: false) }
            var dragged = SlotScroll()
            dragged.drag(toY: list.thumb + 120)
            #expect(dragged.first == slot)
        }
    }
}
