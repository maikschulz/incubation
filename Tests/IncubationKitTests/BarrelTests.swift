import Foundation
import Testing
@testable import IncubationKit

private let rules = GameRules(script: """
    SetCtrlMapInfo (0, 0, 0, 0, "Undefined");
    SetCtrlMapInfo (1, 1, 0, 0, "Free Place");
    SetWeaponInfo ( 0, "Light Combat Gun", 1,10, 90, 2, 1, 0,0,0,0, 1, 1, 0, 7, 2, 10, 0, 0);
    SetWeaponInfo (20, "Claws", 1,1, 100,2, 0, 0,0,0,0, 1, 0, 0, 255, 255,0, 0, 0);
    SetUnitInfo (0, "Human Soldier (1)", "A.3DI", 0, 3, 5, 3, 255, 255, 0, 0, 0, 10, 0, 18, "#");
    SetUnitInfo (30, "Barrel", "A_BARAL1.3DI", 252, 0, 1, 255, 0, 0, 0, 12, 2, 0, 0, 20, "#");
    SetUnitInfo (32, "Case", "A_BOX.3DI", 252, 0, 1, 255, 0, 0, 0, 13, 2, 0, 0, 20, "#");
    SetUnitInfo (50, "Ray'Ther", "A.3DI", 255, 6, 2, 255, 0, 0, 20, 0, 1, 1, 0, 18, "A");
    """)

private func scenery(_ type: Int, x: Int, y: Int) -> LevelMap.Unit {
    LevelMap.Unit(name: type == 30 ? "Barrel" : "Case", index: 0, typeID: type, owner: .equipment, x: x, y: y, movementPoints: 0, hitPoints: 1, firePoints: 255,
                  frontArmour: 0, rearArmour: 0, weapon: 0, ammunition: 0, skills: Skills(), equipment: [], record: [])
}

private func alien(x: Int, y: Int) -> LevelMap.Unit {
    LevelMap.Unit(name: "Ray'Ther", index: 0, typeID: 50, owner: .computer, x: x, y: y, movementPoints: 6, hitPoints: 2, firePoints: 255,
                  frontArmour: 0, rearArmour: 0, weapon: 20, ammunition: 255, skills: Skills(), equipment: [], record: [])
}

private func field(units: [LevelMap.Unit]) -> LevelMap {
    let cells = (0..<(12 * 3)).map { index in
        LevelMap.Cell(terrainClass: 1, unitIndex: nil, objectWord: 0, actionPoints: index / 12 == 0 && index % 12 < 1 ? 1 : 0)
    }
    return LevelMap(id: "_T_001", levelName: "Level01a", worldSet: "A00", width: 12, height: 3, cells: cells, units: units)
}

@Suite struct BarrelTests {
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

@Suite struct VisibilityTests {
    private func map(wallAt wall: Int?) -> LevelMap {
        let cells = (0..<(12 * 3)).map { index in
            LevelMap.Cell(terrainClass: index == (wall.map { 12 + $0 } ?? -1) ? 2 : 1, unitIndex: nil, objectWord: 0, actionPoints: index == 0 ? 1 : 0)
        }
        var heights = [Int](repeating: 0, count: 36)
        if let wall { heights[12 + wall] = 3280 }
        return LevelMap(id: "_T_001", levelName: "Level01a", worldSet: "A00", width: 12, height: 3, cells: cells, units: [alien(x: 9, y: 1)], objectHeights: heights)
    }

    private func started(_ map: LevelMap) throws -> GameState {
        var game = GameState(map: map, rules: rules, squad: [0])
        try game.place(game.squad[0].id, at: GridPoint(0, 0))
        try game.startMission()
        game.units[game.squad[0].id].position = GridPoint(3, 1)
        return game
    }

    @Test func anAlienBehindATwoMetreWallIsHiddenAndOneInTheOpenIsNot() throws {
        let open = try started(map(wallAt: nil))
        #expect(open.unseenUnits.isEmpty)
        let walled = try started(map(wallAt: 6))
        #expect(walled.unseenUnits == [walled.units.firstIndex { $0.typeID == 50 }!])
    }

    @Test func anUnseenAlienIsMarkedOnlyWithinNineCellsOfASoldier() throws {
        var game = try started(map(wallAt: 6))
        let ray = game.units.firstIndex { $0.typeID == 50 }!
        game.units[game.squad[0].id].position = GridPoint(3, 1)
        game.units[ray].position = GridPoint(9, 1)
        #expect(game.unseenUnits == [ray] && game.markedUnits == [ray], "six cells away behind the wall: a marker")
        game.units[game.squad[0].id].position = GridPoint(0, 1)
        game.units[ray].position = GridPoint(11, 1)
        #expect(game.unseenUnits == [ray] && game.markedUnits.isEmpty, "eleven cells away: not shown at all")
    }

    @Test func beforeTheSquadIsPlacedEveryAlienIsUnseenAndTheOnesNearTheDeploymentCellsAreMarked() throws {
        var game = GameState(map: map(wallAt: nil), rules: rules, squad: [0])
        let ray = game.units.firstIndex { $0.typeID == 50 }!
        #expect(game.unseenUnits == [ray], "nobody stands on the field yet")
        #expect(game.markedUnits.isEmpty, "the alien at (9, 1) is 9.06 cells from the deployment cell (0, 0)")
        game.units[ray].position = GridPoint(8, 0)
        #expect(game.markedUnits == [ray], "eight cells is within the range")
    }

    @Test func aWallTheScriptHasOpenedNoLongerHidesAnything() throws {
        var game = try started(map(wallAt: 6))
        game.terrain[12 + 6] = 1
        #expect(game.unseenUnits.isEmpty)
    }
}

@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct OriginalVisibilityTests {
    /// The deployment screen of the first mission shows green markers for 8 of its 13 aliens.
    @Test func theFirstMissionsDeploymentScreenMarksEightOfThirteenAliens() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let game = GameState(map: try data.loadLevelMap("Missions/_C_100.lev"), rules: try data.loadRules())
        #expect(game.units.filter { $0.owner == .computer }.count == 13)
        #expect(game.unseenUnits.count == 13, "nobody stands on the field yet")
        #expect(game.markedUnits.count == 8)
    }
}
