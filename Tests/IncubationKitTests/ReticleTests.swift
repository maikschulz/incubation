import Testing
@testable import IncubationKit

@Suite struct ReticleTests {
    /// `0x42ff30`'s default case (`0x4302c0`...`0x430328`): the cell type 30...34 by the hit chance, the overlay's picture is 43 plus that; a chance of 0 is no mark at all.
    @Test func theReticleFollowsTheExecutablesFiveBands() {
        func reticle(_ chance: Int) -> Int? { AttackPreview(distance: 3, hitChance: chance, actionPointCost: 2).reticle }
        #expect(reticle(0) == nil)
        #expect(reticle(1) == 43 && reticle(20) == 43)
        #expect(reticle(21) == 44 && reticle(50) == 44)
        #expect(reticle(51) == 45 && reticle(70) == 45)
        #expect(reticle(71) == 46 && reticle(90) == 46)
        #expect(reticle(91) == 47 && reticle(100) == 47)
    }
}
