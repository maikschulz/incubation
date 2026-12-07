import Testing
import Foundation
import simd
@testable import IncubationKit

@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct TubeLidTests {
    /// The alien tube's lid (`L045EA00`) is a solid plug, not a plate: a top, eight sides and an underside of its own, which the end of the swing takes away, leaving the model's own floor.
    @Test func theLidOfAnAlienTubeHasVolume() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let model = try data.loadObjectLibrary(worldSet: "A00").prototype(named: "L045EA00.3DI")
        let lidded = try #require(model.withCapLid())
        #expect(lidded.polygons.count == model.polygons.count + 10, "a top, eight sides and an underside")
        let range = try #require(lidded.lidPolygons)
        #expect(range.count == 10)
        let closed = lidded.lidPose(0)
        let top = closed.polygons[range.lowerBound].vertexIndices.map { closed.vertices[$0].z }
        let bottom = closed.polygons[range.upperBound - 1].vertexIndices.map { closed.vertices[$0].z }
        #expect(top.allSatisfy { $0 == 410 } && bottom.allSatisfy { $0 == 250 }, "the top flush with the rim (400) and the underside on the floor (240), a little above each")
        let open = lidded.lidPose(1)
        #expect(open.polygons.count == lidded.polygons.count, "when the swing is over the lid stays (the user's screenshot of the real game: it stands against the wall behind the tube)")
        let half = lidded.lidPose(0.5)
        #expect(half.vertices[lidded.part!.firstVertex] != closed.vertices[lidded.part!.firstVertex], "the lid has turned")
        // At the end of the swing (85 degrees) the lid's top has come up on its hinge edge, nearly standing.
        let hinge = lidded.part!.offset
        let tops = (lidded.part!.firstVertex..<(lidded.part!.firstVertex + 8)).map { open.vertices[$0] }
        #expect(tops.map { $0.z }.max()! - hinge.z > 2000, "the open lid stands well above the rim")
    }
}
