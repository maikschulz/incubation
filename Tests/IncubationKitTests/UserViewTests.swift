import Testing
import Foundation
import simd
@testable import IncubationKit

@Suite struct UserViewTests {
    /// A wall standing across x = `x`, over `zRange` of the depth and 30,000 high.
    private func wall(x: Float, zRange: ClosedRange<Float>) -> RayScene {
        let a = SIMD3<Float>(x, 0, zRange.lowerBound), b = SIMD3<Float>(x, 0, zRange.upperBound)
        let c = SIMD3<Float>(x, 30000, zRange.lowerBound), d = SIMD3<Float>(x, 30000, zRange.upperBound)
        return RayScene(triangles: [(a, b, c), (b, d, c)])
    }

    @Test func theCornersAreTheExecutablesOffsets() {
        #expect(UserView.offset(direction: 0) == SIMD3(22400, 16000, 12800))
        #expect(UserView.offset(direction: 1) == SIMD3(22400, 16000, -12800))
        #expect(UserView.offset(direction: 2) == SIMD3(-22400, 16000, -12800))
        #expect(UserView.offset(direction: 3) == SIMD3(-22400, 16000, 12800))
    }

    @Test func aFreeLineKeepsTheCorner() {
        let aim = SIMD3<Float>(64000, 1600, 64000)
        let eye = UserView.eye(aim: aim, floor: 0, direction: 0, width: 40, height: 40, scene: RayScene())
        #expect(eye == UserView.clamp(aim + UserView.offset(direction: 0), width: 40, height: 40), "the corner, held under the highest eye")
        #expect(eye.y == 17600, "1,600 + (7 + 3) x 1600, under the highest eye")
    }

    @Test func theHighestEyeIsTheLevelsCameraHeight() {
        // The clamp's third limit is `[0x4fd0f4]` of the level file (`0x453366`), not a constant: a map with 32,000 lets the eye stand higher than the default 19,200.
        let high = SIMD3<Float>(0, 25000, 0)
        #expect(UserView.clamp(high, width: 40, height: 40).y == 19200)
        #expect(UserView.clamp(high, width: 40, height: 40, highest: 32000).y == 25000)
        #expect(UserView.clamp(SIMD3(0, 40000, 0), width: 40, height: 40, highest: 32000).y == 32000)
    }

    @Test func theEyeIsClampedToTheMapAndComesDownAgainstTheBorder() {
        // At x = 50,000 of a 20-cell map (limit 60,800) the eye would stand at 72,400 and is held to 60,800: 10,800 away, not under 9,600, so the height stays.
        let held = UserView.eye(aim: SIMD3(50000, 1600, 30000), floor: 0, direction: 0, width: 20, height: 20, scene: RayScene())
        #expect(held.x == 60800)
        #expect(held.y == 17600)
        // At 56,000 the clamp leaves 4,800: under 9,600, so the height changes by |dx| - 12,800.
        let near = UserView.eye(aim: SIMD3(56000, 1600, 30000), floor: 0, direction: 0, width: 20, height: 20, scene: RayScene())
        #expect(near.x == 60800)
        #expect(near.y == 17600 + 4800 - 12800)
    }

    @Test func aWallBetweenTheEyeAndTheSoldierTurnsTheEye() {
        let aim = SIMD3<Float>(64000, 1600, 64000)
        let scene = wall(x: 75000, zRange: 70000...80000)
        let eye = UserView.eye(aim: aim, floor: 0, direction: 0, width: 40, height: 40, scene: scene)
        let corner = aim + UserView.offset(direction: 0)
        #expect(eye != corner)
        #expect(scene.isClear(from: eye, to: SIMD3(64000, 1600, 64000)))
        #expect(scene.isClear(from: eye, to: SIMD3(64000, 4000, 64000)))
        // A turn about him: the same distance along the ground.
        #expect(abs(hypot(eye.x - aim.x, eye.z - aim.z) - hypot(corner.x - aim.x, corner.z - aim.z)) < 1)
    }

    @Test func theFirstTurnIsOneStepToTheSideOfAPositiveAngle() {
        // A wall that only blocks the exact corner: the first free eye is one 51-word step away (a smaller yaw, the clockwise turn), not the other side.
        let aim = SIMD3<Float>(64000, 1600, 64000)
        let corner = UserView.clamp(aim + UserView.offset(direction: 0), width: 40, height: 40)
        let scene = wall(x: 75000, zRange: 70200...71500)
        let eye = UserView.eye(aim: aim, floor: 0, direction: 0, width: 40, height: 40, scene: scene)
        let before = atan2(corner.x - aim.x, -(corner.z - aim.z)), after = atan2(eye.x - aim.x, -(eye.z - aim.z))
        #expect(abs((before - after) - 51 / 4096 * 2 * Float.pi) < 0.001)
    }

    @Test func theOrbitReproducesTheEye() {
        let aim = SIMD3<Float>(10000, 2000, 20000), eye = SIMD3<Float>(30000, 18000, 5000)
        let o = UserView.orbit(eye: eye, aim: aim)
        let back = aim + o.distance * SIMD3(sin(o.yaw) * cos(o.pitch), sin(o.pitch), -cos(o.yaw) * cos(o.pitch))
        #expect(simd_length(back - eye) < 1)
    }
}
