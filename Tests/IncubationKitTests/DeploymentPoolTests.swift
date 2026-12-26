import Testing
@testable import IncubationKit

struct DeploymentPoolTests {
    @Test func theFirstSoldierIsInHandAndEachPlacedOneHandsOnToTheNext() {
        var pool = DeploymentPool([3, 4, 5])
        #expect(pool.current == 3)
        pool.removeCurrent()
        #expect(pool.current == 4)
        pool.removeCurrent()
        #expect(pool.current == 5)
        pool.removeCurrent()
        #expect(pool.current == nil)
    }

    @Test func placingTheLastOfTheListTakesTheOneBeforeInHand() {
        var pool = DeploymentPool([3, 4, 5])
        pool.previous()
        #expect(pool.current == 5)
        pool.removeCurrent()
        #expect(pool.current == 4)
    }

    @Test func aSoldierTakenBackGoesToTheEndAndTheOneInHandStays() {
        var pool = DeploymentPool([3, 4, 5])
        pool.removeCurrent()
        pool.add(3)
        #expect(pool.units == [4, 5, 3])
        #expect(pool.current == 4)
    }

    @Test func withNobodyInHandTheSoldierTakenBackIsInHand() {
        var pool = DeploymentPool([3])
        pool.removeCurrent()
        pool.add(3)
        #expect(pool.current == 3)
    }

    @Test func previousAndNextGoRoundTheEnds() {
        var pool = DeploymentPool([3, 4, 5])
        pool.previous()
        #expect(pool.current == 5)
        pool.next()
        #expect(pool.current == 3)
        pool.select(4)
        #expect(pool.current == 4)
        pool.select(9)
        #expect(pool.current == 4)
        var empty = DeploymentPool([])
        empty.next()
        empty.removeCurrent()
        #expect(empty.current == nil)
    }
}
