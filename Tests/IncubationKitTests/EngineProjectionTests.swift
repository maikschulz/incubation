import Testing
import Foundation
@testable import IncubationKit

@Suite struct EngineProjectionTests {
    private struct Case: Decodable {
        var eye: [Int32], target: [Int32], point: [Int32], matrix: [Int32]
        var visible: Bool
        var x: Int32?, y: Int32?
    }

    /// The engine's matrix and projection against the DLL's own answers (`projection_emulator.py`): every word of the matrix and every screen place agree.
    @Test func theMatrixAndTheProjectionAgreeWithTheEngine() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("projectionCases.json")
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
        #expect(cases.count > 500)
        var wrongMatrix = 0, wrongPoint = 0
        for c in cases {
            let eye = SIMD3(c.eye[0], c.eye[1], c.eye[2]), target = SIMD3(c.target[0], c.target[1], c.target[2])
            let matrix = EngineProjection.matrix(direction: target.x - eye.x, target.y - eye.y, target.z - eye.z)
            if matrix != c.matrix { wrongMatrix += 1; continue }
            let got = EngineProjection.project(point: SIMD3(c.point[0], c.point[1], c.point[2]), eye: eye, matrix: matrix)
            if (got != nil) != c.visible || (got.map { $0.x != c.x || $0.y != c.y } ?? false) { wrongPoint += 1 }
        }
        #expect(wrongMatrix == 0, "\(wrongMatrix) matrices differ")
        #expect(wrongPoint == 0, "\(wrongPoint) projections differ")
    }
}
