import Foundation
import simd
import Testing
@testable import IncubationKit

private func map(width: Int, height: Int, terrain: (Int, Int) -> UInt8 = { _, _ in 1 }, objectNumber: (Int, Int) -> UInt32 = { _, _ in 0 },
                 actionPoints: (Int, Int) -> UInt8 = { _, _ in 0 }, units: [LevelMap.Unit] = []) -> LevelMap {
    var cells: [LevelMap.Cell] = []
    for y in 0..<height {
        for x in 0..<width {
            cells.append(LevelMap.Cell(terrainClass: terrain(x, y), unitIndex: nil, objectWord: objectNumber(x, y) << 8, actionPoints: actionPoints(x, y)))
        }
    }
    return LevelMap(id: "_T_001", levelName: "Level01a", worldSet: "D00", width: width, height: height, cells: cells, units: units)
}

private func unit(_ name: String, x: Int, y: Int, owner: LevelMap.Owner) -> LevelMap.Unit {
    LevelMap.Unit(name: name, index: 0, typeID: 0, owner: owner, x: x, y: y, movementPoints: 0, hitPoints: 0, firePoints: 0,
                  frontArmour: 0, rearArmour: 0, weapon: 0, ammunition: 0, skills: Skills(), equipment: [], record: [])
}

private let noRules = GameRules(script: "")

@Suite struct BattlefieldTests {
    @Test func objectNamesFollowTheCatalogueConvention() {
        #expect(Battlefield.objectName(number: 10, worldSet: "D00") == "L010ED00.3DI")
        #expect(Battlefield.objectName(number: 3, worldSet: "A00") == "L003EA00.3DI")
        #expect(Battlefield.objectName(number: 116, worldSet: "X00") == "L116EX00.3DI")
    }

    @Test func eachCellIsFourMetresAndRowZeroIsAtZ0() {
        #expect(Battlefield.cellSize == 3200)
        let mesh = Battlefield.mesh(map: map(width: 3, height: 2), rules: noRules, objects: nil).mesh
        #expect(mesh.boundsMin.x == 0 && mesh.boundsMax.x == 3 * 3200)
        #expect(mesh.boundsMin.z == 0 && mesh.boundsMax.z == 2 * 3200)
        #expect(mesh.boundsMax.y == 0, "free ground is the zero level")
    }

    @Test func wallsRiseAndDeepHolesSink() {
        let walls = Battlefield.mesh(map: map(width: 3, height: 3, terrain: { x, y in x == 1 && y == 1 ? 2 : 1 }), rules: noRules, objects: nil).mesh
        #expect(walls.boundsMax.y == 2400)

        let pit = Battlefield.mesh(map: map(width: 3, height: 3, terrain: { x, y in x == 1 && y == 1 ? 4 : 1 }), rules: noRules, objects: nil).mesh
        #expect(pit.boundsMin.y == -6400 - 800, "outer walls reach 800 below the lowest top, so the block looks solid")
        #expect(pit.vertices.contains { $0.position.y == -6400 && $0.normal.y > 0.99 }, "the pit's own floor")
        #expect(pit.boundsMax.y == 0)
    }

    @Test func blocksGetSideFacesOnlyWhereTheNeighbourIsLower() {
        let flat = Battlefield.mesh(map: map(width: 2, height: 1), rules: noRules, objects: nil).mesh
        // 2 top quads plus the outer sides of the 2x1 block (the map edge counts as lower): each cell has
        // three outer sides, and the edge they share is not drawn.
        #expect(flat.vertices.count == (2 + 6) * 4)
        let withWall = Battlefield.mesh(map: map(width: 2, height: 1, terrain: { x, _ in x == 0 ? 2 : 1 }), rules: noRules, objects: nil).mesh
        #expect(withWall.vertices.count > flat.vertices.count, "a wall next to ground adds a visible side")
    }

    @Test func unitsStandAtTheirCellCentreAsColouredPillars() {
        let units = [unit("a", x: 1, y: 0, owner: .human(player: 1)), unit("b", x: 0, y: 1, owner: .computer)]
        let built = Battlefield.mesh(map: map(width: 2, height: 2, units: units), rules: noRules, objects: nil)
        #expect(built.statistics.unitsAsPillars == 2 && built.statistics.unitsWithModels == 0)

        let pillarTops = built.mesh.vertices.filter { $0.position.y == 1700 && $0.normal.y > 0.99 }
        let human = pillarTops.filter { $0.color == SIMD3(0.95, 0.95, 1.0) }
        let alien = pillarTops.filter { $0.color == SIMD3(0.92, 0.15, 0.15) }
        #expect(human.count == 4 && alien.count == 4)
        let humanMiddleX: Float = human.map { $0.position.x }.reduce(0, +) / 4
        let alienMiddleZ: Float = alien.map { $0.position.z }.reduce(0, +) / 4
        let expectedMiddle: Float = 1.5 * 3200
        #expect(humanMiddleX == expectedMiddle, "the human unit is on column 1")
        #expect(alienMiddleZ == expectedMiddle, "the alien is on row 1, higher z")
    }

    @Test func deploymentCellsAreMarkedInRed() {
        let built = Battlefield.mesh(map: map(width: 2, height: 2, actionPoints: { x, y in x == 1 && y == 1 ? 1 : 0 }), rules: noRules, objects: nil)
        let marks = built.mesh.vertices.filter { $0.color == SIMD3(1, 0.1, 0.1) }
        #expect(marks.count == 4)
        #expect(marks.allSatisfy { $0.position.y == 60 })
    }

    @Test func sceneryWithoutALibraryObjectBecomesAMarker() {
        let built = Battlefield.mesh(map: map(width: 2, height: 2, objectNumber: { x, y in x == 0 && y == 0 ? 12 : 0 }), rules: noRules, objects: nil)
        #expect(built.statistics.sceneryMissing == 1 && built.statistics.sceneryPlaced == 0)
        #expect(built.mesh.vertices.contains { $0.color == SIMD3(0.8, 0.7, 0.5) })
    }
}

/// Runs against the real install when it is present.
@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct OriginalBattlefieldTests {
    @Test func everyShippedMapBuildsABattlefield() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let rules = try data.loadRules()
        var libraries: [String: ObjectLibrary] = [:]
        for path in try data.missionPaths() {
            let map = try data.loadLevelMap(path)
            if libraries[map.worldSet] == nil { libraries[map.worldSet] = try? data.loadObjectLibrary(worldSet: map.worldSet) }
            let built = Battlefield.mesh(map: map, rules: rules, objects: libraries[map.worldSet])
            #expect(built.mesh.vertices.count >= map.width * map.height * 4, "\(path)")
            #expect(built.mesh.indices.allSatisfy { Int($0) < built.mesh.vertices.count }, "\(path)")
            let objects = map.cells.filter { $0.objectNumber != 0 }.count
            #expect(built.statistics.sceneryPlaced + built.statistics.sceneryTooLarge + built.statistics.sceneryMissing == objects, "\(path)")
            #expect(built.statistics.unitsAsPillars + built.statistics.unitsWithModels == map.units.count, "\(path)")
        }
    }
}
