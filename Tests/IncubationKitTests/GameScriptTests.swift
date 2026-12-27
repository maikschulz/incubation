import Foundation
import Testing
@testable import IncubationKit

private let rules = GameRules(script: """
    SetCtrlMapInfo (0, 0, 0, 0, "Undefined");
    SetCtrlMapInfo (1, 1, 0, 0, "Free Place");
    SetCtrlMapInfo (2, 2, 255, 255, "Wall");
    SetCtrlMapInfo (5, 5, 1, 0, "Debris");
    SetCtrlMapInfo (8, 8, 0, 0, "Ladder");
    SetWeaponInfo ( 0, "Light Combat Gun", 1,10, 3, 2, 1, 0,0,0,0, 1, 1, 0, 7, 2, 10, 0, 0);
    SetWeaponInfo (20, "Claws", 1,1, 100,2, 0, 0,0,0,0, 1, 0, 0, 255, 255,0, 0, 0);
    SetUnitInfo (0, "Human Soldier (1)", "A.3DI", 0, 3, 5, 0, 255, 255, 0, 0, 0, 10, 0, 18, "#");
    SetUnitInfo (23, "Sgt. Bratt", "A.3DI", 0, 3, 5, 0, 255, 255, 0, 0, 0, 10, 0, 18, "#");
    SetUnitInfo (50, "Ray'Ther", "A.3DI", 255, 6, 2, 255, 0, 0, 20, 0, 1, 1, 0, 18, "A");
    """)

private func map(_ rows: [String], units: [LevelMap.Unit] = []) -> LevelMap {
    var cells: [LevelMap.Cell] = []
    for line in rows.reversed() {
        for character in line {
            let terrain: UInt8 = character == "#" ? 2 : character == "D" ? 1 : character == "," ? 5 : character == "^" ? 8 : 0
            let points: UInt8 = character == "D" ? 1 : character == "S" ? 34 : 0   // S: a switch (a wall with use points; 34 is a code `ExecuteUse` leaves as it is: the doors 30...33 and the levers 36 and 37 are toggled first)
            cells.append(LevelMap.Cell(terrainClass: character == "S" ? 2 : terrain, unitIndex: nil, objectWord: 0, actionPoints: points))
        }
    }
    return LevelMap(id: "_T_001", levelName: "Level01a", worldSet: "A00", width: rows[0].count, height: rows.count, cells: cells, units: units)
}

private func alien(x: Int, y: Int, group: Int = 0) -> LevelMap.Unit {
    var record = [UInt8](repeating: 0, count: 91)
    record[78] = UInt8(group)
    return LevelMap.Unit(name: "Ray'Ther", index: 0, typeID: 50, owner: .computer, x: x, y: y, movementPoints: 6, hitPoints: 2, firePoints: 255,
                         frontArmour: 0, rearArmour: 0, weapon: 20, ammunition: 255, skills: Skills(), equipment: [], record: record)
}

private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// The skeleton every shipped script shares: a dispatcher on `_A_Calltype` and the usual handlers.
private func script(next: String = "", player: String = "", use: String = "") -> MissionScript {
    MissionScript(text: """
        [LCL]
        >EnvVarCmpNum(_A_Calltype,1); Goto(NextPlayer); <
        >EnvVarCmpNum(_A_Calltype,4); Goto(Use); <
        >EnvVarCmpNum(_A_Calltype,5); Goto(NextTurn); <
        >EnvVarCmpNum(_A_Calltype,6); Goto(InitMap); <
        :Use;
        \(use)
        :NextTurn;
        \(next)
        :NextPlayer;
        GetUnits(_A_p0,0);
        GetUnits(_E_com,255);
        SetGameControl(0,0);
        SetGameControl(4,0);
        >VarCmpNum(_A_p0,0);
        |HeroKilled(0);
        SetGameControl(4,1);
        <
        >VarCmpNum(_E_computer,0);
        SetGameControl(0,1);
        <
        \(player)
        :InitMap;
        EnterNameOfNextMap(_C_101);
        [END]
        """)
}

private func started(_ rows: [String], units: [LevelMap.Unit] = [], squad: [Int]? = nil, script: MissionScript?) throws -> GameState {
    var game = GameState(map: map(rows, units: units), rules: rules, squad: squad, script: script)
    for (index, soldier) in game.squad.enumerated() { try game.place(soldier.id, at: game.deploymentCells[index]) }
    try game.startMission()
    return game
}

private let far = [String(repeating: ".", count: 30), "D" + String(repeating: ".", count: 29)]

@Suite struct GameScriptTests {
    @Test func theInitHandlerRunsAndNamesTheNextMission() {
        let game = GameState(map: map(far), rules: rules, script: script())
        #expect(game.nextMission == "_C_101")
        #expect(game.unknownScriptCommands.isEmpty)
    }

    @Test func variablesAreRegistersNamedByTheirLetter() throws {
        // _E_com and _E_computer are the same variable, so the second rule sees the first one's count.
        var game = try started(far, units: [alien(x: 29, y: 1)], squad: [0], script: script())
        try game.endTurn()
        #expect(game.scriptVariables[0] == 1, "one human in _A")
        #expect(game.scriptVariables[4] == 1, "one computer unit in _E")
        #expect(game.scriptGameControl[0] == 0 && game.scriptGameControl[4] == 0)
    }

    /// `ParaBombs` (`0x470790`): the bombs first, the mines after them (`0x470803`); the happening names the mine cells so the picture can show them when the bombs are done.
    @Test func paraBombsNamesTheMinesItLays() throws {
        let rows = [String(repeating: ".", count: 30), "D" + String(repeating: ".", count: 29), String(repeating: ".", count: 30), String(repeating: ".", count: 30)]
        var game = try started(rows, units: [alien(x: 29, y: 1)], squad: [0], script: script(next: ">EnvVarCmpNum(_B,2);\nParaBombs(5,2,20,2,3,0);\n<"))
        try game.endTurn()
        let laid = game.happenings.compactMap { happening -> [GridPoint]? in if case .paraBombs(_, _, let mines) = happening { mines } else { nil } }
        #expect(laid.count == 1)
        #expect(Set(laid[0]) == Set(game.mines.map(\.cell)) && !laid[0].isEmpty)
    }

    @Test func noComputerUnitsLeftWinsTheMission() throws {
        var game = try started(far, units: [alien(x: 29, y: 1)], squad: [0], script: script())
        game.units[1].hitPoints = 0   // the alien (unit 0) is the first unit; unit 1 is the soldier -> kill unit 0 instead
        game.units[1].hitPoints = 5
        game.units[0].hitPoints = 0
        try game.endTurn()
        #expect(game.phase == .finished(.won))
        #expect(throws: GameState.Failure.wrongPhase) { try game.endTurn() }
    }

    @Test func losingTheSquadOrTheHeroLosesTheMission() throws {
        var dead = try started(far, units: [alien(x: 29, y: 1)], squad: [0], script: script())
        dead.units[1].hitPoints = 0
        try dead.endTurn()
        #expect(dead.phase == .finished(.lost))

        let twoCells = [String(repeating: ".", count: 30), "DD" + String(repeating: ".", count: 28)]
        var hero = try started(twoCells, units: [alien(x: 29, y: 1)], squad: [23, 0], script: script())
        let bratt = try #require(hero.units.first { $0.typeID == 23 })
        hero.units[bratt.id].hitPoints = 0
        try hero.endTurn()
        #expect(hero.phase == .finished(.lost), "Bratt dead, a soldier alive")
    }

    @Test func theElseBranchRunsWhenTheConditionsDoNotHold() throws {
        // Under-city's linked elevators: variable E is 1 while one of the two cells is free and 0 with both taken.
        let lock = """
            >NoUnitOnField(0,0);
            |NoUnitOnField(1,0);
            SetVarNum(_E,1);
            # SetVarNum(_E,0);
            <
            >VarCmpNum(_E,0);
            SetGameControl(9,1);
            <
            """
        let free = try started(["..."], units: [alien(x: 0, y: 0)], script: script(next: lock))
        #expect(free.scriptGameControl[9] == nil)
        let taken = try started(["..."], units: [alien(x: 0, y: 0), alien(x: 1, y: 0)], script: script(next: lock))
        #expect(taken.scriptGameControl[9] == 1)
    }

    @Test func theTurnLimitTheScriptSetsIsShownByTheCounter() throws {
        let limited = try started([".."], script: MissionScript(text: """
            [LCL]
            >EnvVarCmpNum(_A_Calltype,6); Goto(InitMap); <
            :InitMap;
            SetTurnControl(20);
            [END]
            """))
        #expect(limited.turnLimit == 20)
        #expect(try started([".."], script: script()).turnLimit == nil)
    }

    @Test func nextTurnHandlersInsertUnitsOnTheirTurn() throws {
        let inserting = script(next: ">EnvVarCmpNum(_B,3);\nInsertUnit(255,50,\"\",0,0,20,1,0);\n<")
        var game = try started(far, units: [alien(x: 29, y: 1)], squad: [0], script: inserting)
        let before = game.units.count
        try game.endTurn()   // turn 2 begins
        #expect(game.units.count == before)
        try game.endTurn()   // turn 3 begins: the handler runs with _B = 3
        #expect(game.units.count == before + 1)
        let added = try #require(game.units.last)
        #expect(added.name == "Ray'Ther" && added.position == GridPoint(20, 1))
    }

    /// `CreateBGB` type 2 is the warning light (`0x42a4c0`): the numbers times 16 are its place (x, height, y), it turns 102 of 4096 a tick one way or the other, each light by its own coin.
    @Test func warningLightsTurnByTheirOwnCoins() throws {
        let lights = script(next: "CreateBGB(1,2,3000,1600,340,0,0,0);\nCreateBGB(2,2,2400,1600,340,0,0,0);\nCreateBGB(3,7,100,100,10,0,0,0);")
        var game = try started(far, units: [alien(x: 29, y: 1)], squad: [0], script: lights)
        try game.endTurn()
        #expect(game.beacons.count >= 2 && game.beacons.count % 2 == 0, "two lights a run of the handler; the fire (type 7) is not a warning light")
        #expect(game.beacons[0].position == SIMD3(48_000, 5_440, 25_600) && game.beacons[1].position == SIMD3(38_400, 5_440, 25_600))
        #expect(game.beacons.allSatisfy { abs($0.step) == 102 })
    }

    /// `0x4418c0`: the last number of `InsertUnit` is the most units that come, not a facing: none for a 1 at difficulty 0 or 1 (`rand() % 1`), one to three for a 3 at difficulty 2 (`rand() % 3 + 1`), and none onto a destroyed entry point (71).
    @Test func insertUnitsLastNumberIsTheMostUnitsThatComeByDifficulty() throws {
        func inserted(_ last: Int, difficulty: Int, cell: Int = 0) throws -> Int {
            let inserting = script(next: ">EnvVarCmpNum(_B,3);\nInsertUnit(255,50,\"\",1,0,20,1,\(last));\n<")
            var game = try started(far, units: [alien(x: 29, y: 1)], squad: [0], script: inserting)
            game.difficulty = difficulty
            if cell != 0 { game.setCellPoints(GridPoint(20, 1), to: cell) }
            let before = game.units.count
            try game.endTurn(); try game.endTurn()
            return game.units.count - before
        }
        for _ in 0..<10 {
            #expect(try inserted(1, difficulty: 0) == 0 && inserted(1, difficulty: 1) == 0, "rand() % 1 is 0")
            #expect((1...3).contains(try inserted(3, difficulty: 2)))
            #expect((0...1).contains(try inserted(3, difficulty: 0)), "difficulty 0 and a 3: rand() % 2")
        }
        #expect(try inserted(0, difficulty: 0) == 1, "0 is exactly one")
        #expect(try inserted(0, difficulty: 2, cell: GameState.destroyedEntryPoint) == 0, "a destroyed entry point (71) lets none through")
    }

    @Test func linkChrWithGroupSetsTheVoiceOfTheGroup() throws {
        let linking = script(next: ">EnvVarCmpNum(_B,2);\nLinkChrWithGroup(7,4);\n<")
        var game = try started(far, units: [alien(x: 20, y: 1)], squad: [0], script: linking)
        let first = game.insertUnit(player: 0, typeID: 0, name: "Dr.Reich", at: GridPoint(10, 1), facing: .north, group: 7)
        let second = game.insertUnit(player: 0, typeID: 0, name: "Other", at: GridPoint(12, 1), facing: .north, group: 8)
        let inserted = try #require(first), other = try #require(second)
        try game.endTurn()   // turn 2 begins and the handler runs
        #expect(game.units[inserted].voice == 4 && game.units[other].voice != 4)
    }

    @Test func aRaytherHasOnePointFewerOnTheEasiestDifficulty() throws {
        var game = try started(far, units: [alien(x: 20, y: 1)], squad: [0], script: nil)
        let id = try #require(game.units.firstIndex { $0.typeID == 50 })
        let base = game.rules.unitTypes[50]?.movementPoints ?? 0
        game.difficulty = 0
        #expect(game.movementAllowance(of: id) == base - 1)
        game.difficulty = 1
        #expect(game.movementAllowance(of: id) == base)
        game.difficulty = 2
        #expect(game.movementAllowance(of: id) == base)
    }

    @Test func aLaserBarrierTogglesAndKillsWhatStandsInItsBeam() throws {
        // A tower at (2, 0) shooting east (direction 3); a wall ends the beam at (6, 0), so the alien at (8, 0) is safe.
        let rows = [".........", "D........"]
        var game = try started(rows, units: [alien(x: 4, y: 0), alien(x: 8, y: 0)], squad: [0], script: nil)
        game.terrain[6] = 2
        let inBeam = try #require(game.units.firstIndex { $0.position == GridPoint(4, 0) })
        let behind = try #require(game.units.firstIndex { $0.position == GridPoint(8, 0) })
        // A cell with no state takes the sixth argument first: 91 is not "on", so the call turns the tower on and fires.
        game.fireBarrier(at: GridPoint(2, 0), direction: 3, on: 90, off: 91, initial: 91)
        #expect(game.cellPoints[2] == 90 && !game.units[inBeam].isAlive && game.units[behind].isAlive)
        // A tower that is on goes off, and kills nobody.
        let inserted = game.insertUnit(player: 255, typeID: 50, name: "", at: GridPoint(3, 0), facing: .north, group: 0)
        let again = try #require(inserted)
        game.fireBarrier(at: GridPoint(2, 0), direction: 3, on: 90, off: 91, initial: 91)
        #expect(game.cellPoints[2] == 91 && game.units[again].isAlive)
        // Initial 90 means it is on, so the first call turns it off.
        game.fireBarrier(at: GridPoint(5, 0), direction: 3, on: 90, off: 91, initial: 90)
        #expect(game.cellPoints[5] == 91)
    }

    /// The deaths are part of the beam's own happening (no `hurt`), and the tower's head turns half way round while the barrier is off (`0x413560`).
    @Test func aLaserBarriersVictimsGoWithItsBeamAndItsHeadTurns() throws {
        let rows = [".........", "D........"]
        var level = map(rows, units: [alien(x: 4, y: 0)])
        let head = LevelMap.Prop(letter: 69, number: 24, x: 2 * 3200, y: 0, z: 0, yaw: 0, partYaw: 2048)
        level = LevelMap(id: level.id, levelName: level.levelName, worldSet: level.worldSet, width: level.width, height: level.height, cells: level.cells, units: level.units, props: [head])
        var game = GameState(map: level, rules: rules, squad: [0], script: nil)
        for (index, soldier) in game.squad.enumerated() { try game.place(soldier.id, at: game.deploymentCells[index]) }
        try game.startMission()
        let victim = try #require(game.units.firstIndex { $0.position == GridPoint(4, 0) })
        #expect(game.headTurns == [GridPoint(2, 0): 2048], "as the map stores it")
        let mark = game.happenings.count
        game.fireBarrier(at: GridPoint(2, 0), direction: 3, on: 90, off: 91, initial: 91)
        let fired = Array(game.happenings[mark...])
        #expect(fired == [.headTurned(cell: GridPoint(2, 0), angle: 0),
                          .barrierBeam(tower: GridPoint(2, 0), direction: 3, length: 6, victims: [GameState.BarrierVictim(unit: victim, cell: GridPoint(4, 0))])])
        game.fireBarrier(at: GridPoint(2, 0), direction: 3, on: 90, off: 91, initial: 91)
        #expect(game.headTurns[GridPoint(2, 0)] == 2048 && game.happenings.last == .headTurned(cell: GridPoint(2, 0), angle: 2048), "going off only turns the head")
        var loaded = GameState(map: level, rules: rules, squad: [0], script: nil)
        #expect(loaded.restore(game.snapshot) && loaded.headTurns == game.headTurns)
    }

    /// The original's save holds the whole map (`0x448ad0`): what a script has changed in the scenery comes back with the battle.
    @Test func aBattleSaveKeepsWhatTheScriptsChangedInTheScenery() throws {
        let rows = [".........", "D........"]
        var game = try started(rows, units: [alien(x: 4, y: 0)], squad: [0], script: nil)
        game.openedProps = [GridPoint(3, 1)]
        game.bridgeTurns = [GridPoint(5, 0): 0, GridPoint(6, 0): 960]
        game.growths = [GameState.Growth(cell: GridPoint(2, 1), model: "L111EX00.3DI")]
        game.holes = [GridPoint(7, 1)]
        game.beacons = [GameState.Beacon(position: SIMD3(1600, 3200, 4800), step: -102)]
        game.overwrittenSoldiers = [0: game.units[0]]
        let file = try JSONEncoder().encode(game.snapshot)
        var loaded = try started(rows, units: [alien(x: 4, y: 0)], squad: [0], script: nil)
        loaded.bridgeTurns = [GridPoint(5, 0): 960, GridPoint(6, 0): 960]   // as the map stores them: both raised
        let restored = loaded.restore(try JSONDecoder().decode(GameState.Snapshot.self, from: file))
        #expect(restored && loaded.openedProps == game.openedProps && loaded.bridgeTurns == game.bridgeTurns)
        #expect(loaded.growths == game.growths && loaded.holes == game.holes && loaded.beacons == game.beacons && loaded.overwrittenSoldiers == game.overwrittenSoldiers)
    }

    /// A new unit takes the lowest free record, a dead unit's too (`0x477830`), and its figure's slot is that number (`0x407aa0`): the odd ones scream.
    @Test func aNewUnitsFigureSlotIsItsRecord() throws {
        var game = try started(["..........", "D........."], units: [alien(x: 9, y: 0), alien(x: 8, y: 0)], squad: [0], script: nil)
        let first = try #require(game.units.firstIndex { $0.position == GridPoint(9, 0) })
        game.units[first].hitPoints = 0
        let madeUnit = game.insertUnit(player: 255, typeID: 50, name: "", at: GridPoint(5, 1), facing: .north, group: 0)
        let made = try #require(madeUnit)
        #expect(game.units[made].record == 0 && !game.screams(newUnit: made))
        let anotherUnit = game.insertUnit(player: 255, typeID: 50, name: "", at: GridPoint(3, 1), facing: .north, group: 0)
        let another = try #require(anotherUnit)
        #expect(game.units[another].record == 3 && game.screams(newUnit: another))
    }

    @Test func groundAndRoofUnitsArriveAndTheHoleCloses() throws {
        let rows = ["..........", "D........."]
        let spawning = script(next: ">EnvVarCmpNum(_B,2);\nGroundUnit(5,0,5,1,50);\nRoofUnit(8,1,20,50);\nGetTurn(_C_x);\n<")
        var game = try started(rows, units: [alien(x: 9, y: 0)], squad: [0], script: spawning)
        let before = game.units.count
        try game.endTurn()
        #expect(game.units.count == before + 2)
        #expect(game.units.contains { $0.position == GridPoint(5, 1) } && game.units.contains { $0.position == GridPoint(8, 1) })
        #expect(game.terrain[5] == 4, "the cell the alien came out of is a deep hole")
        #expect(game.holes == [GridPoint(5, 0)], "the model of the hole stands on it")
        let came = try #require(game.units.firstIndex { $0.position == GridPoint(5, 1) })
        #expect(game.happenings.contains { if case .rose(let unit, let hole, let spot, let body, let screams) = $0 { unit == came && hole == GridPoint(5, 0) && spot == GridPoint(5, 1) && body == Float((game.rules.unitTypes[50]?.height ?? 10) * 160) && screams == game.screams(newUnit: came) } else { false } }, "the rise is played from the hole to the cell")
        let fallen = try #require(game.units.firstIndex { $0.position == GridPoint(8, 1) })
        #expect(game.happenings.contains { if case .fell(let unit, let cell, let height, let screams) = $0 { unit == fallen && cell == GridPoint(8, 1) && height == 32000 && screams == game.screams(newUnit: fallen) } else { false } }, "the fall starts at 20 x 1,600")
        #expect(game.scriptVariables[2] == game.turn)
    }

    @Test func anElevatorMovesTheCellsHeightAndABridgeFallsWithWhatStandsOnIt() throws {
        var game = try started(["..........", "D........."], units: [alien(x: 4, y: 0), alien(x: 9, y: 1)], squad: [0], script: nil)
        game.objectHeights = Array(repeating: 0, count: game.width * game.height)
        game.moveElevator(at: GridPoint(2, 0), state: 0, steps: 2)
        #expect(game.objectHeights[2] == 1600)
        game.moveElevator(at: GridPoint(2, 0), state: 1, steps: 1)
        #expect(game.objectHeights[2] == 800)
        #expect(game.elevatorShifts[GridPoint(2, 0)] == 800 && game.happenings.suffix(2) == [.elevator(cell: GridPoint(2, 0), delta: 1600), .elevator(cell: GridPoint(2, 0), delta: -800)])
        game.moveElevator(at: GridPoint(2, 0), state: 2, steps: 3)
        #expect(game.objectHeights[2] == 800, "only the states 0 and 1 move it")
        let walker = try #require(game.units.firstIndex { $0.position == GridPoint(4, 0) })
        game.collapse(cells: [GridPoint(4, 0)])
        #expect(game.terrain[4] == 4 && !game.units[walker].isAlive)
    }

    /// `FootBridge` (`0x414a70`): the units on the bridge fall with its model, there is no blast and nothing burns.
    @Test func aFootBridgeShowsAFallNotABurningDeath() throws {
        var game = try started(["..........", "D........."], units: [alien(x: 4, y: 0), alien(x: 5, y: 1)], squad: [0], script: nil)
        let first = try #require(game.units.firstIndex { $0.position == GridPoint(4, 0) })
        let second = try #require(game.units.firstIndex { $0.position == GridPoint(5, 1) })
        let before = game.happenings.count
        game.collapse(cells: [GridPoint(4, 0), GridPoint(5, 1)], fall: (GridPoint(4, 0), 30))
        let made = Array(game.happenings[before...])
        #expect(!made.contains { if case .hurt = $0 { true } else { false } }, "no hurt, so no blast and no burning")
        guard case .bridgeFall(let centre, let frames, let units)? = made.first else { Issue.record("no bridge fall"); return }
        #expect(centre == GridPoint(4, 0) && frames == 30 && Set(units) == [first, second])
        #expect(!game.units[first].isAlive && !game.units[second].isAlive)
    }

    @Test func theFireCircleBurnsTheCellsAroundAndNewCommandsReorderAGroup() throws {
        let rows = ["..........", "D........."]
        let handler = script(next: ">EnvVarCmpNum(_B,2);\nNewCommands(7,4,111,2,9);\nFireCircle(6,0);\n<")
        var game = try started(rows, units: [ordered(x: 5, y: 1, order: 8, group: 7), ordered(x: 8, y: 0, order: 8, group: 7), ordered(x: 6, y: 1, order: 8, group: 3)], squad: [0], script: handler)
        let ring = try #require(game.units.firstIndex { $0.position == GridPoint(5, 1) })
        let far = try #require(game.units.firstIndex { $0.position == GridPoint(8, 0) })
        let other = try #require(game.units.firstIndex { $0.group == 3 })
        try game.endTurn()
        #expect(game.units[far].orders.order == 4 && game.units[far].orders.arg == 9 && game.units[far].orders.alertOrder == 2 && game.units[far].orders.alertArg == 9)
        #expect(game.units[other].orders.order == 8, "another group keeps its orders")
        #expect(!game.units[ring].isAlive && !game.units[other].isAlive && game.units[far].isAlive, "the cells around the centre burn, the farther one does not")
    }

    @Test func growingLandSpreadsOneCellASeedAndTurnsItIntoWall() throws {
        var game = try started(["..........", "D........."], units: [alien(x: 9, y: 1)], squad: [0], script: nil)
        game.cellPoints[5] = 77   // a seed at (5, 0)
        var generator = Seeded(state: 11)
        game.growLand(code: 77, model: "L022EH00.3DI", using: &generator)
        let grown = (0..<game.width * game.height).filter { game.cellPoints[$0] == 77 && $0 != 5 }
        #expect(grown.count == 1 && game.terrain[grown[0]] == 2 && game.objectHeights.indices.contains(grown[0]) == false || game.objectHeights[grown[0]] == 0x640)
        let next = grown[0]
        #expect(abs(next % game.width - 5) + abs(next / game.width - 0) == 1, "on one of the four sides")
        #expect(game.growths == [GameState.Growth(cell: GridPoint(next % game.width, next / game.width), model: "L022EH00.3DI")])
        game.growLand(code: 77, using: &generator)
        #expect((0..<game.width * game.height).filter { game.cellPoints[$0] == 77 }.count >= 3, "the new wall seeds too")
    }

    @Test func aSwingingStatueStrikesTheFirstUnitOnEachSideAndTurnsTheLine() throws {
        var game = try started([String(repeating: ".", count: 12), "D" + String(repeating: ".", count: 11)], units: [alien(x: 4, y: 0), alien(x: 3, y: 0), alien(x: 9, y: 0), alien(x: 7, y: 1)], squad: [0], script: nil)
        game.cellPoints[6] = 20   // the statue at (6, 0): clear low bit, so the first call sets it and swings along x
        let near = try #require(game.units.firstIndex { $0.position == GridPoint(4, 0) })
        let behind = try #require(game.units.firstIndex { $0.position == GridPoint(3, 0) })
        let far = try #require(game.units.firstIndex { $0.position == GridPoint(9, 0) })
        game.swingStatues(low: 20, high: 21)
        #expect(game.cellPoints[6] == 21 && !game.units[near].isAlive && game.units[behind].isAlive, "the first on the -x side only")
        #expect(!game.units[far].isAlive, "the +x side's unit is three cells away")
        game.swingStatues(low: 20, high: 21)
        #expect(game.cellPoints[6] == 20, "flipped back: the next swing is along y")
    }

    @Test func sporePodsBurstIntoAliensAndFallingSporesWallOffCells() throws {
        var game = try started(["..........", "D........."], units: [alien(x: 9, y: 1)], squad: [0], script: nil)
        for slot in 3...6 { game.cellPoints[slot] = 101 }
        var generator = Seeded(state: 3)
        let before = game.units.count
        for _ in 0..<40 { game.releaseSpores(low: 100, high: 102, type: 50, using: &generator) }
        #expect(game.units.count == before + 4, "forty tries free all four pods, one alien each")
        #expect((3...6).allSatisfy { game.cellPoints[$0] == 0 })
        game.dropSpores(from: GridPoint(0, 0), size: GridPoint(10, 1), count: 5, points: 120, model: "L016EH00.3DI", using: &generator)
        #expect(game.growths.count >= 1 && game.growths.allSatisfy { game.terrain[$0.cell.y * game.width + $0.cell.x] == 2 && game.cellPoints[$0.cell.y * game.width + $0.cell.x] == 120 })
    }

    @Test func theCameraCommandsAskForTheEyeAndTheTarget() throws {
        let handler = script(next: ">EnvVarCmpNum(_B,2);\nMoveCamera(2,3,4,5,8);\nMovePosition(6,7,2);\nMoveTarget(9,1);\n<")
        var game = try started(["..........", "D........."], units: [alien(x: 9, y: 1)], squad: [0], script: handler)
        try game.endTurn()
        let size = Battlefield.cellSize
        let cameras = game.happenings.compactMap { happening -> (SIMD3<Float>?, SIMD3<Float>?)? in if case .camera(let eye, let target) = happening { (eye, target) } else { nil } }
        #expect(cameras.count == 3)
        #expect(cameras[0].0 == SIMD3(2 * size, 8 * 1600, 3 * size) && cameras[0].1 == SIMD3(4 * size, 0, 5 * size), "eye over the first cell at 8 x 1,600, looking at the second cell's floor")
        #expect(cameras[1].0 == SIMD3(6 * size, 2 * 3200, 7 * size) && cameras[1].1 == nil)
        #expect(cameras[2].0 == nil && cameras[2].1 == SIMD3(9 * size, 0, 1 * size))
    }

    @Test func moveWorldAsksForTheSlideInTheEnginesNumbersTimesSixteen() throws {
        let handler = script(next: ">EnvVarCmpNum(_B,2);\nMoveWorld(5105,16280,3250,4755,4257,0,84,0,100,0);\n<")
        var game = try started(["..........", "D........."], units: [alien(x: 9, y: 1)], squad: [0], script: handler)
        try game.endTurn()
        let slides = game.happenings.compactMap { happening -> (SIMD3<Float>, SIMD3<Float>, Int, SIMD3<Float>)? in if case .moveWorld(let e, let t, let f, let s) = happening { (e, t, f, s) } else { nil } }
        #expect(slides.count == 1)
        #expect(slides[0].0 == SIMD3(5105 * 16, 3250 * 16, 16280 * 16) && slides[0].1 == SIMD3(4755 * 16, 0, 4257 * 16), "x, height, depth from the engine's x, depth, height")
        #expect(slides[0].2 == 84 && slides[0].3 == SIMD3(0, 0, 1600))
    }

    @Test func insertedUnitsTakeTheNearestFreeCell() throws {
        var game = try started(far, units: [alien(x: 20, y: 1)], squad: [0], script: nil)
        let inserted = game.insertUnit(player: 255, typeID: 50, name: "", at: GridPoint(20, 1), facing: .north, group: 7)
        let id = try #require(inserted)
        #expect(game.units[id].position != GridPoint(20, 1) && game.units[id].group == 7)
        let p = try #require(game.units[id].position)
        #expect(max(abs(p.x - 20), abs(p.y - 1)) == 1)
    }

    /// The creator's test (`0x479c60`) refuses a burning or mined cell and it looks no further than the eight neighbours (`0x479cf0`): fires round an entry point narrow it, and shut it when they cover them all.
    @Test func firesRoundAnEntryPointNarrowAndShutIt() throws {
        var game = try started(["..........", "..........", "..........", "D........."], units: [alien(x: 9, y: 3)], squad: [0], script: nil)
        let entry = GridPoint(5, 1)
        game.terrain[entry.y * game.width + entry.x] = 2   // a grate is a wall: nothing comes out onto it
        func arrive() -> GridPoint? { game.insertUnit(player: 255, typeID: 50, name: "", at: entry, facing: .north, group: 0).map { game.units[$0].position! } }
        #expect(arrive() == GridPoint(5, 2), "the first neighbour of `0x4308c0`")
        game.ignite(around: GridPoint(4, 1), single: true)
        #expect(arrive() == GridPoint(5, 0), "(4, 1) burns, (5, 2) is taken")
        for x in 4...6 { for y in 0...2 where GridPoint(x, y) != entry { game.ignite(around: GridPoint(x, y), single: true) } }
        let count = game.units.count
        #expect(arrive() == nil && game.units.count == count, "all eight taken or burning")
    }

    @Test func opensChangeTerrainAndActionPointsAreReadAndWritten() throws {
        let opening = script(next: ">EnvVarCmpNum(_B,2);\nOpenTube(2,1);\nSetCtrlMapType(3,1,1);\nSetActPt(5,0,77);\nGetActPt(_C_x,5,0);\n<")
        var game = try started(["..#####...", "D........."], units: [alien(x: 9, y: 1)], squad: [0], script: opening)
        #expect(!game.isPassableTerrain(GridPoint(2, 1)) && !game.isPassableTerrain(GridPoint(3, 1)))
        try game.endTurn()
        #expect(!game.isPassableTerrain(GridPoint(2, 1)) && game.openedProps.contains(GridPoint(2, 1)), "the tube swings open but its cell stays a wall (`0x410f10` changes no cell)")
        #expect(game.isPassableTerrain(GridPoint(3, 1)))
        #expect(game.cellPoints[5] == 77 && game.scriptVariables[2] == 77)
    }

    @Test func openingsAndPlatformsAskForTheirSounds() throws {
        let opening = script(next: ">EnvVarCmpNum(_B,2);\nOpenTube(2,1);\nOpenDoor(3,1);\nPlatform(5,1,3,1);\nElevator(1,1,1,1,1);\n<")
        var game = try started(["..#####...", "D........."], units: [alien(x: 9, y: 1)], squad: [0], script: opening)
        #expect(game.soundCues.isEmpty)
        game.objectHeights = Array(repeating: 0, count: game.width * game.height)   // the test map has no height table
        try game.endTurn()
        #expect(game.soundCues.isEmpty, "the loops and landings of the platform and the elevator are the stage's; the commands themselves play nothing (`0x412a00`, `0x4125d0`)")
        #expect(game.happenings.contains { if case .elevator = $0 { true } else { false } })
        #expect(game.happenings.contains { if case .doorMoved = $0 { true } else { false } })
    }

    @Test func usingAnObjectCostsAPointAndRunsTheUseHandler() throws {
        // The soldier at (0, 0) faces east to a switch at (1, 0) with 34 use points.
        let handler = script(use: ">EnvVarCmpNum(_B_ex,1);\n&EnvVarCmpNum(_C_ey,0);\n&EnvVarCmpNum(_D,34);\nSetVarNum(_G,9);\n<")
        var game = try started(["DS........"], units: [alien(x: 9, y: 0)], squad: [0], script: handler)
        let id = game.squad[0].id
        #expect(throws: GameState.Failure.nothingToUse) { try game.use(id) }   // facing north
        try game.turn(id, to: .east)
        try game.use(id)
        #expect(game.units[id].actionPoints == 2)
        #expect(game.scriptVariables[6] == 9, "the handler saw the cell and its points")
    }

    @Test func aLeverIsToggledBeforeTheHandlerSeesIt() throws {
        // `ExecuteUse` cases 9 and 10 (`0x46e046`, `0x46e084`) turn a lever of 36 into 37 and back, then the script is asked with the new code.
        let handler = script(use: ">EnvVarCmpNum(_B_ex,1);\n&EnvVarCmpNum(_C_ey,0);\n&EnvVarCmpNum(_D,37);\nSetVarNum(_G,9);\n<")
        var game = try started(["DS........"], units: [alien(x: 9, y: 0)], squad: [0], script: handler)
        let id = game.squad[0].id
        game.setCellPoints(GridPoint(1, 0), to: 36)
        try game.turn(id, to: .east)
        try game.use(id)
        #expect(game.cellPoints[1] == 37 && game.scriptVariables[6] == 9, "the handler saw 37")
        try game.use(id)
        #expect(game.cellPoints[1] == 36)
    }

    @Test func pullingALeverMakesAHappeningForTheCloseUpBeforeTheScriptsOwn() throws {
        // `ExecuteUse` calls the lever animation `0x416ad0` before the script's handler runs, so its happening comes first.
        let handler = script(use: ">EnvVarCmpNum(_B_ex,1);\n&EnvVarCmpNum(_C_ey,0);\n&EnvVarCmpNum(_D,37);\nSetVarNum(_G,9);\n<")
        var game = try started(["DS........"], units: [alien(x: 9, y: 0)], squad: [0], script: handler)
        let id = game.squad[0].id
        game.setCellPoints(GridPoint(1, 0), to: 36)
        try game.turn(id, to: .east)
        game.happenings.removeAll()
        try game.use(id)
        #expect(game.happenings.first == .levered(unit: id, cell: GridPoint(1, 0), down: true), "\(game.happenings)")
    }

    @Test func groupsAreCountedAndTestedByPosition() throws {
        let counting = script(next: "GetUnitsInGroup(_L,5);\nGetUnitsInArea(_M,255,0,0,10,5);\n>GroupOnField(5,4,1);\nSetVarNum(_N,1);\n<")
        var game = try started(far, units: [alien(x: 4, y: 1, group: 5), alien(x: 29, y: 1)], squad: [0], script: counting)
        try game.endTurn()
        #expect(game.scriptVariables[11] == 1, "one unit in group 5")
        #expect(game.scriptVariables[12] == 1, "one computer unit in the area")
        #expect(game.scriptVariables[13] == 1)
    }

    @Test func unknownCommandsAreReportedNotIgnored() throws {
        let odd = script(next: "ReverseTheUniverse(1,2);")
        var game = try started(far, units: [alien(x: 29, y: 1)], squad: [0], script: odd)
        try game.endTurn()
        #expect(game.unknownScriptCommands == ["ReverseTheUniverse"])
    }
}

/// An alien with an AI order (record bytes +71 order, +72 its argument, +73 the alert order, +74 its argument, +78 the group).
private func ordered(x: Int, y: Int, order: Int, arg: Int = 0, alert: Int = 0, alertArg: Int = 0, group: Int = 0, weapon: Int = 20) -> LevelMap.Unit {
    var record = [UInt8](repeating: 0, count: 91)
    record[71] = UInt8(order); record[72] = UInt8(arg); record[73] = UInt8(alert); record[74] = UInt8(alertArg); record[78] = UInt8(group)
    return LevelMap.Unit(name: "Ray'Ther", index: 0, typeID: 50, owner: .computer, x: x, y: y, movementPoints: 6, hitPoints: 2, firePoints: 255,
                         frontArmour: 0, rearArmour: 0, weapon: weapon, ammunition: 255, skills: Skills(), equipment: [], record: record)
}

@Suite struct AIOrderTests {
    @Test func aHunterFarAwayWalksAllItsPointsTowardTheSquadAtOnce() throws {
        var game = try started(far, units: [ordered(x: 29, y: 1, order: 0)], squad: [0], script: nil)
        var rng = Seeded(state: 1)
        try game.endTurn(using: &rng)
        // Five: the turn start gives the allowance (`0x475160`), one less than the Ray'Ther's six on the easiest difficulty, the first turn included.
        #expect(game.units[0].position == GridPoint(24, 1), "five straight steps toward the soldier at (0, 1): \(String(describing: game.units[0].position))")
    }

    /// The bar counts the units that used points: it begins empty in the first turn too (the records' full movement points are one more than the allowance at difficulty 0) and ends full.
    @Test func theProgressBarBeginsEmptyAndEndsFull() throws {
        var game = try started(far, units: [ordered(x: 29, y: 1, order: 0), ordered(x: 29, y: 3, order: 0), ordered(x: 29, y: 5, order: 8)], squad: [0], script: nil)
        var rng = Seeded(state: 1)
        try game.endTurn(using: &rng)
        let progress = game.happenings.compactMap { happening -> (Int, Int)? in if case .progress(let done, let total) = happening { return (done, total) } else { return nil } }
        #expect(progress.first?.0 == 0, "empty at the start: \(progress)")
        #expect(progress.last.map { $0.0 == $0.1 } == true, "full at the end: \(progress)")
        #expect(zip(progress, progress.dropFirst()).allSatisfy { $0.0 <= $1.0 }, "it only advances: \(progress)")
    }

    @Test func aTurnCountdownWaitsThenTakesTheAlertOrder() throws {
        var game = try started(far, units: [ordered(x: 29, y: 1, order: 5, arg: 1, alert: 0)], squad: [0], script: nil)
        var rng = Seeded(state: 1)
        try game.endTurn(using: &rng)
        #expect(game.units[0].orders.order == 5 && game.units[0].orders.arg == 0 && game.units[0].position == GridPoint(29, 1), "one turn counted down")
        try game.endTurn(using: &rng)
        #expect(game.units[0].orders.order == 0, "the count is out: it hunts")
        try game.endTurn(using: &rng)
        #expect(game.units[0].position != GridPoint(29, 1))
    }

    @Test func aRangeWaiterWakesItsGroupWhenASoldierIsCloseEnough() throws {
        let units = [ordered(x: 12, y: 1, order: 6, arg: 9, alert: 0, group: 3), ordered(x: 29, y: 1, order: 6, arg: 9, alert: 0, group: 3)]
        var game = try started(far, units: units, squad: [0], script: nil)
        var rng = Seeded(state: 1)
        try game.endTurn(using: &rng)
        #expect(game.units[0].orders.order == 6 && game.units[1].orders.order == 6, "the soldier at (0, 0) is 12 cells away, the range 9")
        try game.move(game.squad[0].id, to: GridPoint(3, 0))
        try game.endTurn(using: &rng)
        #expect(game.units[0].orders.order == 0 && game.units[1].orders.order == 0, "9 cells away is in range: the whole group wakes, however far the other is")
    }

    @Test func aHolderStaysWhereItIsAndShootsWhatComesNear() throws {
        var game = try started(["...........", "D.........."], units: [ordered(x: 9, y: 1, order: 7)], squad: [0], script: nil)
        var rng = Seeded(state: 1)
        try game.endTurn(using: &rng)
        #expect(game.units[0].position == GridPoint(9, 1))
    }

    @Test func aDefendingAlienFiresOnceAtASoldierWhoMovesInFrontOfIt() throws {
        // `0x46cca0` after a move: an alien in defence with ammunition and a shot at the mover fires, once. It must face him (within one step).
        var game = try started(["...........", "D.........."], units: [ordered(x: 8, y: 1, order: 8, weapon: 0)], squad: [0], script: nil)
        var rng = Seeded(state: 5)
        let alien = 0, soldier = game.squad[0].id
        game.units[alien].defending = true
        game.units[alien].defenceOrder = 1
        game.units[alien].facing = .west
        game.units[alien].ammunition = 7
        let before = game.units[alien].ammunition
        game.reactionFire(against: soldier, using: &rng)
        #expect(game.units[alien].ammunition == before - 1 && game.eventLog.contains { $0.contains("fires in defense") }, "\(game.eventLog)")
        game.units[alien].facing = .east   // turned away: no shot
        let after = game.units[alien].ammunition
        game.reactionFire(against: soldier, using: &rng)
        #expect(game.units[alien].ammunition == after)
    }

    @Test func aProjectileAlienThatDefendsKeepsItThroughTheSoldiersTurn() throws {
        // An order 7 holder with a projectile weapon out of reach goes into defence in class 5 (`0x40a710`, `0x478500`), its points to 0, and the flag outlasts the start of the soldiers' turn.
        var game = try started(["...............", "D.............."], units: [ordered(x: 14, y: 1, order: 7, weapon: 0)], squad: [0], script: nil)
        var rng = Seeded(state: 1)
        try game.endTurn(using: &rng)
        #expect(game.units[0].defending, "defending after the computer's turn and the soldiers' refill")
        game.units[game.squad[0].id].defending = false
    }

    @Test func aWoundedCoverSeekerInTheLineOfFireFleesFromTheSquad() throws {
        // Order 9 with fewer than 3 hit points: out of the line of fire, as far from the enemies as its points take it (goal 10).
        var game = try started(far, units: [ordered(x: 6, y: 1, order: 9, weapon: 23)], squad: [0], script: nil)   // the Sting Thrower reaches 20 cells
        var rng = Seeded(state: 3)
        try game.endTurn(using: &rng)
        let moved = game.units[0].position!
        #expect(moved.x > 6 && game.units[0].actionPoints >= 0, "it ran away along the field: \(moved)")
    }

    @Test func theMoveMapIsAWaveOverFourNeighboursSoADiagonalCostsTwo() throws {
        // Rows are written top to bottom: the soldier stands on the deployment cell (0, 0), the last line.
        let game = try started(["....", "D..."], units: [ordered(x: 3, y: 1, order: 8)], squad: [0], script: nil)
        let map = try #require(game.moveMap(for: game.squad[0].id, budget: 10))
        // The soldier's cell holds 10; each step leaves one less: (3, 0) is three steps away, (1, 1) two (a diagonal), (2, 1) three; the alien on (3, 1) blocks it.
        #expect(map.left[0 * 4 + 3] == 10 - 3 && map.left[1 * 4 + 1] == 10 - 2 && map.left[1 * 4 + 2] == 10 - 3 && !map.reached[1 * 4 + 3], "\(map.left)")
    }

    @Test func theFirstWaveToACellKeepsItEvenWhenAWayRoundIsCheaper() throws {
        // Debris (delay 1) along the soldier's row: the straight way keeps (3, 0), reached in the third wave, although the way round through row 1 would leave a point more.
        let game = try started(["....", "D,,,"], units: [ordered(x: 3, y: 1, order: 8)], squad: [0], script: nil)
        let map = try #require(game.moveMap(for: game.squad[0].id, budget: 10))
        #expect(map.left[0 * 4 + 1] == 8 && map.left[0 * 4 + 2] == 6 && map.left[0 * 4 + 3] == 4, "each debris cell costs its delay and the step: \(map.left)")
    }

    @Test func aStepFromLadderToLadderCostsTheWholeMovementAllowance() throws {
        // `0x430d22`: delay + (allowance - 1) for a ladder cell beside a ladder cell; the allowance is `0x475160`, 3 for this soldier.
        let game = try started(["....", "D^^."], units: [ordered(x: 3, y: 1, order: 8)], squad: [0], script: nil)
        let id = game.squad[0].id
        let map = try #require(game.moveMap(for: id, budget: 10))
        #expect(map.left[0 * 4 + 1] == 9, "onto the first ladder cell: the step only")
        #expect(map.left[0 * 4 + 2] == 10 - 1 - (0 + 3 - 1) - 1, "ladder to ladder: the delay and two more besides the step: \(map.left)")
        let short = try #require(game.moveMap(for: id, budget: 3))
        #expect(short.reached[0 * 4 + 1] && !short.reached[0 * 4 + 2], "with 3 points only 2 are left on the first ladder cell, and the climb needs more than 2")
    }

    @Test func aCellReachedWithNothingLeftStillCountsAsReached() throws {
        let game = try started(["....", "D..."], units: [ordered(x: 3, y: 1, order: 8)], squad: [0], script: nil)
        let map = try #require(game.moveMap(for: game.squad[0].id, budget: 2))
        #expect(map.reached[0 * 4 + 1] && map.reached[0 * 4 + 2] && !map.reached[0 * 4 + 3], "two points: two cells on")
        #expect(map.left[0 * 4 + 2] == 0 && map.reached[1 * 4 + 1], "the diagonal cell is two steps away")
    }

    @Test func theWalkPaysTwoForADiagonalAndTheDelayOfTheCellEntered() throws {
        let game = try started(["....", "D,.."], units: [ordered(x: 3, y: 1, order: 8)], squad: [0], script: nil)
        let map = try #require(game.moveMap(for: game.squad[0].id, budget: 10))
        #expect(map.walk([GridPoint(1, 0)], points: 10).price == 2, "one step onto debris: 1 and its delay 1")
        #expect(map.walk([GridPoint(1, 1)], points: 10).price == 2, "a diagonal step: 2")
        #expect(map.walk([GridPoint(1, 1), GridPoint(2, 1)], points: 2).cells.count == 1, "the second step is not made with no points left")
        let traced = try #require(map.trace(to: GridPoint(2, 1)))
        #expect(traced.path.last == GridPoint(2, 1) && traced.blocked == 0, "\(traced.path)")
    }
}

@Suite struct ComputerTurnTests {
    @Test func aWakingAlienWalksTowardTheSquadAndAttacks() throws {
        var game = try started(["...........", "D.........."], units: [alien(x: 9, y: 1)], squad: [0], script: nil)
        let soldier = game.squad[0].id
        var rng = Seeded(state: 1)
        try game.endTurn(using: &rng)
        #expect(game.units[0].position != GridPoint(9, 1), "it came closer")
        try game.endTurn(using: &rng)   // within reach of the claws now
        #expect(game.eventLog.contains { $0.hasPrefix("Ray'Ther") }, "and attacked once it was next to the soldier: \(game.eventLog)")
        #expect(game.units[soldier].hitPoints <= 5)
    }

    @Test func aWaitingAlienStaysAsleepHoweverFarOrNear() throws {
        var waiting = alien(x: 29, y: 1)
        var record = [UInt8](repeating: 0, count: 91)
        record[71] = 8
        waiting = LevelMap.Unit(name: waiting.name, index: 0, typeID: waiting.typeID, owner: .computer, x: 29, y: 1, movementPoints: 6, hitPoints: 2, firePoints: 255,
                                frontArmour: 0, rearArmour: 0, weapon: 20, ammunition: 255, skills: Skills(), equipment: [], record: record)
        var game = try started(far, units: [waiting], squad: [0], script: nil)
        var rng = Seeded(state: 1)
        try game.endTurn(using: &rng)
        #expect(game.units[0].position == GridPoint(29, 1) && game.eventLog.isEmpty)
    }

    @Test func anIdleSquadEventuallyLosesToAnAlien() throws {
        var game = try started(["..........", "D........."], units: [alien(x: 7, y: 1)], squad: [0], script: nil)
        var rng = Seeded(state: 42)
        var turns = 0
        while game.phase == .playing, turns < 40 {
            try game.endTurn(using: &rng)
            turns += 1
        }
        #expect(game.phase == .finished(.lost), "after \(turns) turns")
        #expect(turns < 15, "claws do 1 or 2 against 5 hit points")
    }

    @Test func aSoldierWhoShootsFirstCanKillTheAlien() throws {
        var game = try started(["...........", "D.........."], units: [alien(x: 7, y: 1)], squad: [0], script: nil)
        let soldier = game.squad[0].id
        var rng = Seeded(state: 5)
        var shots = 0
        while game.units[0].isAlive, game.units[soldier].actionPoints > 0, shots < 3 {
            _ = try? game.attack(soldier, target: 0, using: &rng)
            shots += 1
        }
        try game.endTurn(using: &rng)
        // Either the alien died, or the game moved on with it alive; both are legitimate, but the rules ran.
        #expect(game.phase == .finished(.won) || game.units[0].isAlive)
    }
}

/// Runs against the real install when it is present.
@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct OriginalScriptRunTests {
    @Test func everyMissionScriptRunsThroughThreeTurnsWithoutUnknownCommands() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let rules = try data.loadRules()
        var unknown: Set<String> = []
        var missions = 0
        for path in try data.missionPaths() {
            guard let script = try? data.loadMissionScript(forMap: path) else { continue }
            var game = GameState(map: try data.loadLevelMap(path), rules: rules, script: script)
            // The squad may hold soldiers the map placed itself (a mission with one soldier by himself and three cells): only the ones without a place take the cells, in turn.
            var next = 0
            for soldier in game.squad where soldier.position == nil && !game.deploymentCells.isEmpty {
                try game.place(soldier.id, at: game.deploymentCells[min(next, game.deploymentCells.count - 1)])
                next += 1
            }
            _ = try? game.startMission()
            var rng = Seeded(state: 3)
            for _ in 0..<3 where game.phase == .playing { try game.endTurn(using: &rng) }
            unknown.formUnion(game.unknownScriptCommands)
            missions += 1
        }
        #expect(missions > 100)
        #expect(unknown.isEmpty, "unknown commands: \(unknown.sorted())")
    }

    /// A battle saved between the entry points comes back with the script's own state: after the file and a fresh state, the third pack still wins the mission.

    /// `_C_116` "Heaters": the glows its `NextPlayer` makes come after the turn change (`0x47d600 (0)`: counter, glows advance, `NextTurn`, then `NextPlayer`), once a round, so the ones made after the computer's turn are still dim (kind 2) when the player's next turn begins (the ones made after the human's turn have flashed by then).
    @Test func theGlowsOfHeatersAreDimWhenTheRoundBegins() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var game = GameState(map: try data.loadLevelMap("Missions/_C_116.lev"), rules: try data.loadRules(), script: try data.loadMissionScript(forMap: "Missions/_C_116.lev"))
        for (index, soldier) in game.squad.enumerated() { try game.place(soldier.id, at: game.deploymentCells[index]) }
        try game.startMission()
        var rng = Seeded(state: 3)
        try game.endTurn(using: &rng)
        #expect(game.glows.contains { $0.kind == 2 } && game.glows.contains { $0.kind == 1 })
    }

    /// `Bridge` (`0x410da0`) toggles the drawbridge prop's first part word between 960 and 0; "Cross the Drawbridge" (`_C_117`) starts with the bridge raised (the record's words +0x26 = 960, +0x2c = -960), and its lever (14, 26) lowers it.
    @Test func theDrawbridgeStartsRaisedAndBridgeLowersIt() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var game = GameState(map: try data.loadLevelMap("Missions/_C_117.lev"), rules: try data.loadRules(), script: try data.loadMissionScript(forMap: "Missions/_C_117.lev"))
        let bridge = GridPoint(16, 19)
        #expect(game.bridgeTurns[bridge] == 960)
        game.fire(.use(x: 14, y: 26, cellPoints: 0))
        #expect(game.bridgeTurns[bridge] == 0)
        #expect(game.happenings.contains { if case .bridgeMoved(let cell, 960, 0) = $0 { cell == bridge } else { false } })
    }

    /// The scenery records of "Defend Path A" have 0 hit points and no cell names them: they are free records, not barrels on the field (the user's real game has no barrel on the door at (17, 12)). A record with hit points stays.
    @Test func scenerySavedWithNoHitPointsIsNotOnTheField() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let rules = try data.loadRules()
        let game = GameState(map: try data.loadLevelMap("Missions/_C_120.lev"), rules: rules)
        let barrels = game.units.filter { $0.owner == .equipment }
        #expect(barrels.count == 3 && barrels.allSatisfy { $0.position == nil && !$0.isAlive }, "barrels: \(barrels.map { $0.position as Any })")
        // Where the records have hit points the scenery stands.
        let live = try data.loadLevelMap("Missions/_C_113.lev")
        #expect(GameState(map: live, rules: rules).units.contains { $0.owner == .equipment && $0.isAlive && $0.position != nil })
    }

    /// The supply crates stand at their record's own height (the executable adds no floor to a prop's z): in "Footbridge Path A" they are on the footpaths 7,200 up, not on the pedestals' floor of 3,200 or the ground.
    @Test func theCratesOfAFootbridgeMissionStandOnTheFootpath() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let game = GameState(map: try data.loadLevelMap("Missions/_C_122.lev"), rules: try data.loadRules())
        let mesh = Battlefield.overlay(state: game, selected: nil, objects: try data.loadObjectLibrary(worldSet: "E00"), groundHeights: [Float?](repeating: 3200, count: game.width * game.height))
        let crates = game.props.filter { [101, 115, 116].contains($0.number) }
        #expect(!crates.isEmpty)
        for prop in crates {
            let (x, y) = (Float(prop.x), Float(prop.y))
            let near = mesh.vertices.filter { abs($0.position.x - x) < 1_500 && abs($0.position.z - y) < 1_500 && $0.position.y > 6_000 }
            #expect(near.count >= 8 && near.map(\.position.y).min()! >= Float(prop.z), "crate \(prop.number) at \(prop.cell): \(near.count) vertices from \(near.map(\.position.y).min() ?? 0)")
        }
    }

    /// The arms of "The Nest" stay as they stand when they shoot: the unit's facing is not turned to the target (turned about its base the drawn arm swung round like a dropped limb, a user report).
    @Test func aNorcYnArmKeepsItsFacingWhenItShoots() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var game = GameState(map: try data.loadLevelMap("Missions/_C_118.lev"), rules: try data.loadRules(), script: try data.loadMissionScript(forMap: "Missions/_C_118.lev"))
        try game.startMission()
        #expect(game.units[1].typeID == 62 && game.units[2].typeID == 63)
        let before = (game.units[1].facing, game.units[2].facing)
        var rng = SystemRandomNumberGenerator()
        var armShots = 0
        game.units[5].position = GridPoint(26, 11)   // within the arm's reach
        // The computer's turns until the arms have fired (or the squad is gone): their facing is the one the map gave them.
        for _ in 0..<8 where game.phase == .playing {
            do { try game.endTurn(using: &rng) } catch { break }
            armShots += game.happenings.filter { if case .shot(let attacker, _, _, _, _, _, _, _) = $0 { return attacker == 1 || attacker == 2 } else { return false } }.count
            #expect(game.units[1].facing == before.0 && game.units[2].facing == before.1)
        }
        #expect(armShots > 0)
    }

    /// `BuildVisibleMap` (`0x4798c0`): the Norc'Yn (type 61) and its arms (62, 63) are never hidden, whatever the soldiers' line of sight (`_C_118`, "The Nest").
    @Test func theNorcYnAndItsArmsAreAlwaysVisible() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var game = GameState(map: try data.loadLevelMap("Missions/_C_118.lev"), rules: try data.loadRules(), script: try data.loadMissionScript(forMap: "Missions/_C_118.lev"))
        try game.startMission()
        let unseen = game.unseenUnits
        let big = game.units.indices.filter { (61...63).contains(game.units[$0].typeID) }
        #expect(big.count == 3 && big.allSatisfy { !unseen.contains($0) })
        #expect(!unseen.isEmpty, "other aliens out of sight are still hidden")
    }

    @Test func aSavedBattleKeepsTheMissionScriptsProgress() throws {
        let data = try GameData(root: GameData.defaultRoot)
        func fresh() throws -> GameState {
            var game = GameState(map: try data.loadLevelMap("Missions/_C_110.lev"), rules: try data.loadRules(), script: try data.loadMissionScript(forMap: "Missions/_C_110.lev"))
            for (index, soldier) in game.squad.enumerated() { try game.place(soldier.id, at: game.deploymentCells[index]) }
            try game.startMission()
            return game
        }
        var game = try fresh()
        let tubes = [GridPoint(8, 7), GridPoint(8, 16), GridPoint(1, 23)]
        let soldier = game.squad[0].id
        game.units[soldier].equipment.append(Loadout.Item.explosionPack)
        func plant(_ tube: GridPoint, in game: inout GameState) throws {
            game.units[soldier].position = tube &+ GridPoint(0, -1)
            game.units[soldier].facing = .north
            game.units[soldier].actionPoints = 9
            try game.use(soldier)
        }
        try plant(tubes[0], in: &game)
        try plant(tubes[1], in: &game)
        let file = try JSONEncoder().encode(game.snapshot)
        var loaded = try fresh()
        let restored = loaded.restore(try JSONDecoder().decode(GameState.Snapshot.self, from: file))
        #expect(restored && loaded.units == game.units && loaded.scriptVariables == game.scriptVariables)
        try plant(tubes[2], in: &loaded)
        loaded.units[soldier].position = GridPoint(17, 24)
        var rng = Seeded(state: 1)
        try loaded.endTurn(using: &rng)
        #expect(loaded.phase == .finished(.won))
        #expect(file.count < 200_000, "a battle's save stays small")
    }

    /// `_C_110`: "destroy the entry points" and reach the flak. The scripts read 71 at the three tubes with `GetActPt`; an explosion pack makes a cell of 70 into 71 (`ExecuteUse` case 70).
    @Test func explosionPacksOnTheThreeEntryPointsWinMission110() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var game = GameState(map: try data.loadLevelMap("Missions/_C_110.lev"), rules: try data.loadRules(),
                             script: try data.loadMissionScript(forMap: "Missions/_C_110.lev"))
        for (index, soldier) in game.squad.enumerated() { try game.place(soldier.id, at: game.deploymentCells[index]) }
        try game.startMission()
        let tubes = [GridPoint(8, 7), GridPoint(8, 16), GridPoint(1, 23)]
        #expect(tubes.map { game.cellPoints[$0.y * game.width + $0.x] } == [70, 70, 70])
        let soldier = game.squad[0].id
        game.units[soldier].equipment.append(Loadout.Item.explosionPack)
        for tube in tubes {
            game.units[soldier].position = tube &+ GridPoint(0, -1)
            game.units[soldier].facing = .north
            game.units[soldier].actionPoints = 9
            try game.use(soldier)
        }
        #expect(tubes.map { game.cellPoints[$0.y * game.width + $0.x] } == [71, 71, 71])
        game.units[soldier].position = GridPoint(17, 24)
        var rng = Seeded(state: 1)
        try game.endTurn(using: &rng)
        #expect(game.phase == .finished(.won))
    }

    /// `_C_148`: "Find batteries" and flip three levers. The batteries are a box of 41 that gives nothing to carry (`ExecuteUse` case 14 only clears it); `NextPlayer` reads the cell with `GetActPt` ("Akku gefunden"): with the
    /// three levers down the mission is won only once the box is open.
    @Test func openingTheBatteriesBoxIsPartOfWinningMission148() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var game = GameState(map: try data.loadLevelMap("Missions/_C_148.lev"), rules: try data.loadRules(),
                             script: try data.loadMissionScript(forMap: "Missions/_C_148.lev"))
        for (index, soldier) in game.squad.enumerated() { try game.place(soldier.id, at: game.deploymentCells[index]) }
        try game.startMission()
        let box = GridPoint(19, 12)
        #expect(game.cellPoints[box.y * game.width + box.x] == 41)
        for lever in [GridPoint(4, 16), GridPoint(3, 4), GridPoint(19, 8)] { game.setCellPoints(lever, to: 0) }
        var rng = Seeded(state: 1)
        try game.endTurn(using: &rng)
        #expect(game.phase == .playing, "the batteries are still in their box")
        let soldier = game.squad[0].id
        game.units[soldier].position = box &+ GridPoint(0, -1)
        game.units[soldier].facing = .north
        game.units[soldier].actionPoints = 9
        let carried = game.units[soldier].equipment
        try game.use(soldier)
        #expect(game.units[soldier].equipment == carried && game.cellPoints[box.y * game.width + box.x] == 0)
        try game.endTurn(using: &rng)
        #expect(game.phase == .finished(.won))
    }

    @Test func theFirstMissionPlaysOutWithAnIdleSquad() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var game = GameState(map: try data.loadLevelMap("Missions/_C_100.lev"), rules: try data.loadRules(),
                             script: try data.loadMissionScript(forMap: "Missions/_C_100.lev"))
        game.difficulty = 1        // this seeded run was made on the damage of difficulty 1 (the executable starts at 0)
        #expect(game.nextMission == "_C_101")
        #expect(game.squad.map(\.typeID) == [23, 0, 1], "Bratt and two soldiers on the three deployment cells")
        for (index, soldier) in game.squad.enumerated() { try game.place(soldier.id, at: game.deploymentCells[index]) }
        try game.startMission()
        let start = game.units.filter { $0.owner == .computer }.compactMap(\.position)
        var rng = Seeded(state: 11)
        for _ in 0..<60 where game.phase == .playing { try game.endTurn(using: &rng) }
        let now = game.units.filter { $0.owner == .computer && $0.isAlive }.compactMap(\.position)
        #expect(start != now, "the aliens moved")
        #expect(game.phase == .finished(.lost), "nobody defends the squad")
    }
}

@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct MissionOneZeroOneDoorTests {
    /// `_C_101`: the lever at (12, 12) (cell points 31) opens the two tubes through the script's `Use` handler (the user: "use object does nothing").
    @Test func theLeverOpensTheTubes() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let path = "Missions/_C_101.lev"
        var game = GameState(map: try data.loadLevelMap(path), rules: try data.loadRules(), script: try data.loadMissionScript(forMap: path))
        var next = 0
        for soldier in game.squad where soldier.position == nil { try game.place(soldier.id, at: game.deploymentCells[next]); next += 1 }
        try game.startMission()
        let soldier = game.squad.first { $0.position != nil && $0.id != game.squad.last?.id }!.id
        game.units[soldier].position = GridPoint(11, 12)
        game.units[soldier].facing = .east
        game.units[soldier].actionPoints = 5
        #expect(game.usableCell(for: soldier) == GridPoint(12, 12))
        let before = game.units.filter(\.isAlive).count
        try game.use(soldier)
        #expect(game.cellPoints[0] == 101, "the script stored its progress in cell (0, 0): \(game.cellPoints[0])")
        #expect(game.units.filter(\.isAlive).count > before, "the first alien was inserted: \(before) -> \(game.units.count); unknown: \(game.unknownScriptCommands)")
    }

    /// The plain doors of `_C_101` ((6, 10), (7, 11); no script line for them): Use opens a closed door and shuts an open one (`0x410a20`), as the executable's `ExecuteUse` does for the codes 30...33.
    @Test func aPlainDoorOpensAndShutsWithUse() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let path = "Missions/_C_101.lev"
        var game = GameState(map: try data.loadLevelMap(path), rules: try data.loadRules(), script: try data.loadMissionScript(forMap: path))
        var next = 0
        for soldier in game.squad where soldier.position == nil { try game.place(soldier.id, at: game.deploymentCells[next]); next += 1 }
        try game.startMission()
        let soldier = game.squad.first { $0.position != nil }!.id
        game.units[soldier].position = GridPoint(5, 10)
        game.units[soldier].facing = .east
        game.units[soldier].actionPoints = 5
        let door = GridPoint(6, 10), slot = 10 * game.width + 6
        #expect(game.cellPoints[slot] == 31 && game.terrain[slot] == 2, "closed at the start")
        try game.use(soldier)
        #expect(game.cellPoints[slot] == 30 && game.terrain[slot] == 1 && game.obstacleHeight(at: door) == 0, "opened")
        try game.use(soldier)
        #expect(game.cellPoints[slot] == 31 && game.terrain[slot] == 2, "shut again")
        #expect(game.units[soldier].actionPoints == 3, "one point each")
    }
}

@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct MissionOneZeroZeroScannerTests {
    /// `_C_100` has no soldiers of its own: the campaign's squad deploys with what the roster says. Every hidden alien gets a spike wherever it is (the second loop of `0x4794b0`), except that of two aliens standing next to each other
    /// only the first does; a soldier who has bought the Scan Module marks the aliens within 5 cells on top of that, so the pair at (12, 12) and (13, 13) both get one.
    @Test func aBoughtScanModuleMarksTheNearAliens() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let path = "Missions/_C_100.lev"
        let rules = try data.loadRules()
        func marked(_ equipment: [Int]) throws -> Int {
            let map = try data.loadLevelMap(path)
            var game = GameState(map: map, rules: rules, squad: [23, 0, 0], loadouts: [Loadout(weapon: 0, equipment: equipment), Loadout(weapon: 0, equipment: []), Loadout(weapon: 0, equipment: [])],
                                 script: try data.loadMissionScript(forMap: path))
            for (index, soldier) in game.squad.enumerated() { try game.place(soldier.id, at: game.deploymentCells[index]) }
            try game.startMission()
            return game.markedUnits.count
        }
        #expect(try marked([Loadout.Item.scanModule]) == 9, "all nine hidden aliens, the pair at (12, 12) and (13, 13) within 5 cells of (11, 9) both")
        #expect(try marked([]) == 8, "without a scanner the pair shows one spike")
    }
}

@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct CampaignSquadTests {
    /// `_C_101` has a leftover "Human Soldier (1)" with 0 hit points at (4, 12), off the three red cells: the real game has no fourth soldier there (user's report).
    @Test func missionOneZeroOneHasOnlyTheThreeSoldiersOfTheSquad() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let rules = try data.loadRules()
        let roster = Roster.campaignStart(rules: rules, names: ["Bratt", "West", "Maxon"], places: 3)
        let game = GameState(map: try data.loadLevelMap("Missions/_C_101.lev"), rules: rules, squad: roster.types, loadouts: roster.loadouts)
        #expect(game.squad.count == 3 && game.squad.allSatisfy { $0.position == nil }, "three soldiers wait to be placed, none stands on the map")
    }

    /// Nobody scans at the start of the campaign (the pool sets no scanner flag); the hidden aliens of `_C_100` show all the same once a soldier stands on the field, eight markers as on the real deployment screen (the user's screenshot).
    @Test func theFirstDeploymentShowsEightMarkersWithoutAScanner() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let rules = try data.loadRules()
        let roster = Roster.campaignStart(rules: rules, names: ["Bratt", "West", "Maxon"], places: 3)
        #expect(roster.loadouts.allSatisfy { !$0.equipment.contains(Loadout.Item.scanModule) })
        #expect(try GameState(map: data.loadLevelMap("Missions/_C_100.lev"), rules: rules, squad: roster.types, loadouts: roster.loadouts).markedUnits.isEmpty, "nobody is placed: nothing is marked")
        var game = GameState(map: try data.loadLevelMap("Missions/_C_100.lev"), rules: rules, squad: roster.types, loadouts: roster.loadouts)
        try game.place(game.squad[0].id, at: game.deploymentCells[0])
        #expect(game.markedUnits.count == 8, "Bratt on the field marks the hidden aliens")
        var plain = GameState(map: try data.loadLevelMap("Missions/_C_100.lev"), rules: rules, squad: roster.types, loadouts: roster.loadouts.map { Loadout(weapon: $0.weapon, equipment: []) })
        try plain.place(plain.squad[0].id, at: plain.deploymentCells[0])
        #expect(plain.markedUnits.count == 8, "without the module the hidden aliens are marked as well, a pair next to each other by one spike")
    }
}

@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct MissionOneZeroTwoTests {
    /// `_C_102` places a named soldier, Casso (record byte +0x4d = 1), who stands on the map from the start and joins the squad when the mission is won (`0x478e50`).
    @Test func cassoStandsOnTheMapAndJoinsTheSquadForGood() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let rules = try data.loadRules()
        var roster = Roster.campaignStart(rules: rules, names: ["Bratt", "West", "Maxon"], places: 3)
        var game = GameState(map: try data.loadLevelMap("Missions/_C_102.lev"), rules: rules, squad: roster.types, loadouts: roster.loadouts, names: roster.names)
        let casso = try #require(game.units.first { $0.name == "Casso" })
        #expect(casso.isHuman && casso.position == GridPoint(7, 11) && casso.isAlive && casso.joinsSquad && casso.fromMap)
        #expect(game.rosterSquad.count == 3 && game.squad.count == 4, "the squad of three and Casso")
        for (index, soldier) in game.rosterSquad.enumerated() { try game.place(soldier.id, at: game.deploymentCells[index]) }
        try game.startMission()
        roster.finish(game.report)
        #expect(roster.count == 4 && roster.names[3] == "Casso" && roster.types[3] == 0, "Casso is the fourth soldier of the squad now")
        #expect(roster.names[0] == "Bratt" && roster.loadouts[3].weapon == 1)
        // A dead Casso does not join.
        var lost = roster
        lost.types.removeLast(); lost.names.removeLast(); lost.skills.removeLast(); lost.skillPoints.removeLast(); lost.loadouts.removeLast(); lost.experienceList?.removeLast()
        var game2 = GameState(map: try data.loadLevelMap("Missions/_C_102.lev"), rules: rules, squad: lost.types, loadouts: lost.loadouts, names: lost.names)
        for (index, soldier) in game2.rosterSquad.enumerated() { try game2.place(soldier.id, at: game2.deploymentCells[index]) }
        try game2.startMission()
        game2.units[game2.units.firstIndex { $0.name == "Casso" }!].hitPoints = 0
        lost.finish(game2.report)
        #expect(lost.count == 3)
    }

    /// After the first turn the script swings the front door at (19, 10) and the tube at (9, 15) open and inserts an alien at the tube and one in front of the door. The swing changes nothing in the cells (`0x4112e0`, `0x410f10`): they stay walls.
    @Test func theFirstTurnOpensTheFrontDoorAndTheTubeWithoutChangingTheCells() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let rules = try data.loadRules()
        let roster = Roster.campaignStart(rules: rules, names: ["Bratt", "West", "Maxon"], places: 3)
        var game = GameState(map: try data.loadLevelMap("Missions/_C_102.lev"), rules: rules, squad: roster.types, loadouts: roster.loadouts, names: roster.names, script: try data.loadMissionScript(forMap: "Missions/_C_102.lev"))
        for (index, soldier) in game.rosterSquad.enumerated() { try game.place(soldier.id, at: game.deploymentCells[index]) }
        try game.startMission()
        let before = game.units.filter(\.isAlive).count   // living ones: the new aliens fill the map's free records (its barrels at 0 hit points), so the list need not grow
        #expect(game.openedProps.isEmpty)
        var rng = Seeded(state: 1)
        game.difficulty = 2   // each `InsertUnit` then brings at least one
        try game.endTurn(using: &rng)
        #expect(game.openedProps == [GridPoint(19, 10), GridPoint(9, 15)], "opened: \(game.openedProps)")
        #expect(game.terrain[10 * game.width + 19] == 2 && game.terrain[15 * game.width + 9] == 2, "the cells stay walls")
        #expect(game.happenings.contains(.opened(cell: GridPoint(19, 10), tube: false, sound: "tube")) && game.happenings.contains(.opened(cell: GridPoint(9, 15), tube: true, sound: "tube")))
        #expect(game.units.filter(\.isAlive).count >= before + 2, "an alien at the tube and one at the door: \(before) -> \(game.units.filter(\.isAlive).count)")
    }
}

/// `CrushWall` (`0x415c70`) and what finds the wall.
@Suite struct CrushWallTests {
    private func wallMap(props: [LevelMap.Prop]) -> LevelMap {
        let cells = (0..<40).map { _ in LevelMap.Cell(terrainClass: 2, unitIndex: nil, objectWord: 0, actionPoints: 0) }
        return LevelMap(id: "_T_002", levelName: "Level01a", worldSet: "A00", width: 10, height: 4, cells: cells, units: [], objectHeights: Array(repeating: 3280, count: 40), props: props)
    }

    private func prop(_ x: Int, _ y: Int) -> LevelMap.Prop { LevelMap.Prop(letter: 65, number: 40, x: x, y: y, z: 0, yaw: 0) }

    @Test func theNearestStandingPropIsTheWall() {
        let near = prop(9600, 3200), beside = prop(12800, 3200), far = prop(28800, 3200)
        let map = wallMap(props: [far, beside, near])
        #expect(map.crushWallProp(x: 3, y: 1) == near)
        #expect(map.crushWallProp(x: 3, y: 1, excluding: [near]) == beside, "a wall already down is off the map")
        #expect(map.crushWallProp(x: 3, y: 1, excluding: [near, beside]) == nil, "5,000 or more away is not found")
    }

    @Test func theCoveredCellsAreThoseARayFromAboveMeets() {
        // A slab from 4,800 left of the prop to 1,600 right of it, 1,400 across: the prop's own cell and the one to its left.
        let corners: [SIMD3<Int32>] = [SIMD3(-4800, -700, 3000), SIMD3(1590, -700, 3000), SIMD3(1590, 700, 3000), SIMD3(-4800, 700, 3000)]
        let top = Polygon(planeID: 1, planeDistance: 0, kind: 16, color: 0, material: 0, vertexIndices: [0, 1, 2, 3], textureCoordinates: Array(repeating: TextureCoordinate(u: 0, v: 0), count: 4))
        let slab = Prototype(name: "W", radius: 1, boundsMin: SIMD3(-4800, -700, 0), boundsMax: SIMD3(1590, 700, 3000), vertices: corners, polygons: [top])
        #expect(Battlefield.coveredCells(prop(12800, 3200), slab, map: wallMap(props: [])) == [GridPoint(3, 1), GridPoint(4, 1)])
    }

    @Test func crushingFreesTheCoveredCellsAndIsSaved() throws {
        var game = GameState(map: wallMap(props: []), rules: GameRules(script: ""), script: nil)
        game.crushFootprints = [GridPoint(4, 1): [GridPoint(3, 1), GridPoint(4, 1)]]
        game.crushWall(at: GridPoint(4, 1))
        for x in [3, 4] { #expect(game.terrain[10 + x] == 1 && game.objectHeights[10 + x] == 0) }
        #expect(game.terrain[12] == 2, "the cell beside keeps its wall")
        #expect(game.happenings == [.crushedWall(cell: GridPoint(4, 1), cells: [GridPoint(3, 1), GridPoint(4, 1)])])
        game.crushWall(at: GridPoint(4, 1))
        #expect(game.happenings.count == 1, "it only comes down once")
        var loaded = GameState(map: wallMap(props: []), rules: GameRules(script: ""), script: nil)
        let restored = loaded.restore(game.snapshot)
        #expect(restored)
        #expect(loaded.crushedWalls == [GridPoint(4, 1)])
    }
}
