import Testing
@testable import IncubationKit

@Suite struct TrackpadGestureTests {
    @Test func aSidewaysSwipeCountsOnce() {
        var gesture = TrackpadGesture()
        var moves: [TrackpadGesture.Move] = []
        for _ in 0..<20 { moves.append(gesture.move(x: -10, y: 1)) }
        #expect(moves.filter { $0 != .none } == [.swipe(left: true)])
        var other = TrackpadGesture()
        #expect(other.move(x: 50, y: 0) == .swipe(left: false))
    }

    @Test func aShortSidewaysMovementDoesNothing() {
        var gesture = TrackpadGesture()
        for _ in 0..<3 { #expect(gesture.move(x: 12, y: 0) == .none) }
    }

    @Test func aScrollThatDriftsSidewaysDoesNotSwipe() {
        var gesture = TrackpadGesture()
        #expect(gesture.move(x: 1, y: 10) == .scroll)
        for _ in 0..<10 { #expect(gesture.move(x: 20, y: 2) == .scroll) }
        #expect(gesture.move(x: 20, y: 0) == .none)
    }

    @Test func aSwipeDoesNotScroll() {
        var gesture = TrackpadGesture()
        #expect(gesture.move(x: 10, y: 1) == .none)
        #expect(gesture.move(x: 5, y: 30) == .none)
    }
}
