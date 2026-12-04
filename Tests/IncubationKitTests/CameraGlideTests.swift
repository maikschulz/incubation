import Testing
@testable import IncubationKit

@Suite struct CameraGlideTests {
    @Test func aFarCameraClosesAThirdOfTheWayADrawAndEndsOnTheGoal() throws {
        let glide = try #require(CameraGlide(from: SIMD3(3000, 0, 0), to: .zero))
        #expect(glide.divisor == 3)
        var position = SIMD3<Float>(3000, 0, 0)
        #expect(glide.step(&position) && position.x == 2000)
        #expect(glide.step(&position) && position.x == 1334)
        var draws = 2
        while glide.step(&position) { draws += 1; #expect(draws < 40) }
        #expect(position == .zero, "snaps onto the goal once within 30")
    }

    @Test func aNearCameraTakesASixthAndAJumpIsNotShown() throws {
        let near = try #require(CameraGlide(from: SIMD3(0, 0, 300), to: .zero))
        #expect(near.divisor == 6)
        var position = SIMD3<Float>(0, 0, 300)
        #expect(near.step(&position) && position.z == 250)
        #expect(CameraGlide(from: SIMD3(32001, 0, 0), to: .zero) == nil, "more than 32,000 along x: the camera is put there at once")
        #expect(CameraGlide(from: SIMD3(32000, 0, 0), to: .zero) != nil)
    }
}
