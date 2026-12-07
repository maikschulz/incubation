import Testing
import Foundation
@testable import IncubationKit

private struct GlideCase: Decodable {
    let start: [Int], goal: [Int], calls: [[Int]]
}

@Suite struct ViewGlideTests {
    /// 200 random starts and goals run through the executable's own `0x40eee0` in an emulator (`tools/reverse/glide_emulator.py`): the cameras it hands to `SetCamera`, draw by draw (the executable's order x, depth, height; the project's second axis is the height).
    @Test func theGlideAgreesWithTheExecutablesOnRandomMoves() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("glideCases.json")
        let cases = try JSONDecoder().decode([GlideCase].self, from: Data(contentsOf: url))
        func point(_ n: [Int], _ at: Int) -> SIMD3<Float> { SIMD3(Float(n[at]), Float(n[at + 2]), Float(n[at + 1])) }
        var wrong: [String] = []
        for (number, move) in cases.enumerated() {
            var shown: [[Int]] = []
            func record(_ eye: SIMD3<Float>, _ aim: SIMD3<Float>) { shown.append([Int(eye.x), Int(eye.z), Int(eye.y), Int(aim.x), Int(aim.z), Int(aim.y)]) }
            if var glide = ViewGlide(eye: point(move.start, 0), aim: point(move.start, 3), eyeGoal: point(move.goal, 0), aimGoal: point(move.goal, 3)) {
                while glide.step(), shown.count < 400 { record(glide.eye, glide.aim) }
            } else {
                record(point(move.goal, 0), point(move.goal, 3))
            }
            if shown != move.calls { wrong.append("#\(number) \(move.start) -> \(move.goal): \(shown.count) draws, executable \(move.calls.count)") }
        }
        #expect(wrong.isEmpty, "\(wrong.prefix(5))")
    }

    @Test func oneFarCoordinateMakesEveryCoordinateTakeAThird() throws {
        // The eye is 300 from its goal along z, the aim 900 along y: the aim's 900 sets the third for the eye too (two separate glides would give the eye a sixth).
        var glide = try #require(ViewGlide(eye: SIMD3(0, 0, 300), aim: SIMD3(0, 900, 0), eyeGoal: .zero, aimGoal: .zero))
        #expect(glide.divisor == 3)
        #expect(glide.step() && glide.eye.z == 300 && glide.aim.y == 900, "the first draw sets the camera where it stands")
        #expect(glide.step() && glide.eye.z == 200 && glide.aim.y == 600)
    }

    @Test func theCameraStopsShortOfTheGoal() throws {
        var glide = try #require(ViewGlide(eye: SIMD3(0, 0, 300), aim: SIMD3(0, 100, 0), eyeGoal: .zero, aimGoal: .zero))
        #expect(glide.divisor == 6)
        var draws = 0
        while glide.step() { draws += 1; #expect(draws < 100) }
        #expect(glide.eye != .zero && abs(glide.eye.z) <= 185, "not snapped onto the goal: the last step was within 30 and was never taken")
    }

    @Test func aFarEyeIsNotShown() {
        #expect(ViewGlide(eye: SIMD3(0, 32001, 0), aim: .zero, eyeGoal: .zero, aimGoal: .zero) == nil)
        #expect(ViewGlide(eye: SIMD3(0, 32000, 0), aim: .zero, eyeGoal: .zero, aimGoal: .zero) != nil)
        #expect(ViewGlide(eye: SIMD3(51200, 0, 0), aim: .zero, eyeGoal: .zero, aimGoal: .zero) != nil, "turning the view to the opposite corner glides")
    }
}
