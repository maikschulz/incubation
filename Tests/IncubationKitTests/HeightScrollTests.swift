import Testing
@testable import IncubationKit

@Suite struct HeightScrollTests {
    @Test func aWheelStepIsTwentyPixelsWhateverItsSize() {
        #expect(UserView.heightDrag(scroll: 0.1, precise: false) == -20)
        #expect(UserView.heightDrag(scroll: 5, precise: false) == -20)
        #expect(UserView.heightDrag(scroll: -1, precise: false) == 20)
        #expect(UserView.heightDrag(scroll: 0, precise: false) == 0)
    }

    @Test func aTrackpadMovesAsFarAsTheFingersDo() {
        #expect(UserView.heightDrag(scroll: 1.5, precise: true) == -1.5)
        #expect(UserView.heightDrag(scroll: -40, precise: true) == 40)
        #expect(UserView.heightDrag(scroll: 0, precise: true) == 0)
    }
}
