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

    @Test func wallTubesAreClosedAtTheOuterEndsOfTheirWall() throws {
        // The original's tubes: a hexagonal cross-section along x. The ending has a cap on its high-x end only,
        // the straight piece none (both ends open).
        let profile: [(y: Int, z: Int)] = [(-737, 80), (-737, 2480), (-237, 3280), (263, 3280), (763, 2480), (763, 80)]
        func tube(from low: Int, to high: Int, capped: Bool) -> [UInt8] {
            let vertices = [low, high].flatMap { x in profile.map { SIMD3(x, $0.y, $0.z) } }
            var polygons: [[UInt8]] = []
            if capped { polygons.append(polygonRecord(indices: [7, 8, 9, 10, 11, 6])) }   // the real ending's winding
            polygons.append(polygonRecord(indices: [1, 7, 6, 0]))   // a side, so a straight piece has some surface
            return makeObject(vertices: vertices, polygons: polygons)
        }
        let (directory, payload) = makeLibrary([("ENDING", tube(from: -1608, to: 3992, capped: true)),
                                                ("STRAIGHT", tube(from: -4817, to: 1583, capped: false))])
        let library = try ObjectLibrary(directory: directory, payload: payload)
        let ending = try library.prototype(named: "ENDING"), straight = try library.prototype(named: "STRAIGHT")
        let cap = try #require(Battlefield.endCap(of: ending), "the ending's cap is found")
        #expect(cap.facesPositiveX)
        #expect(Battlefield.endCap(of: straight) == nil)

        let wall = map(width: 6, height: 3, terrain: { x, y in y == 1 && (1...4).contains(x) ? 2 : 0 })
        let size = Battlefield.cellSize
        /// The corners of closing polygons (five or more) across the tube at world x, facing the given way.
        func caps(_ prototype: Prototype, cellX: Int, at x: Float, facing sign: Float) -> Int {
            var mesh = RenderMesh()
            Battlefield.placeScenery(prototype, cellX: cellX, cellY: 1, in: wall, ground: 0, wallCap: cap, mesh: &mesh)
            return mesh.vertices.filter { abs($0.position.x - x) < 40 && $0.normal.x * sign > 0.9 }.count
        }
        // Left ending (cell 1) and right ending (cell 4): the cap is at the wall's outer end, facing away from it.
        #expect(caps(ending, cellX: 1, at: 0.5 * size, facing: -1) == 6, "left: cap faces out")
        #expect(caps(ending, cellX: 1, at: 2.25 * size, facing: 1) == 0, "and not into the wall")
        #expect(caps(ending, cellX: 4, at: 4.5 * size, facing: 1) == 6, "right: cap faces out")
        #expect(caps(ending, cellX: 4, at: 2.75 * size, facing: -1) == 0)
        // A straight piece at the left end gets a closing copy on the open end only.
        #expect(caps(straight, cellX: 1, at: 0.5 * size, facing: -1) == 6, "the open end is closed")
        #expect(caps(straight, cellX: 1, at: 2.5 * size, facing: 1) == 0, "the end inside the wall stays open")
    }

    @Test func aWallEndingStandsInAPostOneCellWide() throws {
        // The original's walls end in big posts: the catalogue's "Tube wall crossing" on every "Tube wall ending" cell.
        let catalogue = WorldCatalogue(text: "OBJ (\"CROSS\", \"Equipment\", \"Tube wall crossing\");\nOBJ (\"END\", \"Equipment\", \"Tube wall ending\");")
        let post = makeObject(vertices: [SIMD3(-1600, -1600, 0), SIMD3(1600, -1600, 0), SIMD3(1600, 1600, 4000), SIMD3(-1600, 1600, 4000)],
                              polygons: [polygonRecord(indices: [0, 1, 2, 3])])
        let end = makeObject(vertices: [SIMD3(-1600, -700, 0), SIMD3(4000, -700, 0), SIMD3(4000, 700, 3000), SIMD3(-1600, 700, 3000)],
                             polygons: [polygonRecord(indices: [0, 1, 2, 3])])
        let (directory, payload) = makeLibrary([("CROSS", post), ("END", end)])
        let library = try ObjectLibrary(directory: directory, payload: payload)
        let wall = map(width: 5, height: 3, terrain: { x, y in y == 1 && (1...3).contains(x) ? 2 : 0 }, objectNumber: { x, y in y == 1 && x == 1 ? 1 : 0 })
        let size = Battlefield.cellSize

        let mesh = Battlefield.mesh(map: wall, rules: noRules, objects: library, catalogue: catalogue, groundBlocks: false, includeUnits: false).mesh
        let top = Battlefield.topHeight(ofTerrainClass: 2) + 4000   // the post stands on its cell's ground
        let atTop = mesh.vertices.filter { abs($0.position.y - top) < 1 }.map(\.position.x)
        #expect(atTop.contains { abs($0 - size * 0.5) < 1 } && atTop.contains { abs($0 - size * 1.5) < 1 }, "the post spans cell 1 exactly: \(atTop)")

        let without = Battlefield.mesh(map: wall, rules: noRules, objects: library, catalogue: WorldCatalogue(text: "OBJ (\"CROSS\", \"Equipment\", \"Pillar\");\nOBJ (\"END\", \"Equipment\", \"Tube wall ending\");"),
                                       groundBlocks: false, includeUnits: false).mesh
        #expect(without.vertices.count < mesh.vertices.count, "no crossing in the catalogue, no post")
    }

    @Test func aStraightWallPieceEndingInTheOpenGetsNoPost() throws {
        let catalogue = WorldCatalogue(text: "OBJ (\"CROSS\", \"Equipment\", \"Tube wall crossing\");\nOBJ (\"STRAIGHT\", \"Equipment\", \"Tube wall - 4 m\");")
        let post = makeObject(vertices: [SIMD3(-1600, -1600, 0), SIMD3(1600, -1600, 0), SIMD3(1600, 1600, 9000), SIMD3(-1600, 1600, 9000)],
                              polygons: [polygonRecord(indices: [0, 1, 2, 3])])
        let straight = makeObject(vertices: [SIMD3(-4800, -700, 0), SIMD3(1600, -700, 0), SIMD3(1600, 700, 3000), SIMD3(-4800, 700, 3000)],
                                  polygons: [polygonRecord(indices: [0, 1, 2, 3])])
        let (directory, payload) = makeLibrary([("CROSS", post), ("STRAIGHT", straight)])
        let library = try ObjectLibrary(directory: directory, payload: payload)
        // A wall along row 2 of a 7 x 5 field from x = 0 (against the edge) to x = 4 (free end).
        let wall = map(width: 7, height: 5, terrain: { x, y in y == 2 && x <= 4 ? 2 : 0 }, objectNumber: { x, y in y == 2 && x <= 4 ? 1 : 0 })
        let mesh = Battlefield.mesh(map: wall, rules: noRules, objects: library, catalogue: catalogue, groundBlocks: false, includeUnits: false).mesh
        let top = Battlefield.topHeight(ofTerrainClass: 2) + 9000
        // Only an ending (a "wall ending" cell) stands in a post; a straight piece that stops in the open is closed flat.
        #expect(!mesh.vertices.contains { abs($0.position.y - top) < 1 }, "no post anywhere on the wall")
    }

    @Test func aSceneIsTheGroundOnlyIfItCoversTheGridWithoutSprawling() {
        let field = map(width: 20, height: 20)   // cells centred at 3,200 * cell: -1,600 ... 62,400
        // Level01e: floor, walls and roof span the grid exactly.
        #expect(Battlefield.sceneCovers(field, low: SIMD2(-1600, -1600), high: SIMD2(62400, 62400)))
        // A level with its surroundings (sky, neighbouring halls), a few grids wide.
        #expect(Battlefield.sceneCovers(field, low: SIMD2(-60800, -131200), high: SIMD2(188800, 150000)))
        // World E's level scenes: props spread over many times the grid (cutscene sets), and a scene that misses it.
        #expect(!Battlefield.sceneCovers(field, low: SIMD2(-897_798, -895_677), high: SIMD2(821_586, 791_186)))
        #expect(!Battlefield.sceneCovers(field, low: SIMD2(100_000, 100_000), high: SIMD2(160_000, 160_000)))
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

extension BattlefieldTests {
    @Test func theScenesFloorGivesEachCellItsHeightAndThingsStandOnIt() throws {
        // A floor at height 1,500 under cells 0 and 1 of a row of three, none under cell 2.
        var scene = RenderMesh()
        let top: Float = 1500
        scene.appendQuad(SIMD3(-1600, top, -1600), SIMD3(-1600, top, 1600), SIMD3(4800, top, 1600), SIMD3(4800, top, -1600), color: SIMD3(1, 1, 1))
        let field = map(width: 3, height: 1, terrain: { _, _ in 2 }, objectNumber: { x, _ in x == 1 ? 1 : 0 })
        let heights = Battlefield.groundHeights(of: scene, map: field)
        // Cells 0 and 1 (x = 0, 3,200) are under the quad; it ends at x = 4,800, so cell 2 (x = 6,400) is not.
        #expect(heights == [1500, 1500, nil])

        let catalogue = WorldCatalogue(text: "OBJ (\"A\", \"Equipment\", \"a\");\nOBJ (\"BOX\", \"Equipment\", \"Box\");")
        let box = makeObject(vertices: [SIMD3(-400, -400, 0), SIMD3(400, -400, 0), SIMD3(400, 400, 800), SIMD3(-400, 400, 800)], polygons: [polygonRecord(indices: [0, 1, 2, 3])])
        let (directory, payload) = makeLibrary([("A", box), ("BOX", box)])
        let library = try ObjectLibrary(directory: directory, payload: payload)
        let built = Battlefield.mesh(map: field, rules: noRules, objects: library, catalogue: catalogue, groundBlocks: false, includeUnits: false, groundHeights: heights)
        #expect(built.mesh.boundsMin.y == 1500, "on the scene's floor, not on the wall cell's schematic block of 2,400")
    }

    @Test func aDoorIsStoredRetractedAndDrawnClosedUnlessTheGameHasItOpen() throws {
        let open = Prototype(name: "DOOR", radius: 1, boundsMin: SIMD3(-1500, -100, 0), boundsMax: SIMD3(1500, 100, 3600),
                             vertices: [SIMD3(-1500, 0, -3200), SIMD3(1500, 0, -3200), SIMD3(1500, 0, 400), SIMD3(-1500, 0, 400)],
                             polygons: [Polygon(planeID: 0, planeDistance: 0, kind: 16, color: 0x3186, material: 0, vertexIndices: [0, 1, 2, 3],
                                                textureCoordinates: [TextureCoordinate](repeating: TextureCoordinate(u: 0, v: 0), count: 4))],
                             closedVertices: [SIMD3(-1500, 0, 0), SIMD3(1500, 0, 0), SIMD3(1500, 0, 3600), SIMD3(-1500, 0, 3600)])
        #expect(open.closed().vertices.map(\.z) == [0, 0, 3600, 3600])
        #expect(open.vertices.map(\.z) == [-3200, -3200, 400, 400])
        let plain = Prototype(name: "WALL", radius: 1, boundsMin: .zero, boundsMax: .zero, vertices: open.vertices, polygons: open.polygons)
        #expect(plain.closed() == plain, "only doors have a closed pose")
    }

    @Test func theMapsPropTableIsTheSceneryAndWorldEsWholeGround() throws {
        // A floor 3200 square (`L011EE00`), a crate and a door among the props of a world E map: the floor is placed where the record says and turned by it, the crate and the door are left to the play view.
        let floor = makeObject(vertices: [SIMD3(0, 0, 0), SIMD3(3200, 0, 0), SIMD3(3200, 1600, 0), SIMD3(0, 1600, 0)], polygons: [polygonRecord(indices: [0, 1, 2, 3])])
        let crate = makeObject(vertices: [SIMD3(0, 0, 0), SIMD3(100, 0, 0), SIMD3(0, 100, 0)], polygons: [polygonRecord(indices: [0, 1, 2])])
        let (directory, payload) = makeLibrary([("L011EE00.3DI", floor), ("L101EX00.3DI", crate), ("L100EX00.3DI", crate)])
        let library = try ObjectLibrary(directory: directory, payload: payload)
        #expect(Battlefield.propModelName(number: 11, worldSet: "E00", objects: library) == "L011EE00.3DI")
        #expect(Battlefield.propModelName(number: 100, worldSet: "E00", objects: library) == "L100EX00.3DI")
        #expect(Battlefield.propModelName(number: 12, worldSet: "E00", objects: library) == nil)
        let base = map(width: 4, height: 4)
        let props = [LevelMap.Prop(letter: 69, number: 11, x: 6400, y: 3200, z: 0, yaw: 1024), LevelMap.Prop(letter: 69, number: 101, x: 0, y: 0, z: 0, yaw: 0)]
        let level = LevelMap(id: "_T_002", levelName: "Level05a", worldSet: "E00", width: 4, height: 4, cells: base.cells, units: [], props: props)
        let mesh = Battlefield.propScenery(map: level, objects: library)
        #expect(mesh.vertices.count == 4, "the floor only: the crate is the play view's")
        // A quarter turn (1024 of 4096) takes the floor's x axis to the map's -y (the sense of the crates' ring): its corners fall on x 6400...6400 + 1600 and y 3200 - 3200...3200.
        #expect(abs(mesh.boundsMin.x - 6400) < 1 && abs(mesh.boundsMax.x - 8000) < 1)
        #expect(abs(mesh.boundsMin.z - 0) < 1 && abs(mesh.boundsMax.z - 3200) < 1 || abs(mesh.boundsMin.z - 3200) < 1 && abs(mesh.boundsMax.z - 6400) < 1)
    }

    @Test func aDoorPropIsShutOrOpenAsTheGameHasIt() throws {
        let open = Prototype(name: "L100EX00.3DI", radius: 1, boundsMin: SIMD3(-1500, -100, 0), boundsMax: SIMD3(1500, 100, 3600),
                             vertices: [SIMD3(-1500, 0, -3200), SIMD3(1500, 0, -3200), SIMD3(1500, 0, 400), SIMD3(-1500, 0, 400)],
                             polygons: [Polygon(planeID: 0, planeDistance: 0, kind: 16, color: 0x3186, material: 0, vertexIndices: [0, 1, 2, 3],
                                                textureCoordinates: [TextureCoordinate](repeating: TextureCoordinate(u: 0, v: 0), count: 4))],
                             closedVertices: [SIMD3(-1500, 0, 0), SIMD3(1500, 0, 0), SIMD3(1500, 0, 3600), SIMD3(-1500, 0, 3600)])
        let prop = LevelMap.Prop(letter: 69, number: 100, x: 3200, y: 3200, z: 0, yaw: 0)
        let level = LevelMap(id: "_T_003", levelName: "Level05a", worldSet: "E00", width: 4, height: 4, cells: map(width: 4, height: 4).cells, units: [], props: [prop])
        let shut = Battlefield.propDoorMesh([(prop, open)], map: level) { _ in true }
        let retracted = Battlefield.propDoorMesh([(prop, open)], map: level) { _ in false }
        #expect(shut.boundsMax.y == 3600 && shut.boundsMin.y == 0)
        #expect(retracted.boundsMin.y == -3200 && retracted.boundsMax.y == 400)
        #expect(shut.boundsMin.x == 3200 - 1500 && shut.boundsMax.x == 3200 + 1500)
    }

    @Test func aRampThatCoversManyCellsIsPlacedOnceForTheWholeCluster() throws {
        // A 5 x 3 cell ramp (origin on the middle row's first cell) whose fifteen cells all carry its number.
        let catalogue = WorldCatalogue(text: "OBJ (\"BEAM\", \"Equipment\", \"a\");\nOBJ (\"RAMP\", \"Equipment\", \"Ramp\");")
        let ramp = makeObject(vertices: [SIMD3(-1600, -4800, 0), SIMD3(14400, -4800, 0), SIMD3(14400, 4800, 6400), SIMD3(-1600, 4800, 6400)],
                              polygons: [polygonRecord(indices: [0, 1, 2, 3])])
        let beam = makeObject(vertices: [SIMD3(-100, -100, 0), SIMD3(100, -100, 0), SIMD3(0, 100, 100)], polygons: [polygonRecord(indices: [0, 1, 2])])
        let (directory, payload) = makeLibrary([("BEAM", beam), ("RAMP", ramp)])
        let library = try ObjectLibrary(directory: directory, payload: payload)
        let field = map(width: 9, height: 5, terrain: { _, _ in 1 }, objectNumber: { x, y in (1...5).contains(x) && (1...3).contains(y) ? 1 : 0 })
        let built = Battlefield.mesh(map: field, rules: noRules, objects: library, catalogue: catalogue, groundBlocks: false, includeUnits: false)
        #expect(built.mesh.vertices.count == 4, "one copy of the ramp, not fifteen")
        #expect(built.statistics.sceneryPlaced == 15 && built.statistics.sceneryTooLarge == 0)
        let size = Battlefield.cellSize
        #expect(abs(built.mesh.boundsMin.x - (size - 1600)) < 1 && abs(built.mesh.boundsMax.x - (5 * size + 1600)) < 1,
                "it covers cells 1...5 across: \(built.mesh.boundsMin.x) ... \(built.mesh.boundsMax.x)")
    }

    @Test func inWorldsEAndFACellObjectsAreDrawnAsPlainBlocksOfTheTableHeight() throws {
        // A catalogue of editor parts, as the one of world E.
        let parts = (1...25).map { "OBJ (\"P\($0)\", \"PART_A\", \"Floor \($0)\");" }.joined(separator: "\n")
        let catalogue = WorldCatalogue(text: parts)
        #expect(Battlefield.usesHeightCodes(catalogue))
        #expect(!Battlefield.usesHeightCodes(WorldCatalogue(text: "OBJ (\"L040EA00.3DI\", \"Equipment\", \"Tube wall - 4 m\");")))

        var plain = map(width: 2, height: 2, terrain: { x, y in x == 0 && y == 0 ? 2 : 0 }, objectNumber: { x, y in x == 0 && y == 0 ? 12 : 0 })
        plain = LevelMap(id: plain.id, levelName: plain.levelName, worldSet: "E00", width: 2, height: 2, cells: plain.cells, units: [],
                         objectHeights: [3200, 0, 0, 0])
        let built = Battlefield.mesh(map: plain, rules: noRules, objects: nil, catalogue: catalogue, includeUnits: false)
        #expect(built.statistics.sceneryAsHeights == 1 && built.statistics.sceneryTooLarge == 0 && built.statistics.sceneryMissing == 0)
        #expect(built.mesh.vertices.map(\.position.y).max() == 3200, "the block is as high as the table says, and no catalogue piece is drawn")
    }
}

extension BattlefieldTests {
    @Test func anObjectNumberWithNoModelIsCountedButNotDrawn() throws {
        // The library knows other objects, but not the one the cell names (the filler numbers of a hall, the Arrow symbol).
        let object = makeObject(vertices: [SIMD3(-160, 112, -48), SIMD3(160, -48, 32), SIMD3(-160, -48, 32)], polygons: [polygonRecord(indices: [0, 1, 2])])
        let (directory, payload) = makeLibrary([("L001EA00.3DI", object)])
        let library = try ObjectLibrary(directory: directory, payload: payload)
        let built = Battlefield.mesh(map: map(width: 2, height: 2, objectNumber: { x, y in x == 0 && y == 0 ? 77 : 0 }), rules: noRules, objects: library)
        #expect(built.statistics.sceneryMissing == 1 && built.statistics.sceneryPlaced == 0)
        #expect(!built.mesh.vertices.contains { $0.color == SIMD3(0.8, 0.7, 0.5) })
    }
}

/// Runs against the real install when it is present.
@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct OriginalBattlefieldTests {
    /// Ground truth from the game's screens for "Secure the halls": on both sides of the deployment cells
    /// the game draws a pipe closed by an octagonal cap at each end. Those cells hold 15, 12, 12, 15.
    /// The platforms' heights are absolute: the floor under a platform's cell is the bottom of its shaft (-360,000 in `_C_105`), and a model put on it was drawn 112 cells down (a few pixels wide in the overview).
    @Test func aPlatformIsDrawnAtItsPropsOwnHeightNotAtTheBottomOfItsShaft() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let map = try data.loadLevelMap("Missions/_C_105.lev")
        let objects = try data.loadObjectLibrary(worldSet: map.worldSet)
        let script = try data.loadMissionScript(forMap: "Missions/_C_105.lev")
        let platforms = Battlefield.platformProps(map: map, objects: objects, centres: script.platformCentres)
        #expect(platforms.count == 3, "the three platforms a, b and c")
        let mesh = Battlefield.platformMesh(platforms, map: map, shifts: [:])
        let lowest = mesh.vertices.map { $0.position.y }.min() ?? 0, highest = mesh.vertices.map { $0.position.y }.max() ?? 0
        #expect(lowest >= -1500 && highest <= 1700, "the model's own z (-1,400 ... 1,600) above the prop's z of 0, not 360,000 lower: \(lowest) ... \(highest)")
    }

    /// `FootBridge2` (`0x415110`) drops one model: the prop nearest the first cell with the code, found within 500 x 500 x 12,800 of the point 160 beside and 4,800 below the cell's object (at the cell's corner, height 0), or the
    /// second cell's. In `_C_163` each code names two cells side by side and the floor piece `L069` stands on the second, so the first has none in its box.
    /// The mines turn: the scene-object loop of `0x407100` adds 51 of 4,096 to a kind 2 object's yaw each draw (`0x407199`), 20 draws a second, and nothing is drawn for a mine whose bomb has not landed.
    @Test func aMineTurnsAbout51UnitsADraw() throws {
        let objects = try GameData(root: GameData.defaultRoot).loadObjectLibrary(worldSet: "A00")
        let stage = FigureStage(actors: [:], objects: objects)
        stage.mineCells = [GridPoint(3, 3)]
        func corners(at now: Double) -> [SIMD3<Float>] { stage.mesh(now: now).vertices.map(\.position) }
        let (start, later, wrapped) = (corners(at: 0), corners(at: 0.05), corners(at: 4096.0 / 51 / 20))
        #expect(!start.isEmpty)
        #expect(start != later, "one draw on, the mine has turned")
        let centre = SIMD3<Float>(3 * Battlefield.cellSize, 0, 3 * Battlefield.cellSize)
        let radii = { (points: [SIMD3<Float>]) in points.map { simd_length(SIMD2($0.x - centre.x, $0.z - centre.z)) } }
        #expect(zip(radii(start), radii(later)).allSatisfy { abs($0 - $1) < 0.5 }, "about the vertical through its origin over the cell")
        let east = start.indices.max { start[$0].x < start[$1].x }!
        #expect(later[east].z < start[east].z, "the record's yaw word grows, the sense of `propMapping` (the word negated): a point to the right swings to smaller z")
        #expect(abs(simd_length(SIMD2(later[east].x - start[east].x, later[east].z - start[east].z)) - 2 * 350 * sin(51.0 * .pi / 4096)) < 15, "51 of 4,096 a draw")
        #expect(zip(start, wrapped).allSatisfy { simd_length($0 - $1) < 30 }, "a whole turn takes 4,096 / 51 draws")
    }

    /// A fire flickers: the scene-object loop (`0x4071af`, kind 1) gives each of the fire model's two parts a new random z angle every draw, so the flame cards jump to new headings 20 times a second, and the glow on the floor stays.
    @Test func aFireFlickersByTurningItsFlameCardsEveryDraw() throws {
        let objects = try GameData(root: GameData.defaultRoot).loadObjectLibrary(worldSet: "A00")
        let fire = try objects.prototype(named: "A_FIRE1.3DI")
        #expect(fire.turningParts.map(\.vertices) == [4..<12, 12..<20], "the two parts' records")
        let stage = FigureStage(actors: [:], objects: objects)
        stage.fireObjects = [(GridPoint(3, 3), 6)]
        func corners(at now: Double) -> [SIMD3<Float>] { stage.mesh(now: now).vertices.map(\.position) }
        let (first, same, next, third) = (corners(at: 0), corners(at: 0.01), corners(at: 0.05), corners(at: 0.10))
        #expect(!first.isEmpty)
        #expect(first == same, "within one draw the picture is the same")
        #expect(first != next && next != third, "every draw the cards have new headings")
        // The glow quad (the polygon of vertices 0...3, four of the mesh's vertices at the pivot's height) does not move; the polygons are 4-cornered and added in the model's order, the last being the glow.
        #expect(Set(first.suffix(4)) == Set(next.suffix(4)), "the glow on the floor stays")
    }

    /// A glow flashes: the scene-object loop (`0x40726a`, type 4) adds a random angle to the model's yaw every draw, the second state (`GLOW2`) as much as the first.
    @Test func aGlowTurnsToANewHeadingEveryDraw() throws {
        let objects = try GameData(root: GameData.defaultRoot).loadObjectLibrary(worldSet: "D00")
        for kind in [1, 2] {
            let stage = FigureStage(actors: [:], objects: objects)
            stage.glowObjects = [GameState.Glow(cell: GridPoint(3, 3), kind: kind, offset: SIMD2(40, -60))]
            func corners(at now: Double) -> [SIMD3<Float>] { stage.mesh(now: now).vertices.map(\.position) }
            let (first, same, next, third) = (corners(at: 0), corners(at: 0.01), corners(at: 0.05), corners(at: 0.10))
            #expect(!first.isEmpty)
            #expect(first == same, "within one draw the picture is the same")
            #expect(first != next && next != third, "every draw a new heading (kind \(kind))")
        }
    }

    /// The drawbridge (`L026ED00`): its two leaves' vertices are relative to their hinges; lowered (words 0) it spans the gap flat, raised (960, -960) both leaves stand up.
    @Test func theDrawbridgeLiesFlatLoweredAndStandsUpRaised() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let map = try data.loadLevelMap("Missions/_C_117.lev")
        let objects = try data.loadObjectLibrary(worldSet: map.worldSet)
        let bridge = Battlefield.hingedProps(map: map, objects: objects)
        #expect(bridge.count == 1)
        let flat = Battlefield.hingedMesh(bridge, turns: { _ in [0, 0] }).vertices.map(\.position)
        let raised = Battlefield.hingedMesh(bridge, turns: { _ in [960, -960] }).vertices.map(\.position)
        #expect(!flat.isEmpty)
        #expect(flat.map(\.y).max()! < 500, "lowered, the whole bridge is at or below the floor")
        #expect(raised.map(\.y).max()! > 10_000, "raised, the leaves' tips stand high")
        let depth = { (v: [SIMD3<Float>]) in v.map(\.z).max()! - v.map(\.z).min()! }
        #expect(depth(flat) > 30_000, "lowered it spans about ten cells")
        let middle = { (v: [SIMD3<Float>]) in v.contains { abs($0.z - Float(bridge[0].prop.y)) < 3_000 } }
        #expect(middle(flat) && !middle(raised), "raised, the middle of the gap is open (the leaves stand at the ends)")
    }

    /// The warning light's third angle word (`0x41e55a`: +512 / 5, so 102 a draw) is the blob's yaw, the same word a mine's record turns by 51: both go the sense of `propMapping`, so a positive step swings the lamp's right side to smaller z.
    @Test func aWarningLightTurnsTheSameWayAsAMineForAPositiveStep() throws {
        let objects = try GameData(root: GameData.defaultRoot).loadObjectLibrary(worldSet: "A00")
        let centre = SIMD3<Float>(30_000, 5_000, 30_000)
        func swing(step: Int) -> Float {
            let stage = FigureStage(actors: [:], objects: objects)
            stage.beacons = [GameState.Beacon(position: centre, step: step)]
            let (a, b) = (stage.mesh(now: 0).vertices.map(\.position), stage.mesh(now: 0.05).vertices.map(\.position))
            guard a.count == b.count, !a.isEmpty else { return 0 }
            // The sum of the cross products about the light's axis: negative is a turn that takes +x toward -z.
            return zip(a, b).reduce(0) { $0 + ($1.0.x - centre.x) * ($1.1.z - centre.z) - ($1.0.z - centre.z) * ($1.1.x - centre.x) }
        }
        #expect(swing(step: 102) < 0, "a positive word turns the way a mine's does")
        #expect(swing(step: -102) > 0)
    }

    /// A combat kill of an alien throws the chunks of `0x4216d0` at every gore level the aliens get the full effect at (3, and the shipped 2; `0x421dbe`), and only level 1 turns the kill into the fountain (`0x421c50`).
    @Test func anAliensKillThrowsItsChunksAtGoreLevelTwoToo() throws {
        let objects = try GameData(root: GameData.defaultRoot).loadObjectLibrary(worldSet: "A00")
        func types(gore: Int) -> String {
            let stage = FigureStage(actors: [:], objects: objects)
            stage.goreLevel = gore
            stage.spawnEffects(atCell: GridPoint(3, 3), killed: true, now: 0, weapon: 2)
            return stage.debugBlobTypes
        }
        #expect(types(gore: 2).contains("type 18 "), "the chunks, spinning under gravity")
        #expect(types(gore: 3).contains("type 18 "))
        #expect(!types(gore: 1).contains("type 18 ") && types(gore: 1).contains("type 59 "), "level 1: the fountain only")
    }

    /// The kill dispatcher's kind follows the weapon (`0x40cc49` sets 0 and a few cases change it): the chainsaw and bayonets (3) make the small kill, the plasma, destroyers, explosives and spores (1) the spray alone, the flame's second mode (2)
    /// the fire death's smoke, every other weapon (0) the spray and the chunks.
    @Test func theKillsEffectDependsOnTheWeaponsKind() throws {
        let objects = try GameData(root: GameData.defaultRoot).loadObjectLibrary(worldSet: "A00")
        func types(weapon: Int) -> String {
            let stage = FigureStage(actors: [:], objects: objects)
            stage.goreLevel = 3
            stage.spawnEffects(atCell: GridPoint(3, 3), killed: true, now: 0, weapon: weapon)
            return stage.debugBlobTypes
        }
        #expect(types(weapon: 2).contains("type 18 ") && !types(weapon: 2).contains("type 43 "), "a rifle: the spray and the chunks")
        #expect(types(weapon: 10).contains("type 18 "), "a laser too (kind 0)")
        #expect(types(weapon: 9).contains("type 17 ") && !types(weapon: 9).contains("type 18 ") && !types(weapon: 9).contains("type 43 "), "plasma: the spray alone")
        #expect(types(weapon: 15).contains("type 43 ") && !types(weapon: 15).contains("type 18 "), "the chainsaw: the small kill")
        #expect(types(weapon: 40).contains("type 60 ") && !types(weapon: 40).contains("type 17 "), "the flame: the fire death's smoke")
    }

    /// The unorganic species 2 have a result of their own (`0x40c6c6`, `0x40c73a`): a hit makes nothing whatever the weapon, a kill only a case's ten pieces (`0x4298d0`; the barrel's fire is `playBlast`'s); the Bea'Coo (special 16) dies in orange puffs
    /// alone (`0x423ad0`), with no blood.
    @Test func unorganicUnitsAndTheBeaCooHaveTheirOwnResults() throws {
        let objects = try GameData(root: GameData.defaultRoot).loadObjectLibrary(worldSet: "A00")
        func types(species: Int, special: Int, killed: Bool, weapon: Int) -> String {
            let stage = FigureStage(actors: [:], objects: objects)
            stage.goreLevel = 3
            stage.traits = [1: (large: false, species: species, height: 1600)]
            stage.specials = [1: special]
            stage.spawnEffects(atCell: GridPoint(3, 3), unit: 1, killed: killed, now: 0, weapon: weapon)
            return stage.debugBlobTypes
        }
        for weapon in [2, 15, 40] { #expect(types(species: 2, special: 12, killed: false, weapon: weapon).isEmpty, "a barrel hit by weapon \(weapon): nothing") }
        #expect(types(species: 2, special: 12, killed: true, weapon: 2).isEmpty, "a barrel's kill is `playBlast`'s")
        #expect(types(species: 2, special: 13, killed: true, weapon: 2).contains("type 5 "), "a case throws its pieces")
        let bea = types(species: 1, special: 16, killed: true, weapon: 2)
        #expect(bea.contains("type 10 ") && !bea.contains("type 17 ") && !bea.contains("type 18 "), "the Bea'Coo: puffs, no blood")
    }

    /// `ENG3DFX.DLL`'s `MT_text_alpha_minus` (type word 32): the hole decal `L110EX00.3DI` is one such quad, and its vertices carry mode 8 (drawn last, multiplied into what lies behind).
    @Test func theHoleDecalIsDrawnAsASubtractedPolygon() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let model = try data.loadObjectLibrary(worldSet: "E00").prototype(named: "L110EX00.3DI")
        #expect(model.polygons.map(\.kind) == [32])
        let holes = Battlefield.holeMesh([GridPoint(2, 3)], objects: try data.loadObjectLibrary(worldSet: "E00"))
        #expect(holes.vertices.count == 4 && holes.vertices.allSatisfy { $0.clampsEdges == 8 })
    }

    @Test func aFootBridge2DropsTheModelNearItsFirstCodeCells() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let map = try data.loadLevelMap("Missions/_C_163.lev")
        let script = try data.loadMissionScript(forMap: "Missions/_C_163.lev")
        var checked = 0
        for command in script.allActions where command.name == "FootBridge2" {
            let code = command.number(at: 0) ?? -1
            let cells = map.cells.indices.filter { Int(map.cells[$0].actionPoints) == code }.map { GridPoint($0 % map.width, $0 / map.width) }
            guard let prop = map.footBridge2Prop(code: code) else { #expect(code == 139, "only the last code has no model near its cells"); continue }
            #expect(cells.prefix(2).contains(prop.cell), "code \(code): the model on one of the first two cells \(cells.prefix(2)), not \(prop.cell)")
            checked += 1
        }
        #expect(checked == 30)
        let props = script.footBridge2Props(in: map)
        let objects = try data.loadObjectLibrary(worldSet: map.worldSet)
        #expect(Battlefield.modelled(props, map: map, objects: objects).count == props.count)
    }

    /// In play the fall of a `FootBridge2` is keyed by the cell of the model it drops, which is what `Battlefield.bridgeMesh` finds the model by; the first four codes fall on the third turn.
    @Test func aFootBridge2FallNamesTheCellOfItsModel() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let map = try data.loadLevelMap("Missions/_C_163.lev")
        let script = try data.loadMissionScript(forMap: "Missions/_C_163.lev")
        var game = GameState(map: map, rules: try data.loadRules(), script: script)
        try game.startMission()
        var centres: [GridPoint] = []
        for _ in 0..<4 where game.phase == .playing {
            let mark = game.happenings.count
            try game.endTurn()
            for case .bridgeFall(let centre, _, _) in game.happenings[mark...] { centres.append(centre) }
        }
        let models = Set(script.footBridge2Props(in: map).map(\.cell))
        #expect(!centres.isEmpty && centres.allSatisfy { models.contains($0) }, "falls on \(centres), models on \(models.sorted { ($0.y, $0.x) < ($1.y, $1.x) }.prefix(8))")
    }

    /// The user's screenshots: the docks of `_C_105` look like the platforms (hazard rings, pads), not black. All 24 polygons of `L002EB00` carry the colour word 0x0800 (R = 1 of 31), which the tint rule would draw black.
    @Test func aModelWhoseEveryPolygonIsNearlyBlackIsDrawnUntinted() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let map = try data.loadLevelMap("Missions/_C_105.lev")
        let objects = try data.loadObjectLibrary(worldSet: map.worldSet)
        let dock = try objects.prototype(named: "L002EB00.3DI")
        #expect(dock.polygons.allSatisfy { $0.color == 0x0800 })
        var mesh = RenderMesh()
        mesh.append(dock, mapping: { SIMD3(Float($0.x), Float($0.z), Float($0.y)) })
        #expect(mesh.vertices.allSatisfy { $0.color.max() > 0.4 }, "mid grey, as the platform's")
    }

    /// The deployment terminal of `_C_105` (a `L029EB00`, like the docks' two) is buried under 17 copies of the taller `L028EB00` at the same spot; the user says the real game shows the low one.
    @Test func aStackOfTenIdenticalPropsBesideAnotherModelIsNotDrawn() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let map = try data.loadLevelMap("Missions/_C_105.lev")
        let stacked = Battlefield.stackedProps(map)
        #expect(stacked == [28 << 40 ^ 51200 << 20 ^ 16000])
        let crates = try data.loadLevelMap("Missions/_C_144.lev")
        #expect(Battlefield.stackedProps(crates).isEmpty, "a stack of ammunition boxes alone stays (and those are drawn as boxes)")
    }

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
            #expect(built.statistics.sceneryPlaced + built.statistics.sceneryTooLarge + built.statistics.sceneryMissing + built.statistics.sceneryAsHeights + built.statistics.supplyBoxes == objects, "\(path)")
            #expect(built.statistics.unitsAsPillars + built.statistics.unitsWithModels == map.units.count, "\(path)")
        }
    }
}
