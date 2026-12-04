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

@Suite struct MainMapOrbitTests {
    @Test func theEyeTurnsAboutTheVerticalAxisThroughTheTarget() {
        // The default eye: 19072 + 56800 west and 98096 - 56800 south of the middle of the city, 9088 up.
        let base = MainMapCamera.eye(step: 1)
        var orbit = MainMapOrbit(height: base.y)
        #expect(orbit.eye(base: base) == base, "no turn, no change")
        var turned = orbit
        turned.step(dx: 512, dy: 0)                  // swing 1024: a quarter turn
        let eye = turned.eye(base: base)
        let was = SIMD2(base.x - MainMapCamera.target.x, base.z - MainMapCamera.target.z)
        let now = SIMD2(eye.x - MainMapCamera.target.x, eye.z - MainMapCamera.target.z)
        #expect(abs(simd_length(was) - simd_length(now)) < 1, "the distance from the axis stays")
        #expect(eye.y == base.y && abs(now.x - was.y) < 1 && abs(now.y + was.x) < 1, "(x, y) turns to (y, -x) for +1024: x cos + y sin, -x sin + y cos")
        orbit.step(dx: 0, dy: -10)
        #expect(orbit.height == Int(base.y) + 500, "moving the pointer up lifts the eye")
    }

    @Test func theSwingKeepsTheLargerOfTheMovementAndHalfTheLastSwingAndDiesAway() {
        var orbit = MainMapOrbit(height: 9000)
        orbit.step(dx: 40, dy: 0)
        #expect(orbit.swing == 80 && orbit.angle == 80)
        orbit.step(dx: 40, dy: 0)
        #expect(orbit.swing == 40, "a movement that is not larger in size than the last swing is not taken: half of the swing instead")
        orbit.step(dx: -60, dy: 0)
        #expect(orbit.swing == -120)
        for _ in 0..<10 { orbit.step(dx: 0, dy: 0) }
        #expect(orbit.swing == 0 && !orbit.isMoving)
        orbit.step(dx: 0, dy: -1000)
        #expect(orbit.height == 19200, "the height stops at 19200")
        orbit.step(dx: 0, dy: 1000)
        orbit.step(dx: 0, dy: 1000)
        #expect(orbit.height == -9600, "and at -9600")
    }
}
