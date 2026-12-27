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

    @Test func theBattleStartsOverTheMiddleLookingAlmostStraightDown() {
        // `0x452420`'s fallback: eye (800 + (size - 1) x 3,200) / 2 on both axes and (800 + highest) / 2 up, aim 100 further along the depth and 100 above the floor.
        let camera = UserView.deploymentCamera(width: 20, height: 30, highest: 32000)
        #expect(camera.eye == SIMD3(30800, 16400, 46800))
        #expect(camera.aim == SIMD3(30800, 100, 46900))
    }

    @Test func theFreeViewStandsHighOverThePointAndLooksAhead() {
        // `0x453150`...`0x453270`: the point is held inside the map, the eye 24,000 up (above any level's limit), the aim on the floor 3,200 further along the depth.
        let view = UserView.freeView(over: SIMD2(32000, 16000), width: 20, height: 20)
        #expect(view.eye == SIMD3(32000, 24000, 16000))
        #expect(view.aim == SIMD3(32000, 0, 19200))
        let corner = UserView.freeView(over: SIMD2(0, 90000), width: 20, height: 20)
        #expect(corner.eye == SIMD3(800, 24000, 60800))
    }

    @Test func aTurnStartsInTheCornerOfTheMap() {
        // `0x41a71b`: the floor of the cell (1, 1), looking straight up; the glide from there to any view is shown (32,000 in height would be a jump).
        #expect(UserView.startUpCamera.eye == SIMD3(3200, 0, 3200))
        #expect(UserView.startUpCamera.aim == SIMD3(3200, 3200, 3200))
        #expect(ViewGlide(eye: UserView.startUpCamera.eye, aim: UserView.startUpCamera.aim, eyeGoal: SIMD3(30000, UserView.freeHeight, 30000), aimGoal: .zero) != nil)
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

    /// The direction routine `0x46d400` run in an emulator gave (-1, -0.5714286) for an eye 22,400 / 12,800 from its point (larger component 1); the pan multiplies it by 80.
    @Test func thePanMovesAlongTheViewWithItsLargerComponentScaledToOne() {
        let aim = SIMD3<Float>(0, 0, 0), eye = aim + UserView.offset(direction: 0)
        // Looking along (-1, -0.571): a drag down (dy 1) moves the point towards the viewer, (+1, +0.571) x 80.
        let down = UserView.panDelta(dx: 0, dy: 1, eye: eye, aim: aim)
        #expect(abs(down.x - 80) < 0.01 && abs(down.y - 45.714286) < 0.01)
        // A drag to the right (dx 1) moves it to the right of the view: (fy, -fx) = (-0.571, 1) x 80.
        let right = UserView.panDelta(dx: 1, dy: 0, eye: eye, aim: aim)
        #expect(abs(right.x + 45.714286) < 0.01 && abs(right.y - 80) < 0.01)
        // Straight along the depth (the free view's yaw): 80 a pixel, right is +x, down is -depth.
        let straight = UserView.panDelta(dx: 1, dy: 1, eye: SIMD3(0, 100, -1000), aim: .zero)
        #expect(abs(straight.x - 80) < 0.01 && abs(straight.y + 80) < 0.01)
    }

    /// `0x453510` stores the eye only on success: a soldier shut in a box that no turn gets round leaves the eye where it was.
    @Test func aCameraThatNoTurnFreesStaysWhereItWas() {
        let c = SIMD3<Float>(60000, 3000, 45000), r: Float = 5000
        func corner(_ i: Int) -> SIMD3<Float> { c + SIMD3((i & 1 == 0 ? -r : r), (i & 2 == 0 ? -r : r), (i & 4 == 0 ? -r : r)) }
        let faces: [[Int]] = [[0, 1, 3, 2], [4, 5, 7, 6], [0, 1, 5, 4], [2, 3, 7, 6], [0, 2, 6, 4], [1, 3, 7, 5]]
        var triangles: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = []
        for f in faces { triangles.append((corner(f[0]), corner(f[1]), corner(f[2]))); triangles.append((corner(f[0]), corner(f[2]), corner(f[3]))) }
        let start = SIMD3<Float>(74000, 16000, 52000)
        let eye = UserView.turnedClear(eye: start, about: SIMD3(60000, 1600, 45000), width: 40, height: 40, highest: 64000, scene: RayScene(triangles: triangles))
        #expect(eye == start)
    }

    /// The start camera relies on the place (0, 0) holding no soldier (`0x453150` would otherwise go to him): true of every shipped map but `_O_055`.
    @Test(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
    func noMapHoldsASoldierOnCellZeroZero() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let names = try FileManager.default.contentsOfDirectory(atPath: GameData.defaultRoot.appendingPathComponent("Missions").path).filter { $0.hasSuffix(".lev") }
        #expect(names.count > 100)
        var held: [String] = []
        for name in names where try data.loadLevelMap("Missions/\(name)").cell(x: 0, y: 0).unitIndex != nil { held.append(name) }
        #expect(held == ["_O_055.lev"], "only this map has one there: \(held)")
    }
}
