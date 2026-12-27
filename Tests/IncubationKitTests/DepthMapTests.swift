import Testing
import simd
@testable import IncubationKit

@Suite struct DepthMapTests {
    /// A lens that looks along z with the view depth in w: x / z and y / z on the screen.
    private let lens = simd_float4x4(columns: (SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 1), SIMD4(0, 0, 0, 0)))

    @Test func aWallHidesOnlyWhatLiesBehindItAndOnlyWhereItCovers() {
        // The left half of the picture, 1,000 away.
        let wall: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [(SIMD3(-1000, -1000, 1000), SIMD3(0, -1000, 1000), SIMD3(0, 1000, 1000)), (SIMD3(-1000, -1000, 1000), SIMD3(0, 1000, 1000), SIMD3(-1000, 1000, 1000))]
        let map = DepthMap(width: 100, height: 100, viewProjection: lens, triangles: wall)
        #expect(map.hides(depth: 1200, x: 25, y: 50))
        #expect(!map.hides(depth: 800, x: 25, y: 50), "in front of the wall")
        #expect(!map.hides(depth: 1200, x: 75, y: 50), "beside it")
        #expect(!map.hides(depth: 1200, x: -1, y: 50), "outside the picture")
    }

    @Test func aTriangleThatReachesBehindTheEyeIsCutAtTheFrontClip() {
        // A floor under the eye, from behind it to 4,000 ahead.
        let floor: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [(SIMD3(-5000, -500, -1000), SIMD3(5000, -500, -1000), SIMD3(0, -500, 4000))]
        let map = DepthMap(width: 100, height: 100, viewProjection: lens, triangles: floor)
        #expect(map.hides(depth: 3000, x: 50, y: 10) || map.hides(depth: 3000, x: 50, y: 90), "the floor is drawn on its side of the picture")
    }
}
