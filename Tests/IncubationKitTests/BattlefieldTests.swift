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

    @Test func readsTheCatalogueInOrder() {
        let catalogue = WorldCatalogue(text: """
            [LCL]
            *  comment
            OBJ ("L040EA00.3DI",\t"Equipment",\t"Tube wall - 4 m");
            OBJ ("S005_00X.3DI", "Symbolobject", "Arrow 2D - large");
            OBJ ("L043EA00.3DI", "Equipment", "Tube wall ending");
            [END]
            """)
        #expect(catalogue.entries.map(\.fileName) == ["L040EA00.3DI", "S005_00X.3DI", "L043EA00.3DI"])
        #expect(catalogue.entries[2].description == "Tube wall ending")
        #expect(catalogue.entries[1].type == "Symbolobject")
    }

    @Test func wallPiecesAreTurnedToCoverTheirOwnWallAndNotOverhangIt() throws {
        // A wall ending reaching half a cell to one side of its origin and 1.25 cells to the other (the
        // original's "Tube wall ending"), standing on both ends of a wall of four blocked cells (class 2).
        let quad = makeObject(vertices: [SIMD3(-1600, -700, 0), SIMD3(4000, -700, 0), SIMD3(4000, 700, 0), SIMD3(-1600, 700, 0)],
                              polygons: [polygonRecord(indices: [0, 1, 2, 3])])
        let (directory, payload) = makeLibrary([("ENDING", quad)])
        let prototype = try ObjectLibrary(directory: directory, payload: payload).prototype(named: "ENDING")
        let wall = map(width: 6, height: 3, terrain: { x, y in y == 1 && (1...4).contains(x) ? 2 : 0 })

        func extent(ofCellX x: Int, cellY y: Int = 1) -> (low: SIMD3<Float>, high: SIMD3<Float>) {
            var mesh = RenderMesh()
            Battlefield.placeScenery(prototype, cellX: x, cellY: y, in: wall, ground: 0, mesh: &mesh)
            return (mesh.boundsMin, mesh.boundsMax)
        }
        let size = Battlefield.cellSize
        let left = extent(ofCellX: 1), right = extent(ofCellX: 4)
        #expect(abs(left.low.x - 0.5 * size) < 1 && abs(left.high.x - 2.25 * size) < 1, "the left ending runs right along the wall: \(left)")
        #expect(abs(right.low.x - 2.75 * size) < 1 && abs(right.high.x - 4.5 * size) < 1, "the right one is turned half a turn: \(right)")
        #expect(left.low.z > 0.7 * size && left.high.z < 1.3 * size, "and stays within its row")

        // On open floor the middle of the footprint goes over the cell, as before.
        var open = RenderMesh()
        Battlefield.placeScenery(prototype, cellX: 5, cellY: 0, in: wall, ground: 0, mesh: &open)
        #expect(abs((open.boundsMin.x + open.boundsMax.x) / 2 - 5 * size) < 1)
    }

    @Test func aCellNumberIsAPositionInTheCatalogueAndOtherwiseAnLNumber() throws {
        let catalogue = WorldCatalogue(text: "OBJ (\"L040EA00.3DI\", \"Equipment\", \"a\");\nOBJ (\"L043EA00.3DI\", \"Equipment\", \"b\");")
        let object = makeObject(vertices: [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 0, 1)], polygons: [polygonRecord(indices: [0, 1, 2])])
        let (directory, payload) = makeLibrary([("L040EA00.3DI", object), ("L043EA00.3DI", object), ("L100EX00.3DI", object)])
        let library = try ObjectLibrary(directory: directory, payload: payload)

        func resolve(_ number: Int) -> String? {
            Battlefield.resolveObjectName(number: number, worldSet: "A00", catalogue: catalogue, objects: library)
        }
        #expect(resolve(0) == "L040EA00.3DI", "position 0, not the L-number 0")
        #expect(resolve(1) == "L043EA00.3DI")
        #expect(resolve(100) == "L100EX00.3DI", "beyond the catalogue: the shared EX object of that L-number")
        #expect(resolve(77) == nil, "nothing by that number")
        #expect(Battlefield.resolveObjectName(number: 3, worldSet: "D00", catalogue: nil, objects: nil) == "L003ED00.3DI")
    }

    @Test func eachCellIsFourMetresAndRowZeroIsAtZ0() {
        #expect(Battlefield.cellSize == 3200)
        let mesh = Battlefield.mesh(map: map(width: 3, height: 2), rules: noRules, objects: nil).mesh
        // Cell (0, 0) is centred on the origin, as the level scenes' floors are.
        #expect(mesh.boundsMin.x == -1600 && mesh.boundsMax.x == 3 * 3200 - 1600)
        #expect(mesh.boundsMin.z == -1600 && mesh.boundsMax.z == 2 * 3200 - 1600)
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
        let expectedMiddle: Float = 3200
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
    /// Ground truth from the game's screens for "Secure the halls": on both sides of the deployment cells
    /// the game draws a pipe closed by an octagonal cap at each end. Those cells hold 15, 12, 12, 15.
    @Test func theFirstMissionsPipesResolveToTubeWalls() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let map = try data.loadLevelMap("Missions/_C_100.lev")
        let catalogue = try data.loadCatalogue(worldSet: map.worldSet)
        let library = try data.loadObjectLibrary(worldSet: map.worldSet)

        for row in [8, 11] {
            let names = (11...14).map {
                Battlefield.resolveObjectName(number: map.cell(x: $0, y: row).objectNumber, worldSet: map.worldSet, catalogue: catalogue, objects: library)
            }
            #expect(names == ["L043EA00.3DI", "L040EA00.3DI", "L040EA00.3DI", "L043EA00.3DI"], "row \(row)")
        }
        #expect(catalogue.entries[12].description == "Tube wall - 4 m" && catalogue.entries[15].description == "Tube wall ending")
    }

    @Test func everyShippedMapBuildsABattlefield() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let rules = try data.loadRules()
        var libraries: [String: ObjectLibrary] = [:]
        for path in try data.missionPaths() {
            let map = try data.loadLevelMap(path)
            if libraries[map.worldSet] == nil { libraries[map.worldSet] = try? data.loadObjectLibrary(worldSet: map.worldSet) }
            let built = Battlefield.mesh(map: map, rules: rules, objects: libraries[map.worldSet], catalogue: try? data.loadCatalogue(worldSet: map.worldSet))
            #expect(built.mesh.vertices.count >= map.width * map.height * 4, "\(path)")
            #expect(built.mesh.indices.allSatisfy { Int($0) < built.mesh.vertices.count }, "\(path)")
            let objects = map.cells.filter { $0.objectNumber != 0 }.count
            #expect(built.statistics.sceneryPlaced + built.statistics.sceneryTooLarge + built.statistics.sceneryMissing == objects, "\(path)")
            #expect(built.statistics.unitsAsPillars + built.statistics.unitsWithModels == map.units.count, "\(path)")
        }
    }
}
