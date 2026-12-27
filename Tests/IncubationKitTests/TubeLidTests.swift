import Testing
import Foundation
import simd
@testable import IncubationKit

@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct TubeLidTests {
    /// The alien tube's lid (`L045EA00`) is a second block of 32 vertices in the model itself, relative to the hinge its part record names.
    @Test func theAlienTubeHasItsOwnLid() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let model = try data.loadObjectLibrary(worldSet: "A00").prototype(named: "L045EA00.3DI")
        let part = try #require(model.part)
        #expect(part.firstVertex == 24 && model.vertices.count == 56)
        #expect(part.offset == SIMD3(23, 1414, 400))
        #expect(model.polygons.count == 43, "17 of the ring and floor, 26 of the lid")
        // Shut, the lid lies within the model's own box; `OpenTube`'s swing stands it up on its hinge.
        let shut = model.blended(0), open = model.blended(1)
        let lid = part.firstVertex..<model.vertices.count
        #expect(lid.allSatisfy { shut.vertices[$0].z <= model.boundsMax.z && shut.vertices[$0].z >= model.boundsMin.z })
        #expect(lid.map { open.vertices[$0].z }.max()! - part.offset.z > 2000, "the open lid stands well above the rim")
    }

    /// The plant tube's hatch (`L015EH00`) has two flaps, which `OpenPlantTube` turns about x in opposite senses: a trap door, not a sliding one.
    @Test func thePlantTubeDropsItsTwoFlaps() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let model = try data.loadObjectLibrary(worldSet: "H00").prototype(named: "L015EH00.3DI")
        #expect(model.leaves.isEmpty && model.closedVertices == nil)
        #expect(model.flaps.map(\.hinge) == [SIMD3(0, -1760, 2240), SIMD3(0, 1760, 2240)])
        let shut = model.blended(0), open = model.blended(1)
        for flap in model.flaps {
            #expect(flap.range.allSatisfy { shut.vertices[$0].z <= model.boundsMax.z && abs(shut.vertices[$0].y) <= model.boundsMax.y }, "shut, the flap lies within the box")
            #expect(flap.range.map { open.vertices[$0].z }.min()! < flap.hinge.z - 1500, "open, it hangs below its hinge")
            #expect(flap.range.allSatisfy { open.vertices[$0].x == shut.vertices[$0].x }, "it turns about x")
        }
    }

    /// The models the scripts' tube commands find on the maps all have something to turn, but one: `L099EE00` has no part in its file, so there only the smoke and the sound play (`_C_111`, (9, 7)).
    @Test func theTubeCommandsFindAMovingPart() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var still: Set<String> = []
        for path in try data.missionPaths() {
            guard let map = try? data.loadLevelMap(path), let library = try? data.loadObjectLibrary(worldSet: map.worldSet), let script = try? data.loadMissionScript(forMap: path) else { continue }
            let targets = Set(script.allActions.compactMap { command -> GridPoint? in
                guard ["OpenTube", "OpenPlantTube"].contains(command.name), let x = command.number(at: 0), let y = command.number(at: 1) else { return nil }
                return GridPoint(x, y)
            })
            let moving = Set(Battlefield.propDoors(map: map, objects: library).map(\.prop.cell))
            for prop in map.props where targets.contains(prop.cell) && !moving.contains(prop.cell) {
                if let name = Battlefield.propModelName(number: prop.number, worldSet: map.worldSet, objects: library) { still.insert(name) }
            }
        }
        #expect(still == ["L099EE00.3DI"], "\(still.sorted())")
    }
}
