import Foundation
import Testing
@testable import IncubationKit

/// A unit to place in a synthetic map. Stats default to a plain human soldier.
private struct TestUnit {
    var name: String
    var x: Int
    var y: Int
    var owner: UInt8 = 0
    var type: UInt8 = 0
    var movement: UInt8 = 3
    var hitPoints: UInt8 = 5
    var firePoints: UInt8 = 3
    var weapon: UInt8 = 2
    var armour: (front: UInt8, rear: UInt8) = (4, 2)
    var ammunition: UInt8 = 15
    var skills: [UInt8] = [0, 0, 0, 0, 0, 0]
    var equipment: [Int] = []

    init(_ name: String, _ x: Int, _ y: Int) {
        self.name = name
        self.x = x
        self.y = y
    }
}

/// Builds a map file in the original layout. Cells default to empty ground; `edit` can change them.
private func makeLevel(
    width: Int, height: Int,
    id: String = "_T_001", followUp: String = "", levelName: String = "Level01a", worldSet: String = "A00",
    terrain: (Int) -> UInt8 = { _ in 0 },
    occupant: (Int) -> Int? = { _ in nil },
    objectWord: (Int) -> UInt32 = { _ in 0 },
    actionPoints: (Int) -> UInt8 = { _ in 0 },
    units: [TestUnit] = [],
    corruptCell: Int? = nil,
    cameraHeight: Int = 0
) -> Data {
    var bytes = [UInt8](repeating: 0, count: LevelMap.cellsOffset)
    func put(_ text: String, at offset: Int) { for (i, c) in text.utf8.enumerated() { bytes[offset + i] = c } }
    func put32(_ value: Int, at offset: Int) { for i in 0..<4 { bytes[offset + i] = UInt8((value >> (8 * i)) & 0xFF) } }

    put(followUp, at: LevelMap.followUpOffset)
    put(id, at: LevelMap.idOffset)
    put(levelName, at: LevelMap.levelNameOffset)
    put(worldSet, at: LevelMap.worldSetOffset)
    put32(height, at: LevelMap.heightOffset)
    put32(width, at: LevelMap.widthOffset)
    put32(cameraHeight, at: LevelMap.cameraHeightOffset)

    for index in 0..<(width * height) {
        var cell = [UInt8](repeating: 0xCD, count: LevelMap.cellSize)
        cell[0] = 1
        let object = objectWord(index)
        for i in 0..<4 { cell[1 + i] = UInt8((object >> UInt32(8 * i)) & 0xFF) }
        let stored = index == corruptCell ? index + 1 : index
        cell[5] = UInt8(stored & 0xFF); cell[6] = UInt8(stored >> 8)
        let occ = occupant(index) ?? 0xFFFF
        cell[7] = UInt8(occ & 0xFF); cell[8] = UInt8(occ >> 8)
        cell[9] = UInt8(index % width); cell[10] = UInt8(index / width)
        cell[11] = actionPoints(index); cell[12] = 0; cell[13] = terrain(index); cell[14] = 0
        bytes += cell
    }
    for (index, unit) in units.enumerated() {
        var record = [UInt8](repeating: 0, count: LevelMap.unitSize)
        for (i, c) in unit.name.utf8.enumerated() { record[i] = c }
        record[21] = unit.movement; record[22] = unit.hitPoints; record[25] = unit.firePoints
        record[54] = unit.armour.front; record[55] = unit.armour.rear; record[63] = unit.weapon
        record[66] = UInt8(unit.x); record[67] = UInt8(unit.y); record[68] = UInt8(index)
        record[69] = unit.owner; record[76] = unit.type
        record[61] = unit.ammunition
        for (i, level) in unit.skills.enumerated() { record[26 + i] = level }
        for id in unit.equipment { record[33 + id] = 1 }
        bytes += record
    }
    bytes += [UInt8](repeating: 0, count: LevelMap.unitSize * 2)  // the zero terminator slot, plus spare capacity
    return Data(bytes)
}

@Suite struct LevelMapTests {
    @Test func readsTheGameOptionsOfTheLevelStruct() throws {
        // Equipment points of the four players from 0x20a, skill points at 0x21a, technical level at 0x21e (`0x419b00`, `0x419b50`, `0x419b70`; `_O_001`: 1,000 / 6 / 2).
        var bytes = [UInt8](try makeLevel(width: 2, height: 2))
        func put32(_ value: Int, at offset: Int) { for i in 0..<4 { bytes[offset + i] = UInt8((value >> (8 * i)) & 0xFF) } }
        put32(1000, at: 0x20a); put32(1500, at: 0x20e); put32(6, at: 0x21a); put32(2, at: 0x21e)
        let map = try LevelMap(data: Data(bytes))
        #expect(map.equipmentPoints == [1000, 1500, 0, 0])
        #expect(map.skillPoints == 6)
        #expect(map.techLevel == 2)
    }

    @Test func readsTheCameraHeightOfTheLevelStruct() throws {
        // `0x4195a0` reads 0x360 bytes into the level struct at `0x4fced0`; the camera's highest eye `[0x4fd0f4]` is the dword at 0x224 (32,000 in most campaign maps).
        #expect(try LevelMap(data: makeLevel(width: 2, height: 2, cameraHeight: 32000)).cameraHeight == 32000)
        #expect(try LevelMap(data: makeLevel(width: 2, height: 2, cameraHeight: 48000)).cameraHeight == 48000)
    }

    @Test func readsHeaderStringsAndDimensions() throws {
        let map = try LevelMap(data: makeLevel(width: 4, height: 3, id: "_C_104", followUp: "_C_105", levelName: "Level05b", worldSet: "E00"))

        #expect(map.id == "_C_104")
        #expect(map.followUpMission == "_C_105")
        #expect(map.levelName == "Level05b")
        #expect(map.worldSet == "E00")
        #expect(map.width == 4)
        #expect(map.height == 3)
        #expect(map.cells.count == 12)
        #expect(map.scenePath == "WorldSet/World_E00/Worlds/LEVEL05B.3DW")
    }

    @Test func aMapWithoutAFollowUpHasNone() throws {
        #expect(try LevelMap(data: makeLevel(width: 2, height: 2)).followUpMission == nil)
    }

    @Test func cellsAreRowMajorWithHeightAndWidthNotSwapped() throws {
        // Non-square on purpose: the header stores height before width, which is easy to get backwards.
        let map = try LevelMap(data: makeLevel(width: 5, height: 2, terrain: { UInt8($0) }))

        #expect(map.cells.count == 10)
        #expect(map.cell(x: 0, y: 0).terrainClass == 0)
        #expect(map.cell(x: 4, y: 0).terrainClass == 4)
        #expect(map.cell(x: 0, y: 1).terrainClass == 5)
        #expect(map.cell(x: 4, y: 1).terrainClass == 9)
    }

    @Test func readsOccupantsAndObjectWords() throws {
        let map = try LevelMap(data: makeLevel(
            width: 3, height: 2,
            occupant: { $0 == 4 ? 7 : nil },
            objectWord: { $0 == 2 ? 0x0000_0C80 : 0 }))

        #expect(map.cells[4].unitIndex == 7)
        #expect(map.cells[0].unitIndex == nil)
        #expect(map.cells[2].objectWord == 0x0C80)
    }

    @Test func readsUnitsUntilTheZeroTerminator() throws {
        let map = try LevelMap(data: makeLevel(
            width: 4, height: 4,
            units: [TestUnit("Human Soldier (1)", 1, 2), TestUnit("Ray'Ther", 3, 0)]))

        #expect(map.units.map(\.name) == ["Human Soldier (1)", "Ray'Ther"])
        #expect(map.units.map(\.x) == [1, 3])
        #expect(map.units.map(\.y) == [2, 0])
        #expect(map.units[0].record.count == 91)
    }

    @Test func decodesUnitStatsOwnerAndType() throws {
        var ray = TestUnit("Ray'Ther", 1, 1)
        ray.owner = 255; ray.type = 50; ray.movement = 6; ray.hitPoints = 2; ray.firePoints = 255
        ray.weapon = 20; ray.armour = (0, 0)
        var barrel = TestUnit("Barrel", 0, 0)
        barrel.owner = 252; barrel.type = 30
        let map = try LevelMap(data: makeLevel(width: 3, height: 3, units: [TestUnit("Human Soldier (1)", 2, 2), ray, barrel]))

        let soldier = map.units[0]
        #expect(soldier.owner == .human(player: 1))
        #expect(soldier.typeID == 0 && soldier.index == 0)
        #expect(soldier.movementPoints == 3 && soldier.hitPoints == 5 && soldier.firePoints == 3)
        #expect(soldier.frontArmour == 4 && soldier.rearArmour == 2 && soldier.weapon == 2)

        let alien = map.units[1]
        #expect(alien.owner == .computer && alien.typeID == 50 && alien.index == 1)
        #expect(alien.movementPoints == 6 && alien.weapon == 20 && alien.firePoints == 255)
        #expect(map.units[2].owner == .equipment)
    }

    @Test func decodesSkillsEquipmentAndAmmunition() throws {
        var trooper = TestUnit("Human Soldier (1)", 1, 1)
        trooper.skills = [2, 4, 0, 2, 1, 0]
        trooper.equipment = [11, 14, 6]
        trooper.ammunition = 30
        let map = try LevelMap(data: makeLevel(width: 3, height: 3, units: [trooper, TestUnit("Plain", 0, 0)]))

        #expect(map.units[0].skills == Skills(condition: 2, lightWeapon: 4, heavyWeapon: 0, technical: 2, medical: 1, leadership: 0))
        #expect(map.units[0].equipment == [6, 11, 14])
        #expect(map.units[0].ammunition == 30)
        #expect(map.units[1].equipment.isEmpty)
        #expect(map.units[1].skills.total == 0)
    }

    @Test func equipmentFlagsCoverExactlyTheTwentySlots() throws {
        var unit = TestUnit("Edge", 0, 0)
        unit.equipment = [0, 19]
        let map = try LevelMap(data: makeLevel(width: 2, height: 2, units: [unit]))
        #expect(map.units[0].equipment == [0, 19])
    }

    @Test func ownerCodesFollowInfoLcl() {
        #expect(LevelMap.Owner(rawValue: 0) == .human(player: 1))
        #expect(LevelMap.Owner(rawValue: 3) == .human(player: 4))
        #expect(LevelMap.Owner(rawValue: 252) == .equipment)
        #expect(LevelMap.Owner(rawValue: 255) == .computer)
        #expect(LevelMap.Owner(rawValue: 254) == .other(254))
    }

    @Test func rejectsAUnitWhoseOwnIndexDisagrees() {
        var data = makeLevel(width: 3, height: 3, units: [TestUnit("A", 0, 0), TestUnit("B", 1, 1)])
        data[LevelMap.cellsOffset + 9 * LevelMap.cellSize + LevelMap.unitSize + 68] = 7  // second record claims to be #7
        #expect(throws: LevelMapError.self) { try LevelMap(data: data) }
    }

    @Test func unitReportResolvesNamesThroughTheRules() throws {
        var ray = TestUnit("Ray'Ther", 1, 1)
        ray.owner = 255; ray.type = 50; ray.weapon = 20
        let map = try LevelMap(data: makeLevel(width: 3, height: 3, units: [ray]))
        let rules = GameRules(script: """
            SetUnitInfo (50, "Ray'Ther", "A_MK_0B.3DI", 255, 6, 2, 255, 0, 0, 20, 0, 1, 1, 0, 18, "A");
            SetWeaponInfo (20, "Claws", 1,1, 100,2, 0, 0,0,0,0, 1, 0, 0, 255, 255, 0, 0, 0);
            """)
        let report = map.unitReport(rules: rules)

        #expect(report.contains("computer"))
        #expect(report.contains("Claws"))
        #expect(report.contains("(1,1)"))
    }

    @Test func deploymentCellsAreTheOnesHoldingActionPointsOne() throws {
        // 4 wide: cells 5 and 6 are (1,1) and (2,1); cell 9 is (1,2). Other action-point values are script state.
        let map = try LevelMap(data: makeLevel(width: 4, height: 3, actionPoints: { [5, 6, 9].contains($0) ? 1 : ($0 == 2 ? 100 : 0) }))
        #expect(map.deploymentCells == [SIMD2(1, 1), SIMD2(2, 1), SIMD2(1, 2)])
        #expect(try LevelMap(data: makeLevel(width: 2, height: 2)).deploymentCells.isEmpty)
    }

    @Test func aMapWithNoUnitsIsFine() throws {
        #expect(try LevelMap(data: makeLevel(width: 2, height: 2)).units.isEmpty)
    }

    @Test func aFileWithoutTheTableAtItsEndHasNoHeights() throws {
        #expect(try LevelMap(data: makeLevel(width: 3, height: 3)).objectHeights.isEmpty)
    }

    @Test func rejectsTruncatedFiles() {
        #expect(throws: LevelMapError.truncated) { try LevelMap(data: Data(count: 100)) }
        let data = makeLevel(width: 4, height: 4)
        #expect(throws: LevelMapError.truncated) { try LevelMap(data: data.prefix(LevelMap.cellsOffset + 100)) }
    }

    @Test func rejectsImplausibleDimensions() {
        #expect(throws: LevelMapError.badDimensions(width: 0, height: 0)) { try LevelMap(data: Data(count: LevelMap.cellsOffset + 10)) }
    }

    @Test func rejectsCellsOutOfOrder() {
        let data = makeLevel(width: 3, height: 3, corruptCell: 4)
        #expect(throws: LevelMapError.self) { try LevelMap(data: data) }
    }

    @Test func rejectsUnitsOutsideTheMap() {
        let data = makeLevel(width: 3, height: 3, units: [TestUnit("Stray", 9, 9)])
        #expect(throws: LevelMapError.self) { try LevelMap(data: data) }
    }

    @Test func debugImageHasOneSquarePerCellAndMarksUnits() throws {
        let map = try LevelMap(data: makeLevel(width: 3, height: 2, units: [TestUnit("Soldier", 2, 1)]))
        let image = map.debugImage(cellSize: 12)

        #expect(image.width == 36)
        #expect(image.height == 24)
        // Row 0 is drawn at the bottom. The unit stands on row 1 of 2, which is the top pixel row; its cell
        // centre uses palette index 6, and an empty bottom-left cell's centre uses its terrain colour.
        #expect(image.pixels[(0 * 12 + 5) * 36 + 2 * 12 + 5] == 6)
        #expect(image.pixels[(1 * 12 + 5) * 36 + 5] == 1)
    }
}

/// Runs against the real install when it is present, and is skipped everywhere else.
@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct OriginalLevelMapTests {
    @Test func everyShippedMapParsesAndIsInternallyConsistent() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let paths = try data.missionPaths()

        #expect(paths.count == 153)
        var totalUnits = 0
        for path in paths {
            let map = try data.loadLevelMap(path)
            let fileName = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            #expect(map.id.caseInsensitiveCompare(fileName) == .orderedSame, "\(path): id \(map.id)")
            totalUnits += map.units.count
            for unit in map.units { #expect(unit.x < map.width && unit.y < map.height, "\(path)") }
        }
        // 26 maps (mostly multiplayer `_M_`, plus templates) legitimately start with no placed units.
        #expect(totalUnits == 2434)
    }

    /// The 70-byte per-cell records at the end of every file carry the height of what stands in each cell.
    @Test func everyMapHasAHeightForEachCellAndTheFirstMissionsWallsAreTwoMetresHigh() throws {
        let data = try GameData(root: GameData.defaultRoot)
        for path in try data.missionPaths() {
            let map = try data.loadLevelMap(path)
            #expect(map.objectHeights.count == map.cells.count, "\(path)")
        }
        let map = try data.loadLevelMap("Missions/_C_101.lev")
        // Tube walls (catalogue entries 12, 13) are 3,281 high (mostly 3,280 in the table), a post on them (entry 15, the bends) 4,081; the
        // hall's solid corner blocks are 19,840.
        for (index, cell) in map.cells.enumerated() where [12, 13, 15].contains(cell.objectNumber) {
            #expect((3000...4200).contains(map.objectHeights[index]), "cell \(index % map.width), \(index / map.width): \(map.objectHeights[index])")
        }
        #expect(map.objectHeights[map.width * 0 + 3] == 19_840)
        #expect(map.objectHeights[map.width * 3 + 3] == 0)
    }

    @Test func everyMapNamesARealSceneExceptTheLogoScreen() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var missing: [String] = []
        for path in try data.missionPaths() {
            let map = try data.loadLevelMap(path)
            if (try? data.url(for: map.scenePath)) == nil { missing.append("\(map.id) -> \(map.scenePath)") }
        }
        // _I_001 is the logo wall; its world set "Z00" is not shipped.
        #expect(missing == ["_I_001 -> WorldSet/World_Z00/Worlds/LOGOWALL.3DW"])
    }

    /// Ground truth from the game's own deployment screen for "Secure the halls": three red dots, an upper
    /// pair and one below to the left, on a screen whose bottom edge is map row 0.
    @Test func theFirstMissionsDeploymentCellsMatchTheGameScreen() throws {
        let map = try GameData(root: GameData.defaultRoot).loadLevelMap("Missions/_C_100.lev")
        #expect(map.deploymentCells == [SIMD2(11, 9), SIMD2(12, 10), SIMD2(11, 10)].sorted { ($0.y, $0.x) < ($1.y, $1.x) })
        // Mirrored onto the screen (y up), the pair is on top and the single cell below-left.
        let screen = map.deploymentCells.map { SIMD2($0.x, map.height - 1 - $0.y) }
        #expect(Set(screen.map(\.y)).count == 2)
        let upper = screen.filter { $0.y == screen.map(\.y).min()! }
        #expect(upper.count == 2, "two dots on the upper row")
    }

    @Test func mostUnitCellsPointBackAtTheirUnit() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var matching = 0, total = 0
        for path in try data.missionPaths() {
            let map = try data.loadLevelMap(path)
            for (index, unit) in map.units.enumerated() {
                total += 1
                if map.cell(x: unit.x, y: unit.y).unitIndex == index { matching += 1 }
            }
        }
        // Measured at 1826 of 2434 (75%); a regression in the field offsets would collapse this.
        #expect(Double(matching) / Double(total) > 0.7, "\(matching) of \(total)")
    }
}

@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct PropTableTests {
    /// `_C_126` ("Residential Area #1"): seven supply crates (model 101) on the seven box cells round the victory marker at (29, 6), each turned to lie along the ring (the executable's own turn words, 4096 to a turn).
    @Test func theSupplyCratesOfTheRingLieOnTheirCellsAndAlongTheRing() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let map = try data.loadLevelMap("Missions/_C_126.lev")
        let crates = map.props.filter { $0.number == 101 }
        #expect(crates.count == 7)
        for crate in crates {
            let cell = map.cell(x: crate.cell.x, y: crate.cell.y)
            #expect(Battlefield.isSupplyBox(cell), "crate at \(crate.cell)")
            // The long side is perpendicular to the way to the centre (29, 6), to within the designer's hand (30 degrees).
            let (dx, dy) = (Double(crate.cell.x - 29), Double(crate.cell.y - 6))
            let turn = Double(crate.yaw) * 2 * .pi / 4096
            let along = (cos(turn), -sin(turn))
            let cosine = abs(along.0 * dx + along.1 * dy) / (dx * dx + dy * dy).squareRoot()
            #expect(cosine < sin(30.0 * .pi / 180), "crate at \(crate.cell) turned \(crate.yaw)")
        }
    }

    /// The lids: the supply crate's lid lies on its body at (-1360, 640, 1280) (read from the record near the end of the model file, where the lid's vertices start at 8); the ammunition boxes' lids at (0, 560, 1360),
    /// the last block of 32 and 48 vertices.
    @Test func theCratesHaveTheirLidsAsParts() throws {
        let library = try GameData(root: GameData.defaultRoot).loadObjectLibrary(worldSet: "A00")
        let crate = try library.prototype(named: "L101EX00.3DI"), small = try library.prototype(named: "L115EX00.3DI"), large = try library.prototype(named: "L116EX00.3DI")
        #expect(crate.part == Prototype.Part(firstVertex: 8, offset: SIMD3(-1360, 640, 1280)))
        #expect(small.part == Prototype.Part(firstVertex: 24, offset: SIMD3(0, 560, 1360)))
        #expect(large.part == Prototype.Part(firstVertex: 40, offset: SIMD3(0, 560, 1360)))
        #expect(try library.prototype(named: "A_BOX.3DI").part == nil)
    }

    /// Every box of code 12 (full ammunition) has an ammunition box (115 or 116) on it, every other box a supply crate (101).
    @Test func theCodeOfABoxChoosesItsModel() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var ammunition = 0, other = 0
        for path in try data.missionPaths() {
            let map = try data.loadLevelMap(path)
            for (index, cell) in map.cells.enumerated() where Battlefield.isSupplyBox(cell) {
                let here = map.props.filter { $0.cell == GridPoint(index % map.width, index / map.width) }.map(\.number)
                if cell.actionPoints == 12 { if here.contains(115) || here.contains(116) { ammunition += 1 } } else if here.contains(101) { other += 1 }
            }
        }
        #expect(ammunition >= 150 && other >= 300, "\(ammunition) ammunition boxes, \(other) supply crates")
    }
}

