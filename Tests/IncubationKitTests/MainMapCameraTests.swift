import Testing
import simd
@testable import IncubationKit

@Suite struct MainMapCameraTests {
    @Test func theFirstStepsUseTheStandardEye() {
        #expect(MainMapCamera.eye(step: 1) == SIMD3(-19072, 9088, 98096))
        #expect(MainMapCamera.eye(step: 3) == SIMD3(-19072, 9088, 98096))
        #expect(MainMapCamera.eye(step: 37) == SIMD3(-19072, 9088, 98096))
    }

    @Test func laterStepsMoveTheEye() {
        #expect(MainMapCamera.eye(step: 9) == SIMD3(-19072, 19088, 98096))
        #expect(MainMapCamera.eye(step: 20) == SIMD3(15248, 18848, -18944))
        #expect(MainMapCamera.eye(step: 60) == SIMD3(121856, 19200, 0))
        #expect(MainMapCamera.eye(step: 79) == SIMD3(-3776, 14336, -4736))
    }

    @Test func theLensFollowsTheWindow() {
        #expect(abs(MainMapCamera.focalLength - 398.46) < 0.01)
        #expect(abs(MainMapCamera.verticalFieldOfView - 0.7336) < 0.001)
    }
}

@Suite struct BattleViewTests {
    @Test func theBattleLensFollowsItsWindow() {
        #expect(BattleView.focalLength == 400)
        #expect(abs(BattleView.verticalFieldOfView - 0.8035) < 0.001)
    }
}
