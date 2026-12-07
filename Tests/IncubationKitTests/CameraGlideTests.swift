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
        #expect(CameraGlide(from: SIMD3(0, 32001, 0), to: .zero) == nil, "more than 32,000 in height (the third coordinate): the camera is put there at once")
        #expect(CameraGlide(from: SIMD3(0, 32000, 0), to: .zero) != nil)
        #expect(CameraGlide(from: SIMD3(51200, 0, 0), to: .zero) != nil, "a far move along x is shown")
    }
}

@Suite struct ViewGlideTests {
    @Test func oneFarCoordinateMakesEveryCoordinateTakeAThird() throws {
        // The eye is 300 from its goal along z, the aim 900 along y: the aim's 900 sets the third for the eye too (two separate glides would give the eye a sixth).
        var glide = try #require(ViewGlide(eye: SIMD3(0, 0, 300), aim: SIMD3(0, 900, 0), eyeGoal: .zero, aimGoal: .zero))
        #expect(glide.divisor == 3)
        #expect(glide.step() && glide.eye.z == 200 && glide.aim.y == 600)
    }

    @Test func allNearTakesASixthAndArrivesExactly() throws {
        var glide = try #require(ViewGlide(eye: SIMD3(0, 0, 300), aim: SIMD3(0, 100, 0), eyeGoal: .zero, aimGoal: .zero))
        #expect(glide.divisor == 6)
        var draws = 0
        while glide.step() { draws += 1; #expect(draws < 100) }
        #expect(glide.eye == .zero && glide.aim == .zero)
    }

    @Test func aFarEyeIsNotShown() {
        #expect(ViewGlide(eye: SIMD3(0, 32001, 0), aim: .zero, eyeGoal: .zero, aimGoal: .zero) == nil)
        #expect(ViewGlide(eye: SIMD3(0, 32000, 0), aim: .zero, eyeGoal: .zero, aimGoal: .zero) != nil)
        #expect(ViewGlide(eye: SIMD3(51200, 0, 0), aim: .zero, eyeGoal: .zero, aimGoal: .zero) != nil, "turning the view to the opposite corner glides")
    }
}
