import Foundation
import Testing
@testable import IncubationKit

private let rules = GameRules(script: """
    SetCtrlMapInfo (0, 0, 0, 0, "Undefined");
    SetCtrlMapInfo (1, 1, 0, 0, "Free Place");
    SetCtrlMapInfo (2, 2, 255, 255, "Wall");
    SetCtrlMapInfo (3, 3, 255, 0, "Hole");
    SetWeaponInfo ( 0, "Light Combat Gun", 1,10, 90, 2, 1, 0,0,0,0, 1, 1, 0, 7, 2, 10, 0, 0);
    SetWeaponInfo (40, "Flame Thrower", 2, 4, 100, 10, 0, 0,3,0,0, 1, 3, 2, 5, 255, 30, 0, 0);
    SetWeaponInfo (36, "ParaBomb", 1,1, 100, 100, 1, 0,0,0,0, 1, 2, 0, 255, 0, 0, 0, 0);
    SetWeaponInfo (20, "Claws", 1,1, 100,2, 0, 0,0,0,0, 1, 0, 0, 255, 255,0, 0, 0);
    SetUnitInfo (0, "Human Soldier (1)", "A.3DI", 0, 3, 5, 3, 255, 255, 0, 0, 0, 10, 0, 18, "#");
    SetUnitInfo (30, "Barrel", "A_BARAL1.3DI", 252, 0, 1, 255, 0, 0, 0, 12, 2, 0, 0, 20, "#");
    SetUnitInfo (32, "Case", "A_BOX.3DI", 252, 0, 1, 255, 0, 0, 0, 13, 2, 0, 0, 20, "#");
    SetUnitInfo (35, "Concrete Block", "L084EE00.3DI", 252, 0, 1, 255, 0, 0, 0, 0, 2, 0, 0, 20, "#");
    SetUnitInfo (61, "Norc'Yn", "A.3DI", 255, 0, 255, 255, 0, 0, 0, 0, 1, 1, 0, 18, "A");
    SetUnitInfo (50, "Ray'Ther", "A.3DI", 255, 6, 2, 255, 0, 0, 20, 0, 1, 1, 0, 18, "A");
    SetUnitInfo (58, "Tr'Yn", "A.3DI", 255, 10, 200, 255, 0, 0, 20, 0, 1, 7, 1, 60, "I");
    """)

private func scenery(_ type: Int, x: Int, y: Int) -> LevelMap.Unit {
    LevelMap.Unit(name: type == 30 ? "Barrel" : "Case", index: 0, typeID: type, owner: .equipment, x: x, y: y, movementPoints: 0, hitPoints: 1, firePoints: 255,
                  frontArmour: 0, rearArmour: 0, weapon: 0, ammunition: 0, skills: Skills(), equipment: [], record: [])
}

private func alien(x: Int, y: Int) -> LevelMap.Unit {
    LevelMap.Unit(name: "Ray'Ther", index: 0, typeID: 50, owner: .computer, x: x, y: y, movementPoints: 6, hitPoints: 2, firePoints: 255,
                  frontArmour: 0, rearArmour: 0, weapon: 20, ammunition: 255, skills: Skills(), equipment: [], record: [])
}

private func field(units: [LevelMap.Unit], classes: [Int: Int] = [:]) -> LevelMap {
    let cells = (0..<(12 * 3)).map { index in
        LevelMap.Cell(terrainClass: UInt8(classes[index] ?? 1), unitIndex: nil, objectWord: 0, actionPoints: index / 12 == 0 && index % 12 < 1 ? 1 : 0)
    }
    return LevelMap(id: "_T_001", levelName: "Level01a", worldSet: "A00", width: 12, height: 3, cells: cells, units: units)
}

@Suite struct BarrelTests {
    /// The attack map (`0x42ff30`) leaves unit type 35 (`0x4301ee`) and the Norc'Yn's body, type 61 (`0x4301e6`), out: no reticle on a concrete block or the body and no shot at them; a barrel in the same place is a target.
    @Test func aConcreteBlockAndTheNorcYnsBodyAreNoTarget() throws {
        for (type, offered) in [(30, true), (35, false), (61, false)] {
            var game = GameState(map: field(units: [scenery(type, x: 6, y: 1), alien(x: 11, y: 0)]), rules: rules, squad: [0])
            try game.place(game.squad[0].id, at: GridPoint(0, 0))
            try game.startMission()
            let thing = game.units.firstIndex { $0.typeID == type }!, soldier = game.squad[0].id
            game.units[soldier].position = GridPoint(3, 1)
            game.units[soldier].actionPoints = 3
            #expect((game.attackPreview(attacker: soldier, target: thing) != nil) == offered, "type \(type)")
        }
    }

    @Test func aBarrelShotAtExplodesAndHurtsWhatStandsNextToIt() throws {
        // The barrel at x = 6, an alien next to it at x = 7, the soldier at x = 3 (the barrel is the unit with the lowest index of its owner).
        var game = GameState(map: field(units: [scenery(30, x: 6, y: 1), alien(x: 7, y: 1)]), rules: rules, squad: [0])
        try game.place(game.squad[0].id, at: GridPoint(0, 0))
        try game.startMission()
        let barrel = game.units.firstIndex { $0.typeID == 30 }!, ray = game.units.firstIndex { $0.typeID == 50 }!, soldier = game.squad[0].id
        game.units[soldier].position = GridPoint(3, 1)
        game.units[soldier].actionPoints = 3
        var generator = SystemRandomNumberGenerator()
        var shots = 0
        while game.units[barrel].isAlive, shots < 7 {
            if game.units[soldier].actionPoints < 2 { game.units[soldier].actionPoints = 3 }
            _ = try? game.attack(soldier, target: barrel, using: &generator)
            shots += 1
        }
        try #require(!game.units[barrel].isAlive, "the barrel dies of the first hit")
        #expect(!game.units[ray].isAlive, "an explosion of 3...6 kills the two-hit-point alien beside it")
        #expect(game.eventLog.contains("Barrel explodes"))
        // The picture gets the barrel's flight and explosion and a kill for each unit beside it (`0x429700`, `0x429a80`; the alien stayed in place until the turn's end without them).
        #expect(game.happenings.contains { if case .exploded(_, let cell, let model) = $0 { cell == GridPoint(6, 1) && model == "A_BARAL1.3DI" } else { false } })
        #expect(game.happenings.contains { if case .hurt(let unit, let killed, _) = $0 { unit == ray && killed } else { false } })
    }

    @Test func theBarrelGoesUpAfterTheShotThatKilledItIsSeen() throws {
        var game = GameState(map: field(units: [scenery(30, x: 6, y: 1), alien(x: 7, y: 1)]), rules: rules, squad: [0])
        try game.place(game.squad[0].id, at: GridPoint(0, 0))
        try game.startMission()
        let barrel = game.units.firstIndex { $0.typeID == 30 }!, soldier = game.squad[0].id
        game.units[soldier].position = GridPoint(3, 1)
        game.units[soldier].actionPoints = 20
        game.units[barrel].hitPoints = 1
        var generator = SystemRandomNumberGenerator()
        var shots = 0
        while game.units[barrel].isAlive, shots < 20 { _ = try? game.attack(soldier, target: barrel, using: &generator); shots += 1 }
        try #require(!game.units[barrel].isAlive)
        let shot = try #require(game.happenings.lastIndex { if case .shot(_, let target, _, true, _, _, _, _) = $0 { target == barrel } else { false } })
        let blast = try #require(game.happenings.firstIndex { if case .exploded = $0 { true } else { false } })
        #expect(shot < blast, "the gun is seen to fire before the barrel's flight and fire")
    }

    @Test func barrelsSetOffTheirNeighboursAndACaseJustBreaks() throws {
        var game = GameState(map: field(units: [scenery(30, x: 6, y: 1), scenery(30, x: 7, y: 1), scenery(32, x: 8, y: 1), scenery(30, x: 10, y: 1)]), rules: rules, squad: [0])
        try game.place(game.squad[0].id, at: GridPoint(0, 0))
        try game.startMission()
        let first = game.units.firstIndex { $0.position == GridPoint(6, 1) }!
        var generator = SystemRandomNumberGenerator()
        game.units[first].hitPoints = 0
        game.detonate(first, using: &generator)
        #expect(game.units.filter { $0.typeID == 30 && $0.position == GridPoint(7, 1) }.allSatisfy { !$0.isAlive }, "the next barrel goes off too")
        #expect(game.units.filter { $0.typeID == 32 }.allSatisfy { !$0.isAlive }, "the case beside it breaks, and it does not explode")
        #expect(game.units.filter { $0.position == GridPoint(10, 1) }.allSatisfy { $0.isAlive }, "a barrel two cells further on is out of reach")
        #expect(game.eventLog.filter { $0 == "Barrel explodes" }.count == 2)
    }
}

@Suite struct BlastTests {
    /// The eight marks of a barrel's blast are written past the area code's filter (`0x42f7d0`): a large unit beside the barrel is rolled once for every marked cell it covers. Its middle cell is never one of them.
    @Test func aBarrelStrikesALargeUnitOncePerCoveredCell() throws {
        var large = alien(x: 8, y: 1)
        large = LevelMap.Unit(name: "Tr'Yn", index: 0, typeID: 58, owner: .computer, x: 8, y: 1, movementPoints: 10, hitPoints: 200, firePoints: 255,
                              frontArmour: 0, rearArmour: 0, weapon: large.weapon, ammunition: 255, skills: Skills(), equipment: [], record: [])
        var game = GameState(map: field(units: [scenery(30, x: 6, y: 1), large]), rules: rules, squad: [0])
        try game.place(game.squad[0].id, at: GridPoint(0, 0))
        try game.startMission()
        let barrel = game.units.firstIndex { $0.typeID == 30 }!, victim = game.units.firstIndex { $0.typeID == 58 }!
        var generator = SystemRandomNumberGenerator()
        game.units[barrel].hitPoints = 0
        game.detonate(barrel, using: &generator)
        // Raw damage 30 is 15 + [0, 29] a roll; the unit covers three of the eight cells (x = 7).
        #expect((45...132).contains(200 - game.units[victim].hitPoints), "three rolls, lost \(200 - game.units[victim].hitPoints)")
        #expect(game.happenings.filter { if case .hurt(let unit, _, _) = $0 { unit == victim } else { false } }.count == 3)
    }

    /// A mine's blast goes round a damage absorber, and under a shield it does no damage but still costs a fighting point (`0x4702c0`).
    @Test func aMineAsksNoAbsorberAndAShieldedSoldierLosesAFightingPoint() throws {
        var game = GameState(map: field(units: [alien(x: 11, y: 0)]), rules: rules, squad: [0])
        let soldier = game.squad[0].id
        try game.place(soldier, at: GridPoint(0, 0))
        try game.startMission()
        game.units[soldier].hitPoints = 200
        game.units[soldier].absorberPoints = 2
        var generator = SystemRandomNumberGenerator()
        game.detonate(at: GridPoint(0, 0), by: soldier, using: &generator)
        #expect(game.units[soldier].hitPoints < 200 && game.units[soldier].absorberPoints == 2)
        game.fields = [.init(cell: GridPoint(0, 0), side: .human)]
        let (hitPoints, firePoints) = (game.units[soldier].hitPoints, game.units[soldier].firePoints)
        game.detonate(at: GridPoint(0, 0), by: soldier, using: &generator)
        #expect(game.units[soldier].hitPoints == hitPoints && game.units[soldier].firePoints == firePoints - 1)
    }
}

@Suite struct VisibilityTests {
    private func map(wallAt wall: Int?) -> LevelMap {
        let cells = (0..<(12 * 3)).map { index in
            LevelMap.Cell(terrainClass: index == (wall.map { 12 + $0 } ?? -1) ? 2 : 1, unitIndex: nil, objectWord: 0, actionPoints: index == 0 ? 1 : 0)
        }
        var heights = [Int](repeating: 0, count: 36)
        if let wall { heights[12 + wall] = 3280 }
        return LevelMap(id: "_T_001", levelName: "Level01a", worldSet: "A00", width: 12, height: 3, cells: cells, units: [alien(x: 9, y: 1)], objectHeights: heights)
    }

    private func started(_ map: LevelMap, equipment: [Int] = []) throws -> GameState {
        var game = GameState(map: map, rules: rules, squad: [0], loadouts: [Loadout(equipment: equipment)])
        try game.place(game.squad[0].id, at: GridPoint(0, 0))
        try game.startMission()
        game.units[game.squad[0].id].position = GridPoint(3, 1)
        return game
    }

    @Test func anAlienBehindATwoMetreWallIsHiddenAndOneInTheOpenIsNotHoweverFarOff() throws {
        let open = try started(map(wallAt: nil))
        #expect(open.unseenUnits.isEmpty)
        var far = try started(map(wallAt: nil))
        far.units[far.squad[0].id].position = GridPoint(0, 1)
        far.units[far.units.firstIndex { $0.typeID == 50 }!].position = GridPoint(11, 1)
        #expect(far.unseenUnits.isEmpty, "there is no sight range, only the line")
        let walled = try started(map(wallAt: 6))
        #expect(walled.unseenUnits == [walled.units.firstIndex { $0.typeID == 50 }!])
        #expect(walled.markedUnits == walled.unseenUnits, "hidden, it gets a spike without any scanner")
    }

    @Test func everyHiddenAlienIsMarkedHoweverFar() throws {
        var game = try started(map(wallAt: 6))
        let ray = game.units.firstIndex { $0.typeID == 50 }!
        game.units[ray].position = GridPoint(9, 1)
        #expect(game.unseenUnits == [ray] && game.markedUnits == [ray])
        game.units[game.squad[0].id].position = GridPoint(0, 1)
        game.units[ray].position = GridPoint(11, 1)
        #expect(game.markedUnits == [ray], "eleven cells away, no scanner: the second loop of `0x4794b0` marks it all the same")
    }

    @Test func beforeTheSquadIsPlacedNothingIsMarked() throws {
        var game = GameState(map: map(wallAt: nil), rules: rules, squad: [0])
        let ray = game.units.firstIndex { $0.typeID == 50 }!
        game.units[ray].position = GridPoint(4, 0)
        #expect(game.markedUnits.isEmpty, "the placement cells watch nothing: a soldier on the field is the observer (`0x4794b0`; the user: hidden aliens show once Bratt is deployed)")
    }

    @Test func anAlienThatWaitsWakesWithItsGroupWhenASoldierSeesIt() throws {
        var game = try started(map(wallAt: 6))
        let ray = game.units.firstIndex { $0.typeID == 50 }!
        game.units[ray].awake = false
        game.wakeSeenAliens()
        #expect(!game.units[ray].awake, "behind the wall nobody sees it")
        game.objectHeights[12 + 6] = 0   // the script's SetHeight
        game.wakeSeenAliens()
        #expect(game.units[ray].awake)
    }

    @Test func aWallWhoseHeightTheScriptHasSetToZeroNoLongerHidesAnything() throws {
        var game = try started(map(wallAt: 6))
        game.terrain[12 + 6] = 1
        #expect(!game.unseenUnits.isEmpty, "opening the cell alone does not lower the wall: the height is what blocks the line")
        game.objectHeights[12 + 6] = 0
        #expect(game.unseenUnits.isEmpty)
    }
}

@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct OriginalVisibilityTests {
    /// The deployment screen of the first mission shows green markers for the aliens a deployed Bratt picks up (the user: only once he is deployed); the placement cells watch nothing.
    @Test func theFirstMissionsDeploymentCellsAloneMarkNobody() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let game = GameState(map: try data.loadLevelMap("Missions/_C_100.lev"), rules: try data.loadRules())
        // 13 aliens are in the file, 3 of them with 0 hit points (dead at the start, as the overview of a screenshot shows)
        let aliens = game.units.filter { $0.owner == .computer && $0.isAlive }
        #expect(game.units.filter { $0.owner == .computer }.count == 13 && aliens.count == 10)
        #expect(game.unseenUnits.count == 10, "nobody stands on the field yet: nothing is shown outright")
        #expect(game.markedUnits.isEmpty, "and nothing is marked")
    }
}

@Suite struct PlatformAndBoxTests {
    private func game() throws -> GameState {
        var cells = (0..<(10 * 3)).map { _ in LevelMap.Cell(terrainClass: 4, unitIndex: nil, objectWord: 0, actionPoints: 0) }
        for y in 0..<3 { for x in 0..<3 { cells[y * 10 + x] = LevelMap.Cell(terrainClass: 1, unitIndex: nil, objectWord: 0, actionPoints: x == 2 ? 13 : 0) } }
        cells[0] = LevelMap.Cell(terrainClass: 1, unitIndex: nil, objectWord: 0, actionPoints: 1)
        let map = LevelMap(id: "_T_001", levelName: "Level01a", worldSet: "A00", width: 10, height: 3, cells: cells, units: [])
        var game = GameState(map: map, rules: GameRules(script: "SetUnitInfo (0, \"Human Soldier (1)\", \"A.3DI\", 0, 3, 5, 3, 255, 255, 0, 0, 0, 10, 0, 18, \"#\");\nSetWeaponInfo ( 0, \"Light Combat Gun\", 1,10, 90, 2, 1, 0,0,0,0, 1, 1, 0, 7, 2, 10, 0, 0);"), squad: [0])
        try game.place(game.squad[0].id, at: GridPoint(0, 0))
        try game.startMission()
        return game
    }

    @Test func aPlatformSlidesItsThreeByThreeBlockAndCarriesTheUnitsOnIt() throws {
        // The 3 x 3 block around (1, 1) is floor; the soldier stands on (0, 0). Slide it 4 cells east (direction 3) onto the void.
        var game = try game()
        let soldier = game.squad[0].id
        game.movePlatform(centre: GridPoint(1, 1), direction: 3, distance: 4)
        #expect(game.units[soldier].position == GridPoint(4, 0), "carried along with the block")
        #expect((0..<3).allSatisfy { x in (0..<3).allSatisfy { y in game.terrain[y * 10 + x] == 4 } }, "where the block was is a deep hole now")
        #expect((4..<7).allSatisfy { x in (0..<3).allSatisfy { y in game.terrain[y * 10 + x] == 1 } }, "the block lies at its new place")
        game.movePlatform(centre: GridPoint(5, 1), direction: 1, distance: 4)
        #expect(game.terrain[0] == 1 && game.units[soldier].position == GridPoint(0, 0), "and back again (west is direction 1)")
    }

    /// The model that stood on the first centre moves with it: its shift is kept under the cell it started on, a later command names the place it is on now, and each slide is a happening with the units it carries.
    @Test func aPlatformsModelFollowsItsSlides() throws {
        var game = try game()
        let soldier = game.squad[0].id
        game.movePlatform(centre: GridPoint(1, 1), direction: 3, distance: 4)
        #expect(game.platformShifts == [GridPoint(1, 1): GridPoint(4, 0)])
        game.movePlatform(centre: GridPoint(5, 1), direction: 1, distance: 4)
        #expect(game.platformShifts == [GridPoint(1, 1): GridPoint(0, 0)], "back where it started")
        let slides = game.happenings.compactMap { happening -> (GridPoint, Int, [Int])? in
            if case .platform(let origin, _, _, let distance, let carried, _, _) = happening { return (origin, distance, carried) }
            return nil
        }
        #expect(slides.count == 2 && slides.allSatisfy { $0.0 == GridPoint(1, 1) && $0.1 == 4 && $0.2 == [soldier] })
    }

    /// Every rider is listed with the cell it rode from, so the picture can draw it there all the way, whether or not the squad had seen it.
    @Test func aSlideListsEveryRiderWithItsStartCell() throws {
        var game = try game()
        let soldier = game.squad[0].id
        let from = try #require(game.units[soldier].position)
        game.movePlatform(centre: from, direction: 3, distance: 2)
        let starts = game.happenings.compactMap { happening -> [Int: GridPoint]? in
            if case .platform(_, _, _, _, _, _, let starts) = happening { return starts }
            return nil
        }
        #expect(starts == [[soldier: from]])
    }

    @Test func theGroundObjectsOfTheCellsGoWithThePlatform() throws {
        // `0x412ec1`...: each cell's state byte (+0x10: 1 fire, 2 mine, 3 shield), its phase and object slot are copied to the cell it lands on and cleared on the source; the models follow the model (`0x412d9c`).
        var game = try game()
        game.mines = [GameState.Mine(cell: GridPoint(0, 1)), GameState.Mine(cell: GridPoint(7, 7))]
        game.fires = [GameState.Fire(cell: GridPoint(2, 2), phase: 3)]
        game.fields = [GameState.EnergyField(cell: GridPoint(1, 1), side: .human, phase: 1)]
        game.movePlatform(centre: GridPoint(1, 1), direction: 3, distance: 4)
        #expect(game.mines.map(\.cell) == [GridPoint(4, 1), GridPoint(7, 7)], "the one on the block rides, the other stays")
        #expect(game.fires.map(\.cell) == [GridPoint(6, 2)] && game.fires[0].phase == 3)
        #expect(game.fields.map(\.cell) == [GridPoint(5, 1)] && game.fields[0].phase == 1)
        let moved = game.happenings.compactMap { happening -> [GridPoint]? in
            if case .platform(_, _, _, _, _, let objects, _) = happening { return objects }
            return nil
        }
        #expect(moved == [[GridPoint(4, 1), GridPoint(5, 1), GridPoint(6, 2)]])
    }

    @Test func aSupplyBoxIsUsedUpAndGivesWhatItsCodeSays() throws {
        var game = try game()
        let soldier = game.squad[0].id
        var generator = SystemRandomNumberGenerator()
        game.units[soldier].ammunition = 2
        game.openSupplyBox(at: GridPoint(2, 0), by: soldier, using: &generator)   // code 13: 50 equipment points
        #expect(game.equipmentPoints == 50 && game.cellPoints[2] == 0)
        #expect(game.supplyBoxCells.contains(GridPoint(2, 0)) && game.supplyBoxCells.count == 3, "the opened box stays in the picture: its cell is still a box cell")
        game.cellPoints[2] = 12
        game.openSupplyBox(at: GridPoint(2, 0), by: soldier, using: &generator)
        #expect(game.units[soldier].ammunition == 7, "a full magazine of the Light Combat Gun")
        game.cellPoints[2] = 14
        game.units[soldier].skills.lightWeapon = 6
        game.openSupplyBox(at: GridPoint(2, 0), by: soldier, using: &generator)
        #expect(game.units[soldier].skills.lightWeapon == 6 && game.units[soldier].skills.heavyWeapon == 1, "skills stop at 6")
    }

    @Test func eachBoxShowsItsMessageOfTheEventsFile() throws {
        var game = try game()
        let soldier = game.squad[0].id
        var generator = SystemRandomNumberGenerator()
        let codes: [(code: Int, message: Int)] = [(11, 0), (12, 1), (13, 2), (14, 3), (15, 4), (16, 5), (17, 6), (18, 7), (38, 8), (42, 12)]
        for (code, message) in codes {
            game.cellPoints[2] = UInt8(code)
            let before = game.happenings.count
            game.openSupplyBox(at: GridPoint(2, 0), by: soldier, using: &generator)
            #expect(game.happenings[before...].contains(.found(unit: soldier, message: message, cell: GridPoint(2, 0))), "code \(code) shows E\(message)")
        }
    }

    @Test func theEventMessagesAreCutIntoLinesAndHeadings() {
        let text = "Header\n{:E2}{§1}Examine...{§0}@\n@\nFound Equipment for our stock@\n@\n{§1}  +50 Equipment points{§0}\n{*}\n\nmore\n{:EC}{§1}Examine...{§0}@@Found Explosion Pack{*}"
        let messages = EventMessages(text: text)
        #expect(messages[2]?.map(\.text) == ["Examine...", "", "Found Equipment for our stock", "", "  +50 Equipment points"])
        #expect(messages[2]?.map(\.heading) == [true, false, false, false, true])
        #expect(messages[12]?.map(\.text) == ["Examine...", "", "Found Explosion Pack"])
        #expect(messages[0] == nil)
    }

    @Test func theDataBaseTextsAreFoundByTheirTwoCharacterTag() {
        let text = "\u{1}\r\nData Base\r\n\r\nCy'Coo{:F0}{§0}\r\nThis opponent is tough.{*}\r\n\r\n{:**}{§0}\r\nNo information available.{*}\r\nBanner{:H1}{§0}\r\nTurns unit into a squad leader.{*}\r\nA2{:A2}{§0}\r\n-Simple weapon@\r\n-Short range@\r\nLow impact.{*}"
        let texts = EventMessages(text: text)
        #expect(texts[tag: "F0"]?.map(\.text) == ["This opponent is tough."])
        #expect(texts[tag: "**"]?.map(\.text) == ["No information available."])
        #expect(texts[tag: "H1"] != nil && texts[tag: "Z0"] == nil)
        #expect(texts[tag: "A2"]?.map(\.text) == ["-Simple weapon", "-Short range", "Low impact."], "an @ ends a line")
    }
}

@Suite struct FlameMarkTests {
    /// `0x42ff30`'s case for weapon 40 with the reach test `0x46a4e0`: the cells of the right terrain within the longest range and in the line of fire, the soldier's own among them.
    @Test func theFlameMarksTheCellsInRangeOfTheTerrainItBurnsOn() throws {
        let map = field(units: [], classes: [12 + 5: 2, 12 + 4: 3])   // a wall two cells from the soldier's (3, 1) and a hole one cell from him
        var game = GameState(map: map, rules: rules, squad: [0])
        try game.place(game.squad[0].id, at: GridPoint(0, 0))
        try game.startMission()
        let soldier = game.squad[0].id
        game.units[soldier].position = GridPoint(3, 1)
        game.units[soldier].weaponID = GameState.flameWeapon
        let cells = game.flameTargets(for: soldier)
        #expect(cells.contains(GridPoint(3, 1)) && cells.contains(GridPoint(3, 0)) && cells.contains(GridPoint(2, 1)) && cells.contains(GridPoint(0, 1)), "within the longest range, 4, his own cell too")
        #expect(!cells.contains(GridPoint(8, 1)), "farther than 4")
        #expect(!cells.contains(GridPoint(5, 1)), "a wall is not marked")
        #expect(!cells.contains(GridPoint(4, 1)), "a hole is not marked")
        #expect(!cells.contains(GridPoint(6, 1)) && !cells.contains(GridPoint(7, 1)), "nothing behind the wall")
        game.units[soldier].weaponID = 0
        #expect(game.flameTargets(for: soldier).isEmpty, "only the flame thrower's second mode marks")
    }

    /// A shot at a marked cell with no unit on it: the points and the ammunition are spent, the nine cells burn, and the shot's target in the happenings is the cell.
    @Test func theSecondModeFiresAtAnEmptyMarkedCell() throws {
        var game = GameState(map: field(units: []), rules: rules, squad: [0])
        try game.place(game.squad[0].id, at: GridPoint(0, 0))
        try game.startMission()
        let soldier = game.squad[0].id
        game.units[soldier].position = GridPoint(3, 1)
        game.units[soldier].weaponID = GameState.flameWeapon
        game.units[soldier].ammunition = 5
        game.units[soldier].actionPoints = 10
        var generator = SystemRandomNumberGenerator()
        try game.attack(soldier, atCell: GridPoint(5, 1), using: &generator)
        #expect(game.units[soldier].ammunition == 4 && game.units[soldier].actionPoints < 10)
        #expect(game.fires.count == 9, "the nine cells round the aim")
        #expect(game.happenings.contains { if case .shot(_, let target, _, _, _, _, _, _) = $0 { GameState.cell(ofTarget: target) == GridPoint(5, 1) } else { false } })
        #expect(throws: (any Error).self) { try game.attack(soldier, atCell: GridPoint(11, 2), using: &generator) }   // out of range
    }

    @Test func theFirstModeLeavesOneFireOnTheTargetsCell() throws {
        var game = GameState(map: field(units: []), rules: rules, squad: [0])
        try game.place(game.squad[0].id, at: GridPoint(0, 0))
        try game.startMission()
        game.ignite(around: GridPoint(5, 1), single: true)
        #expect(game.fires.map(\.cell) == [GridPoint(5, 1)])
    }
}

/// The Use button on a barrel, a case or a block (`ExecuteUse` `0x46dc60` -> `0x46d530`, offered by `0x47b250`): the thing rolls on, at most four cells.
@Suite struct PushingTests {
    private func started(barrelAt x: Int, classes: [Int: Int] = [:], extra: [LevelMap.Unit] = []) throws -> (game: GameState, barrel: Int, soldier: Int) {
        var game = GameState(map: field(units: [scenery(30, x: x, y: 1)] + extra, classes: classes), rules: rules, squad: [0])
        try game.place(game.squad[0].id, at: GridPoint(0, 0))
        try game.startMission()
        let soldier = game.squad[0].id, barrel = game.units.firstIndex { $0.typeID == 30 }!
        game.place(soldier, at: GridPoint(x - 1, 1), facing: .east)
        game.units[soldier].actionPoints = 3
        return (game, barrel, soldier)
    }

    @Test func aPushedBarrelRollsFourCellsAndTheUseButtonIsOffered() throws {
        var (game, barrel, soldier) = try started(barrelAt: 2)
        #expect(game.isOffered(.use, to: soldier))
        try game.use(soldier)
        #expect(game.units[barrel].position == GridPoint(6, 1), "four cells from the cell it stood on")
        #expect(game.units[soldier].position == GridPoint(1, 1), "the soldier stays")
        #expect(game.units[soldier].actionPoints == 2, "the use button's one point")
        #expect(game.happenings.contains { if case .pushed(let unit, _, let from, let path, let fell) = $0 { unit == barrel && from == GridPoint(2, 1) && path.count == 4 && !fell } else { false } })
    }

    @Test func aWallStopsTheRollAndNothingIsOfferedWhenTheFirstCellIsBlocked() throws {
        var (game, barrel, soldier) = try started(barrelAt: 2, classes: [1 * 12 + 5: 2])
        try game.use(soldier)
        #expect(game.units[barrel].position == GridPoint(4, 1), "the wall at x = 5 ends it")
        var blocked = try started(barrelAt: 2, classes: [1 * 12 + 3: 2])
        #expect(!blocked.game.isOffered(.use, to: blocked.soldier), "a wall right behind it: it cannot be pushed")
        #expect(throws: (any Error).self) { try blocked.game.use(blocked.soldier) }
    }

    @Test func aMineSetsItOffAndAHoleTakesIt() throws {
        var (game, barrel, soldier) = try started(barrelAt: 2)
        game.mines.append(GameState.Mine(cell: GridPoint(4, 1)))
        try game.use(soldier)
        #expect(game.units[barrel].position == GridPoint(4, 1) || !game.units[barrel].isAlive, "it rolls onto the mine and ends there")
        #expect(game.mines.isEmpty)
        #expect(game.happenings.contains { if case .blast(let cell) = $0 { cell == GridPoint(4, 1) } else { false } })
        var pit = try started(barrelAt: 2, classes: [1 * 12 + 4: 3])
        try pit.game.use(pit.soldier)
        #expect(!pit.game.units[pit.barrel].isAlive && pit.game.units[pit.barrel].position == nil, "into the hole")
        #expect(pit.game.happenings.contains { if case .pushed(_, _, _, let path, let fell) = $0 { path.count == 2 && fell } else { false } })
    }

    @Test func aMineInFrontIsTakenAwayByUse() throws {
        var game = GameState(map: field(units: []), rules: rules, squad: [0])
        try game.place(game.squad[0].id, at: GridPoint(0, 0))
        try game.startMission()
        let soldier = game.squad[0].id
        game.place(soldier, at: GridPoint(3, 1), facing: .east)
        game.units[soldier].actionPoints = 3
        #expect(!game.isOffered(.use, to: soldier))
        game.mines.append(GameState.Mine(cell: GridPoint(4, 1)))
        #expect(game.isOffered(.use, to: soldier))
        try game.use(soldier)
        #expect(game.mines.isEmpty)
        #expect(game.happenings.contains { if case .defused(let cell) = $0 { cell == GridPoint(4, 1) } else { false } })
    }
}
