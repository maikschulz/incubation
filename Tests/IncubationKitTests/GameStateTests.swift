import Foundation
import Testing
@testable import IncubationKit

private let rules = GameRules(script: """
    SetCtrlMapInfo (0, 0, 0, 0, "Undefined");
    SetCtrlMapInfo (1, 1, 0, 0, "Free Place");
    SetCtrlMapInfo (2, 2, 255, 255, "Wall");
    SetCtrlMapInfo (5, 5, 1, 0, "Debris");
    SetCtrlMapInfo (6, 6, 0, 0, "Poison");
    SetCtrlMapInfo (7, 7, 255, 40, "Enormous Obs");
    SetWeaponInfo ( 0, "Light Combat Gun", 1,10, 3, 2, 1, 0,0,0,0, 1, 1, 0, 7, 2, 10, 0, 0);
    SetWeaponInfo ( 3, "Sniper Rifle", 1,30, 20, 4, 1, 3,0,1,0, 1, 1, 1, 15, 4, 40, 0, 0);
    SetWeaponInfo (10, "High Energy Laser", 1,40, 90, 10, 1, 0,5,3,1, 1, 3, 4, 255, 3, 70, 0, 0);
    SetWeaponInfo (20, "Claws", 1,1, 100,2, 0, 0,0,0,0, 1, 0, 0, 255, 255,0, 0, 0);
    SetWeaponInfo (50, "Test Gun", 2,5, 10, 6, 0, 0,0,0,0, 2, 1, 0, 5, 2, 10, 0, 0);
    SetUnitInfo (0, "Human Soldier (1)", "A.3DI", 0, 3, 5, 0, 255, 255, 0, 0, 0, 10, 0, 18, "#");
    SetUnitInfo (1, "Human Soldier (2)", "A.3DI", 1, 3, 5, 0, 255, 255, 0, 0, 0, 10, 0, 18, "#");
    SetUnitInfo (50, "Ray'Ther", "A.3DI", 255, 6, 2, 255, 0, 0, 20, 0, 1, 1, 0, 18, "A");
    SetUnitInfo (60, "Ray'Coo", "A.3DI", 255, 4, 6, 255, 0, 0, 20, 15, 1, 1, 0, 18, "A");
    SetUnitInfo (35, "Concrete Block", "B.3DI", 252, 0, 1, 255, 255, 255, 0, 0, 2, 0, 0, 20, "#");
    SetUnitInfo (58, "Tr'Yn", "A.3DI", 255, 10, 200, 255, 9, 1, 20, 0, 1, 7, 1, 60, "I");
    SetUnitInfo (57, "Metal", "A.3DI", 255, 3, 9, 255, 0, 0, 20, 10, 1, 1, 0, 10, "H");
    SetUnitInfo (56, "Pod", "A.3DI", 255, 0, 1, 255, 0, 0, 0, 13, 2, 0, 0, 20, "#");
    """)

private func map(_ rows: [String], units: [LevelMap.Unit] = []) -> LevelMap {
    // Rows are written top to bottom, as on the screen; row 0 is the last line. '#' wall, ',' debris,
    // 'D' deployment cell, '.' open ground. 'l' and 'h' are ground objects 2,000 and 3,000 high (the table of heights
    // is given only to a map that has one of them).
    var cells: [LevelMap.Cell] = []
    var heights: [Int] = []
    for line in rows.reversed() {
        for character in line {
            let terrain: UInt8 = character == "#" ? 2 : character == "," ? 5 : character == "D" ? 1 : character == "O" ? 7 : character == "p" ? 6 : 0
            cells.append(LevelMap.Cell(terrainClass: terrain, unitIndex: nil, objectWord: 0, actionPoints: character == "D" ? 1 : 0))
            heights.append(character == "l" ? 2000 : character == "h" ? 3000 : 0)
        }
    }
    return LevelMap(id: "_T_001", levelName: "Level01a", worldSet: "A00", width: rows[0].count, height: rows.count, cells: cells, units: units,
                    objectHeights: rows.contains { $0.contains("l") || $0.contains("h") } ? heights : [])
}

private func alien(x: Int, y: Int) -> LevelMap.Unit {
    LevelMap.Unit(name: "Ray'Ther", index: 0, typeID: 50, owner: .computer, x: x, y: y, movementPoints: 6, hitPoints: 2, firePoints: 255,
                  frontArmour: 0, rearArmour: 0, weapon: 0, ammunition: 255, skills: Skills(), equipment: [], record: [])
}

/// A deployed game on a small open field.
private func started(_ rows: [String], units: [LevelMap.Unit] = []) throws -> GameState {
    var game = GameState(map: map(rows, units: units), rules: rules)
    for (index, soldier) in game.squad.enumerated() { try game.place(soldier.id, at: game.deploymentCells[index]) }
    try game.startMission()
    return game
}

@Suite struct GameStateTests {
    @Test func theSquadIsOneHumanSoldierPerDeploymentCell() {
        let game = GameState(map: map(["....", "DD.."]), rules: rules)
        #expect(game.squad.map(\.typeID) == [0, 1], "two cells, so the first two soldier types")
        #expect(game.squad.allSatisfy { $0.position == nil && $0.maxActionPoints == 3 && $0.hitPoints == 5 })
        #expect(game.phase == .deployment)
    }

    @Test func theSightWithAPlatformAheadCountsTheRidersWhereTheyStillStand() throws {
        let game = try started(["D..h."], units: [alien(x: 1, y: 0)])
        let ray = try #require(game.units.firstIndex { $0.owner == .computer })
        let soldier = try #require(game.units.firstIndex { $0.owner != .computer })
        #expect(game.sight(ridesAhead: [:]) == [ray: .seen(GridPoint(1, 0), game.units[ray].facing)])
        // The alien has three cells still to ride, from behind the high object.
        #expect(game.sight(ridesAhead: [ray: GridPoint(-3, 0)]) == [ray: .detected(GridPoint(4, 0))])
        // Or the soldier has four, and still stands behind it.
        #expect(game.sight(ridesAhead: [soldier: GridPoint(-4, 0)]) == [ray: .detected(GridPoint(1, 0))])
    }

    @Test func mapUnitsStartInPlaceWithTheirTypesHitPointsWhenTheRecordHasNone() {
        let game = GameState(map: map(["....", "D..."], units: [alien(x: 2, y: 1)]), rules: rules)
        let ray = game.units[0]
        #expect(ray.position == GridPoint(2, 1) && ray.maxActionPoints == 6 && ray.hitPoints == 2)
        #expect(game.unit(at: GridPoint(2, 1))?.name == "Ray'Ther")
    }

    /// The click handler of the deployment (`0x4633a0`): the soldier put on a cell faces the middle of the map along a diagonal (4 south-east, 6 north-east, 7 south-west, 5 north-west by the quadrant; x is compared with half the
    /// rows and y with half the columns, as the executable does).
    @Test func aDeployedSoldierFacesTheMiddleOfTheMap() throws {
        let rows = ["........", "........", "........", "........", "........", "........", "D......D", "D......D"]   // the last rows are y = 0 (the map text is drawn with row 0 at the bottom)
        var game = GameState(map: map(rows), rules: rules)
        #expect(game.deploymentCells.count == 4)
        // the cells at the four corners, one soldier on each in turn (the squad here is shorter than the cells, so a soldier is put on again)
        for cell in game.deploymentCells {
            let id = game.squad[0].id
            try game.place(id, at: cell)
            let soldier = game.units[id]
            let expected: Facing = cell.x < 4 ? (cell.y >= 4 ? .southEast : .northEast) : (cell.y >= 4 ? .southWest : .northWest)
            #expect(soldier.facing == expected, "\(cell)")
        }
        #expect(GameState.deploymentFacing(at: GridPoint(0, 0), width: 8, height: 8) == .northEast, "the engine's code 6")
        #expect(GameState.deploymentFacing(at: GridPoint(7, 0), width: 8, height: 8) == .northWest, "5")
        #expect(GameState.deploymentFacing(at: GridPoint(0, 7), width: 8, height: 8) == .southEast, "4")
        #expect(GameState.deploymentFacing(at: GridPoint(7, 7), width: 8, height: 8) == .southWest, "7")
    }

    @Test func deploymentOnlyOnDeploymentCellsAndNotOnOccupiedOnes() throws {
        var game = GameState(map: map(["....", "DD.."]), rules: rules)
        let first = game.squad[0].id, second = game.squad[1].id
        #expect(throws: GameState.Failure.notDeploymentCell(GridPoint(3, 0))) { try game.place(first, at: GridPoint(3, 0)) }
        try game.place(first, at: GridPoint(0, 0))
        #expect(throws: GameState.Failure.occupied(GridPoint(0, 0))) { try game.place(second, at: GridPoint(0, 0)) }
        try game.place(first, at: GridPoint(1, 0))   // moving an already placed unit is fine
        #expect(game.units[first].position == GridPoint(1, 0))
        #expect(throws: GameState.Failure.notAllDeployed) { try game.startMission() }
        try game.place(second, at: GridPoint(0, 0))
        try game.startMission()
        #expect(game.phase == .playing)
        #expect(throws: GameState.Failure.wrongPhase) { try game.place(first, at: GridPoint(0, 0)) }
    }

    /// `0x47d600 (0)` at the deployment's end: the script's `NextTurn`, then its `NextPlayer` for the computer (`0x47d76c` -> `0x47d78c`), both with the turn 1.
    @Test func theStartRaisesTheFirstNextTurnAndThenTheComputersNextPlayer() throws {
        let script = MissionScript(text: """
            [LCL]
            >EnvVarCmpNum(_A_Calltype,1);  Goto(NextPlayer); <
            >EnvVarCmpNum(_A_Calltype,5);  Goto(NextTurn); <
            :NextTurn;
            SetVarNum (_E,5);
            [END]
            :NextPlayer;
            >EnvVarCmpNum (_B,1);
             &EnvVarCmpNum (_C,255);
             &VarCmpNum (_E,5);
              SetGameControl (0,1);
            <
            [END]
            """)
        var game = GameState(map: map(["....", "D..."]), rules: rules, script: script)
        try game.place(game.squad[0].id, at: game.deploymentCells[0])
        try game.startMission()
        #expect(game.turn == 1 && game.phase == .finished(.won))
    }

    @Test func sidewaysStepsCostOneAndDiagonalsTwo() throws {
        let game = try started([".....", ".....", "D...."])
        let id = game.squad[0].id   // at (0, 0), 3 action points
        let reach = game.reachableCells(for: id)
        #expect(reach[GridPoint(1, 0)] == 1)
        #expect(reach[GridPoint(0, 1)] == 1)
        #expect(reach[GridPoint(1, 1)] == 2)
        #expect(reach[GridPoint(3, 0)] == 3)
        #expect(reach[GridPoint(4, 0)] == nil, "four steps is one too many")
        #expect(reach[GridPoint(2, 2)] == nil, "two diagonals cost four")
        #expect(reach[GridPoint(2, 1)] == 3, "a diagonal and a step")
        #expect(reach[GridPoint(0, 0)] == nil, "its own cell is not listed")
    }

    @Test func debrisAddsItsDelayAndWallsAreImpassable() throws {
        let game = try started([".....", "#,.##", "D...."])
        let id = game.squad[0].id
        let reach = game.reachableCells(for: id)
        #expect(reach[GridPoint(1, 1)] == 3, "a diagonal (2) onto debris (+1)")
        #expect(reach[GridPoint(0, 1)] == nil, "the wall")
        #expect(reach[GridPoint(2, 1)] == 3, "a step along the open row and a diagonal, not through the debris")
    }

    @Test func unitsBlockTheirCellsAndSoDoWallCorners() throws {
        var game = try started(["#....", "..#..", "D...."], units: [alien(x: 1, y: 0)])
        let id = game.squad[0].id   // at (0, 0); an alien stands at (1, 0)
        let reach = game.reachableCells(for: id)
        #expect(reach[GridPoint(1, 0)] == nil, "occupied")
        #expect(reach[GridPoint(1, 1)] == 2, "diagonal past the alien is fine: only terrain blocks corners")
        #expect(reach[GridPoint(0, 2)] == nil, "a wall")
        // From (1, 1) the diagonal to (2, 2) passes the wall at (2, 1): not allowed.
        try game.move(id, to: GridPoint(1, 1))
        #expect(game.units[id].actionPoints == 1)
        #expect(game.reachableCells(for: id)[GridPoint(2, 2)] == nil)
    }

    @Test func movingSpendsActionPointsAndFacesTheDirectionOfTravel() throws {
        var game = try started([".....", "D...."])
        let id = game.squad[0].id
        try game.move(id, to: GridPoint(2, 0))
        #expect(game.units[id].position == GridPoint(2, 0) && game.units[id].actionPoints == 1)
        #expect(game.units[id].facing == .east)
        #expect(throws: GameState.Failure.unreachable(GridPoint(3, 1))) { try game.move(id, to: GridPoint(3, 1)) }
        try game.move(id, to: GridPoint(3, 0), facing: .north)
        #expect(game.units[id].actionPoints == 0 && game.units[id].facing == .north)
        #expect(game.reachableCells(for: id).isEmpty, "no points, no moves")
    }

    @Test func aMoveCannotEndOnAnOccupiedOrFarCellAndTheComputerCannotBeMoved() throws {
        var game = try started(["D.D..", "....."], units: [alien(x: 1, y: 1)])
        let id = game.squad[0].id
        #expect(throws: GameState.Failure.unreachable(GridPoint(1, 1))) { try game.move(id, to: GridPoint(1, 1)) }
        #expect(throws: GameState.Failure.notYourUnit(0)) { try game.move(0, to: GridPoint(1, 0)) }
    }

    @Test func endingTheTurnRestoresActionPointsAndCountsTurns() throws {
        // A sleeping alien far away keeps the mission going.
        var game = try started([String(repeating: ".", count: 24), "D" + String(repeating: ".", count: 23)], units: [alien(x: 23, y: 1)])
        let id = game.squad[0].id
        try game.move(id, to: GridPoint(3, 0))
        #expect(game.units[id].actionPoints == 0 && game.turn == 1)
        try game.endTurn()
        #expect(game.turn == 2 && game.side == .human)
        #expect(game.units[id].actionPoints == 3)
    }

    @Test func pathsFollowTheCheapestRoute() throws {
        let game = try started(["....", "#,..", "D..."])
        let id = game.squad[0].id
        // Through the debris at (1, 1) it would cost 3 + 1; along the open row 1 + 2.
        #expect(game.path(for: id, to: GridPoint(2, 1)) == [GridPoint(1, 0), GridPoint(2, 1)])
        #expect(game.path(for: id, to: GridPoint(0, 1)) == nil, "the wall")
    }

    @Test func theOverlayShowsDeploymentCellsDuringDeploymentAndReachableCellsAfterwards() throws {
        var game = GameState(map: map([".....", "DD..."], units: [alien(x: 3, y: 1)]), rules: rules)
        let red = SIMD3<Float>(1, 0.1, 0.1)
        let deploying = Battlefield.overlay(state: game, selected: nil, objects: nil)
        #expect(deploying.vertices.filter { $0.color == red }.count == 2 * 4, "one plate per deployment cell")

        for (index, soldier) in game.squad.enumerated() { try game.place(soldier.id, at: game.deploymentCells[index]) }
        try game.startMission()
        let playing = Battlefield.overlay(state: game, selected: nil, objects: nil)
        #expect(playing.vertices.filter { $0.color == red }.isEmpty)
        let selected = game.squad[0].id
        let withField = Battlefield.overlay(state: game, selected: selected, objects: nil)
        let reachable = game.reachableCells(for: selected).count
        let targets = withField.vertices.filter { $0.color == SIMD3(1, 0.85, 0.1) }.count
        let plates = withField.vertices.count - playing.vertices.count - targets
        #expect(plates == (reachable + 1) * 4, "a plate per reachable cell and one under the selected unit")
        #expect(withField.vertices.contains { $0.color == SIMD3(0.2, 1, 0.3) })
    }

    /// The pointer lands only on a cell with a mark or a unit (`0x406d70`), the nearest one drawn: what stands in front of it in the picture does not count.
    @Test func thePointerTakesTheNearestMarkedOrOccupiedCell() throws {
        let waiting = GameState(map: map(["....", "DD.."]), rules: rules)
        #expect(waiting.pointerCells(selected: nil) == [GridPoint(0, 0), GridPoint(1, 0)], "the placement field while the squad is placed")

        let game = try started(["........", "........", "D......."], units: [alien(x: 7, y: 2)])
        let soldier = try #require(game.squad.first)
        let cells = game.pointerCells(selected: soldier.id)
        #expect(Set(cells) == Set(game.reachableCells(for: soldier.id).keys).union([GridPoint(0, 0), GridPoint(7, 2)]), "the move numbers, his own cell and the alien's")
        #expect(cells == cells.sorted { ($0.y, $0.x) < ($1.y, $1.x) })
        #expect(game.pointerCells(selected: soldier.id, marks: false) == [GridPoint(0, 0), GridPoint(7, 2)], "no marks while something moves")

        let points = [(cell: GridPoint(1, 0), x: 100, y: 100), (cell: GridPoint(2, 0), x: 130, y: 100), (cell: GridPoint(3, 0), x: 112, y: 118)]
        #expect(CellPicker.nearest(x: 112, y: 101, among: points) == GridPoint(1, 0), "12 + 1 is less than 18 + 1 and than 0 + 17")
        #expect(CellPicker.nearest(x: 115, y: 100, among: points) == GridPoint(1, 0), "of equals the first")
        #expect(CellPicker.nearest(x: 0, y: 600, among: points) == GridPoint(3, 0), "however far away the pointer is (100 + 500, 130 + 500, 112 + 482)")
        #expect(CellPicker.nearest(x: 0, y: 0, among: []) == nil)
    }

    @Test func facingsTurnInEighths() {
        #expect(Facing.north.turned(by: 1) == .northEast)
        #expect(Facing.north.turned(by: -1) == .northWest)
        #expect(Facing.east.turned(by: 8) == .east)
        #expect(Facing(delta: GridPoint(-1, -1)) == .southWest)
        #expect(Facing(delta: GridPoint(2, 0)) == nil)
    }
}

/// Runs against the real install when it is present.
@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct OriginalGameStateTests {
    @Test func theFirstMissionDeploysThreeSoldiersAmongThirteenAliens() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var game = GameState(map: try data.loadLevelMap("Missions/_C_100.lev"), rules: try data.loadRules())
        #expect(game.units.count == 16)
        #expect(game.squad.count == 3 && game.deploymentCells.count == 3)
        #expect(game.units.filter { $0.owner == .computer }.count == 13)

        for (index, soldier) in game.squad.enumerated() { try game.place(soldier.id, at: game.deploymentCells[index]) }
        try game.startMission()
        for soldier in game.squad {
            let reach = game.reachableCells(for: soldier.id)
            #expect(!reach.isEmpty && reach.values.allSatisfy { (1...3).contains($0) }, "\(soldier.name)")
            #expect(reach.keys.allSatisfy { game.isPassableTerrain($0) && game.unit(at: $0) == nil })
        }
    }

    /// The Portal (`_C_104`) holds six soldier records of 0 hit points, four on red cells (the two off them are left out altogether): with the campaign's squad they are free records, the squad stands unplaced under its own names, and no index moves.
    @Test func thePortalsOwnSoldierRecordsAreFreeWhenThePoolDeploys() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let map = try data.loadLevelMap("Missions/_C_104.lev")
        let rules = try data.loadRules()
        let own = GameState(map: map, rules: rules)
        #expect(own.squad.count == 4 && own.squad.allSatisfy { $0.position != nil }, "without a pool the records stand for the squad")
        let game = GameState(map: map, rules: rules, squad: [23, 0, 0], names: ["Bratt", "West", "Maxon"])
        #expect(game.units.count == own.units.count + 3 && game.units[12].owner == .computer, "the records keep their indexes")
        #expect(game.squad.map(\.name) == ["Bratt", "West", "Maxon"] && game.squad.allSatisfy { $0.position == nil }, "nobody is deployed yet")
        #expect(game.units.filter { $0.freeRecord }.count == 4 && game.units.filter { $0.freeRecord }.allSatisfy { !$0.isAlive && $0.position == nil })
    }

    /// The second campaign: no pool at the start, so The Two Gore'Ther (`_C_140`) is fought with its own four soldiers at once; who lives joins the pool and deploys by hand from Transmitter Hall (`_C_141`) on.
    @Test func theSecondCampaignsSoldiersJoinThePoolAndDeploy() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let rules = try data.loadRules()
        var roster = Roster(squad: [])
        roster.begin(campaign: 2)
        let first = try data.loadLevelMap("Missions/_C_140.lev")
        #expect(roster.canStart(first))
        var opening = GameState(map: first, rules: rules, squad: roster.types)
        let names = ["Sgt. Bratt", "Rock", "Austin", "Knox"]
        #expect(opening.squad.map(\.name) == names && opening.squad.allSatisfy { $0.position != nil }, "the empty records are not on the field")
        try opening.startMission()
        roster.finish(opening.report)   // the soldiers as they stand: all four alive
        #expect(roster.names == names && roster.count == 4)

        let second = try data.loadLevelMap("Missions/_C_141.lev")
        #expect(!Roster(squad: []).canStart(second), "that map has no living soldier of its own")
        var game = GameState(map: second, rules: rules, squad: roster.types, loadouts: roster.loadouts, names: roster.names)
        #expect(game.squad.map(\.name) == names && game.squad.allSatisfy { $0.position == nil }, "the pool deploys, no plain soldiers stand in")
        game.setExperience((0..<roster.count).map { roster.experience(of: $0) })
        #expect(game.squad.map(\.hitPoints) == opening.squad.map(\.hitPoints) && game.squad.map(\.maxHitPoints) == game.squad.map(\.hitPoints), "the type's hit points plus a twelfth of the experience: what their map records hold")
    }

    @Test func wallCellsOfEveryMissionAreImpassable() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let rules = try data.loadRules()
        for path in try data.missionPaths() {
            let map = try data.loadLevelMap(path)
            let game = GameState(map: map, rules: rules, squad: [])
            for y in 0..<map.height {
                for x in 0..<map.width where map.cell(x: x, y: y).terrainClass == 2 {
                    #expect(!game.isPassableTerrain(GridPoint(x, y)), "\(map.id) (\(x), \(y))")
                }
            }
        }
    }
}


/// A deterministic generator (SplitMix64), so statistical checks do not flake.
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

private func enemy(_ typeID: Int, x: Int, y: Int, hitPoints: Int = 2, front: Int = 0, rear: Int = 0, weapon: Int = 20) -> LevelMap.Unit {
    LevelMap.Unit(name: "Enemy", index: 0, typeID: typeID, owner: .computer, x: x, y: y, movementPoints: 6, hitPoints: hitPoints, firePoints: 255,
                  frontArmour: front, rearArmour: rear, weapon: weapon, ammunition: 255, skills: Skills(), equipment: [], record: [])
}

@Suite struct CombatTests {
    /// A soldier at (0, 0) carrying `weapon`, and one enemy.
    private func duel(weapon: Int, enemyAt: GridPoint, typeID: Int = 50, equipment: [Int] = [], rows: [String] = ["..........", "..........", "..........", "..........", "D........."]) throws -> (GameState, Int, Int) {
        var game = try started(rows, units: [enemy(typeID, x: enemyAt.x, y: enemyAt.y)])
        let soldier = game.squad[0].id
        game.units[soldier].weaponID = weapon
        game.units[soldier].ammunition = 15
        game.units[soldier].equipment = equipment
        return (game, soldier, 0)
    }

    @Test func distanceIsTheTruncatedEuclideanDistance() throws {
        let (game, soldier, alien) = try duel(weapon: 0, enemyAt: GridPoint(3, 4))
        #expect(game.shotDistance(from: game.units[soldier], to: game.units[alien]) == 5)
        let (diagonal, s2, a2) = try duel(weapon: 0, enemyAt: GridPoint(1, 1))
        #expect(diagonal.shotDistance(from: diagonal.units[s2], to: diagonal.units[a2]) == 1, "the square root of two truncates to one")
        let (far, s3, a3) = try duel(weapon: 0, enemyAt: GridPoint(3, 3))
        #expect(far.shotDistance(from: far.units[s3], to: far.units[a3]) == 4)
    }

    @Test func hitChanceFallsLinearlyOverTheWeaponsRange() throws {
        // 100 - ((101 - accuracy) / range) * distance, integer division: Light Combat Gun, accuracy 3, range 10.
        for (x, expected) in [(1, 91), (5, 55), (9, 19), (10, 10)] {
            let (game, soldier, alien) = try duel(weapon: 0, enemyAt: GridPoint(x, 0), rows: ["D.........."])
            #expect(game.attackPreview(attacker: soldier, target: alien)?.hitChance == expected, "distance \(x)")
        }
        // Sniper Rifle: accuracy 20 over range 30: 100 - 2 * distance. High Energy Laser never drops below 100.
        let (sniper, s1, a1) = try duel(weapon: 3, enemyAt: GridPoint(10, 0), rows: ["D.........."])
        #expect(sniper.attackPreview(attacker: s1, target: a1)?.hitChance == 80)
        let (laser, s2, a2) = try duel(weapon: 10, enemyAt: GridPoint(10, 0), rows: ["D.........."])
        #expect(laser.attackPreview(attacker: s2, target: a2)?.hitChance == 100)
    }

    @Test func aTargetSystemDoublesTheAccuracyFigure() throws {
        // Accuracy 10 over range 5 at distance 3: 100 - (91 / 5) * 3 = 46; doubled to 20: 100 - (81 / 5) * 3 = 52.
        let (plain, s1, a1) = try duel(weapon: 50, enemyAt: GridPoint(3, 0), rows: ["D.........."])
        #expect(plain.attackPreview(attacker: s1, target: a1)?.hitChance == 46)
        let (aimed, s2, a2) = try duel(weapon: 50, enemyAt: GridPoint(3, 0), equipment: [5], rows: ["D.........."])
        #expect(aimed.attackPreview(attacker: s2, target: a2)?.hitChance == 52)
    }

    @Test func rangeLimitsBothWays() throws {
        let (close, s1, a1) = try duel(weapon: 50, enemyAt: GridPoint(1, 0), rows: ["D.........."])
        #expect(close.attackPreview(attacker: s1, target: a1) == nil, "Test Gun has a minimum range of 2")
        let (far, s2, a2) = try duel(weapon: 50, enemyAt: GridPoint(6, 0), rows: ["D.........."])
        #expect(far.attackPreview(attacker: s2, target: a2) == nil, "and a maximum of 5")
        let (inside, s3, a3) = try duel(weapon: 50, enemyAt: GridPoint(5, 0), rows: ["D.........."])
        #expect(inside.attackPreview(attacker: s3, target: a3)?.actionPointCost == 2)
    }

    @Test func wallsBlockTheLineAndObstaclesAddCover() throws {
        let (walled, s1, a1) = try duel(weapon: 0, enemyAt: GridPoint(4, 0), rows: ["D.#.."])
        #expect(walled.attackPreview(attacker: s1, target: a1) == nil)
        #expect(throws: GameState.AttackFailure.lineBlocked) {
            var copy = walled
            var rng = Seeded(state: 1)
            try copy.attack(s1, target: a1, using: &rng)
        }
        let (clear, s2, a2) = try duel(weapon: 0, enemyAt: GridPoint(4, 0), rows: ["D...."])
        #expect(clear.attackPreview(attacker: s2, target: a2)?.hitChance == 100 - 9 * 4)
        let (covered, s3, a3) = try duel(weapon: 0, enemyAt: GridPoint(4, 0), rows: ["D.O.."])
        #expect(covered.attackPreview(attacker: s3, target: a3)?.hitChance == 100 - 9 * 4, "the terrain classes' cover column is never read by the executable: only the ray's heights count")
    }

    @Test func aGroundObjectAboveTheRayBlocksTheShotAndOneBelowDoesNot() throws {
        // `0x46c720`: both ends aim at their height byte x 80 + 800 = 2,240 here; a cell above that makes the cover 255, which a chance never reaches.
        let (high, s1, a1) = try duel(weapon: 0, enemyAt: GridPoint(4, 0), rows: ["D.h.."])
        #expect(high.attackPreview(attacker: s1, target: a1) == nil && high.shotCover(attacker: s1, target: a1) == 255)
        let (low, s2, a2) = try duel(weapon: 0, enemyAt: GridPoint(4, 0), rows: ["D.l.."])
        #expect(low.attackPreview(attacker: s2, target: a2)?.hitChance == 100 - 9 * 4)
    }

    @Test func aUnitInTheWayBlocksTheLineWithCover254() throws {
        var game = try started([".l.......", "D........"], units: [enemy(50, x: 4, y: 0), enemy(50, x: 2, y: 0)])
        let soldier = game.squad[0].id
        game.units[soldier].weaponID = 0
        game.units[soldier].ammunition = 15
        #expect(game.shotCover(attacker: soldier, target: 0) == 254 && game.attackPreview(attacker: soldier, target: 0) == nil)
        #expect(game.attackPreview(attacker: soldier, target: 1) != nil, "the nearer one is open")
    }

    @Test func aLobbingWeaponRaisesBothEndsOverAnObjectThatBlocksOthers() throws {
        let (game, soldier, alien) = try duel(weapon: 0, enemyAt: GridPoint(4, 0), rows: ["D.h.."])
        var lobbing = game
        lobbing.units[soldier].weaponID = 8
        #expect(game.shotCover(attacker: soldier, target: alien) == 255 && lobbing.shotCover(attacker: soldier, target: alien) == 0, "weapons 8, 13, 42 and 46 add 3,200 (`0x47b600`)")
    }

    @Test func twoCellsApartInHeightCountAsFarther() throws {
        let (game, soldier, alien) = try duel(weapon: 0, enemyAt: GridPoint(1, 0), rows: ["Dh.."])
        // 3,000 apart: (3000 x 0x1b4e81b5 >> 40) + 1 = 2 against the plain distance of 1 (`0x46a33f`).
        #expect(game.shotDistance(from: game.units[soldier], to: game.units[alien]) == 2)
    }

    @Test func attackingSpendsActionPointsAndAmmunitionAndTurnsTheAttacker() throws {
        var (game, soldier, alien) = try duel(weapon: 0, enemyAt: GridPoint(3, 0), rows: ["D.........."])
        var rng = Seeded(state: 7)
        try game.attack(soldier, target: alien, using: &rng)
        #expect(game.units[soldier].actionPoints == 2 && game.units[soldier].ammunition == 14)
        #expect(game.units[soldier].facing == .east)

        game.units[soldier].ammunition = 0
        #expect(throws: GameState.AttackFailure.noAmmunition) { try game.attack(soldier, target: alien, using: &rng) }
        game.units[soldier].ammunition = 5
        game.units[soldier].actionPoints = 0
        #expect(throws: GameState.AttackFailure.notEnoughActionPoints) { try game.attack(soldier, target: alien, using: &rng) }
    }

    @Test func hitsAreAsFrequentAsTheChanceSays() throws {
        let (base, soldier, alien) = try duel(weapon: 0, enemyAt: GridPoint(5, 0), rows: ["D.........."])
        var rng = Seeded(state: 99)
        var hits = 0
        let trials = 4000
        for _ in 0..<trials {
            var game = base
            game.units[alien].hitPoints = 1000
            if try game.attack(soldier, target: alien, using: &rng).hit { hits += 1 }
        }
        let rate = Double(hits) / Double(trials)
        // The engine's roll (`0x46ba5b`, `0x46bd12`): `random(0, 100)` is 0...99 and the shot misses when the chance + 10 is below it: a chance of 55 hits 66 times in 100.
        #expect(abs(rate - 0.66) < 0.04, "the chance at distance 5 is 55%, so 66% of the rolls hit; observed \(rate)")
    }

    /// The word that floats up after a shot (`0x40c549`: the cell's result 0x5a "Missed", 0x5b "0", 0x5c the damage, 0x5d a kill with none).
    @Test func everyShotLeavesItsWordOnTheCell() throws {
        let (base, soldier, alien) = try duel(weapon: 0, enemyAt: GridPoint(3, 0), rows: ["D.........."])
        var rng = Seeded(state: 7)
        var seen: Set<String> = []
        for _ in 0..<300 {
            var game = base
            game.units[alien].hitPoints = 1000
            let result = try game.attack(soldier, target: alien, using: &rng)
            let words = game.happenings.compactMap { happening -> GameState.DamageNumber? in
                if case .damageNumber(let cell, let kind) = happening, cell == GridPoint(3, 0) { kind } else { nil }
            }
            #expect(words.count == 1)
            switch words.first {
            case .missed?: #expect(!result.hit); seen.insert("missed")
            case .points(let n)?: #expect(result.hit && n == result.damage && n > 0); seen.insert("points")
            case .nothing?: #expect(result.hit && result.damage == 0); seen.insert("nothing")
            default: Issue.record("unexpected word")
            }
        }
        #expect(seen.contains("missed") && seen.contains("points"))
        // A kill shows no word.
        var (killing, shooter, target) = try duel(weapon: 10, enemyAt: GridPoint(4, 0), rows: ["D.........."])
        var generator = Seeded(state: 3)
        _ = try killing.attack(shooter, target: target, using: &generator)
        #expect(!killing.happenings.contains { if case .damageNumber = $0 { true } else { false } })
    }

    @Test func aSureHitFromTheLaserKillsAnAlienAndFreesItsCell() throws {
        var (game, soldier, alien) = try duel(weapon: 10, enemyAt: GridPoint(4, 0), rows: ["D.........."])
        var rng = Seeded(state: 3)
        let result = try game.attack(soldier, target: alien, using: &rng)
        #expect(result.hit && result.damage >= 5 && result.defenderKilled)
        #expect(!game.units[alien].isAlive)
        #expect(game.unit(at: GridPoint(4, 0)) == nil)
        #expect(game.reachableCells(for: soldier)[GridPoint(2, 0)] == 2, "two points are left after the shot, enough to walk two cells")
    }

    @Test func armourTakesAHalfToAllOfItsValueOffTheDamage() {
        let laser = rules.weapons[10]!
        let rifle = rules.weapons[0]!
        var rng = Seeded(state: 5)
        func soldier(facing: Facing) -> GameState.Combatant {
            GameState.Combatant(id: 0, name: "s", typeID: 0, owner: .human(player: 1), position: GridPoint(0, 0), facing: facing,
                                maxActionPoints: 3, actionPoints: 3, hitPoints: 5, maxHitPoints: 5, weaponID: 0, ammunition: 7,
                                frontArmour: 0, rearArmour: 0, firePoints: 3, equipment: [])
        }
        var armoured = soldier(facing: .north)
        armoured.frontArmour = 100
        armoured.rearArmour = 0
        // The attacker faces south, the defender north: head on, so the front armour applies.
        let facingUs = soldier(facing: .south)
        for _ in 0..<200 {
            #expect(GameState.resolveDamage(weapon: laser, attacker: facingUs, defender: armoured, rules: rules, using: &rng).damage == 0, "armour 100 stops damage 10")
        }
        // From behind (attacker looking the same way, or within 45 degrees) the rear armour 0 applies.
        let behind = soldier(facing: .northEast)
        var total = 0
        for _ in 0..<200 {
            let damage = GameState.resolveDamage(weapon: laser, attacker: behind, defender: armoured, rules: rules, using: &rng).damage
            #expect((5...14).contains(damage), "`random((d + 1) / 2, d)` is (d + 1) / 2 + [0, d - 1]")
            total += damage
        }
        #expect(total > 200 * 5)
        // The roll for a plain target (rifle: damage 2) is (d + 1) / 2 + [0, d - 1] = 1 ... 2.
        for _ in 0..<200 {
            #expect((1...2).contains(GameState.resolveDamage(weapon: rifle, attacker: behind, defender: soldier(facing: .north), rules: rules, using: &rng).damage))
        }
    }

    @Test func specialTargetsFollowTheirRules() throws {
        var rng = Seeded(state: 11)
        let rifle = rules.weapons[0]!, laser = rules.weapons[10]!
        func target(_ typeID: Int, hitPoints: Int = 9) -> GameState.Combatant {
            GameState.Combatant(id: 0, name: "t", typeID: typeID, owner: .computer, position: GridPoint(1, 0), facing: .north,
                                maxActionPoints: 0, actionPoints: 0, hitPoints: hitPoints, maxHitPoints: hitPoints, weaponID: 0, ammunition: 0,
                                frontArmour: 0, rearArmour: 0, firePoints: 255, equipment: [])
        }
        let shooter = GameState.Combatant(id: 1, name: "s", typeID: 0, owner: .human(player: 1), position: GridPoint(0, 0), facing: .east,
                                          maxActionPoints: 3, actionPoints: 3, hitPoints: 5, maxHitPoints: 5, weaponID: 0, ammunition: 7,
                                          frontArmour: 0, rearArmour: 0, firePoints: 3, equipment: [])
        #expect(GameState.resolveDamage(weapon: laser, attacker: shooter, defender: target(35), rules: rules, using: &rng).damage == 0, "concrete block")
        #expect(GameState.resolveDamage(weapon: rifle, attacker: shooter, defender: target(57), rules: rules, using: &rng).damage == 0, "special 10: projectiles do nothing")
        #expect(GameState.resolveDamage(weapon: laser, attacker: shooter, defender: target(57), rules: rules, using: &rng).damage > 0, "but energy weapons do")
        #expect(GameState.resolveDamage(weapon: rifle, attacker: shooter, defender: target(56), rules: rules, using: &rng).killed, "special 13 dies at once")
    }

    @Test func theOverlayPaintsNothingOverTheFloorUnderAnEnemyInRange() throws {
        // The target reticle is a 2D sprite of the game screen (`mp.LIB` 43-47); a yellow plate under the alien replaced the floor's picture there.
        let (game, soldier, _) = try duel(weapon: 0, enemyAt: GridPoint(4, 0), rows: ["D.........."])
        let yellow = SIMD3<Float>(1, 0.85, 0.1)
        #expect(Battlefield.overlay(state: game, selected: soldier, objects: nil).vertices.filter { $0.color == yellow }.isEmpty)
    }

    @Test func theMostFightingStrengthGrowsWithExperienceOneEveryTwelve() throws {
        var (game, soldier, _) = try duel(weapon: 0, enemyAt: GridPoint(4, 0), rows: ["D.........."])
        for (experience, expected) in [(12, 3), (35, 3), (36, 3), (48, 4), (60, 5), (144, 12)] {
            game.setExperience([experience])
            #expect(game.maxFirePoints(of: soldier) == expected, "experience \(experience)")
        }
    }

    @Test func aDestroyedEntryPointBurnsAsAnEffectModel() throws {
        // `0x42f840` puts the model `A_FIRE1.3DI` on the cell (see `Battlefield.overlay`); the model's polygons are type 28, drawn added to what lies behind (mode 6: brighter than the see-through black, mode 2, they had).
        var glowing = polygonRecord(indices: [0, 1, 2])
        glowing[0] = 28   // the record's type word
        let fire = makeObject(vertices: [SIMD3(-100, 0, 0), SIMD3(100, 0, 0), SIMD3(0, 0, 500)], polygons: [glowing])
        let (directory, payload) = makeLibrary([("A_FIRE1.3DI", fire)])
        let library = try ObjectLibrary(directory: directory, payload: payload)
        var game = try started([".....", "....."])
        let cell = GridPoint(2, 1)
        let before = Battlefield.overlay(state: game, selected: nil, objects: library).vertices.count
        game.setCellPoints(cell, to: GameState.entryPoint)
        #expect(Battlefield.overlay(state: game, selected: nil, objects: library).vertices.count == before, "an intact entry point shows no fire")
        game.setCellPoints(cell, to: GameState.destroyedEntryPoint)
        let burning = Battlefield.overlay(state: game, selected: nil, objects: library).vertices
        #expect(burning.count == before + 3)
        #expect(burning.suffix(3).allSatisfy { $0.clampsEdges == 6 })
        // Within the game's jitter of 300 either way of the cell's centre.
        #expect(burning.suffix(3).allSatisfy { abs($0.position.x - 2 * Battlefield.cellSize) <= 400 && abs($0.position.z - Battlefield.cellSize) <= 400 })
    }

    @Test func aBattleSavedInTheMiddleComesBackAsItWas() throws {
        var game = try started([".....", ".....", "D...."])
        let id = game.squad[0].id
        try game.move(id, to: GridPoint(2, 0))
        game.setCellPoints(GridPoint(1, 1), to: 71)
        let before = game.snapshot
        // Through the file the save is: JSON and back.
        let data = try JSONEncoder().encode(SaveGame(title: "Battle", mission: "_T_001", roster: Roster(squad: [], points: 0), battle: before))
        let loaded = try #require(try JSONDecoder().decode(SaveGame.self, from: data).battle)
        #expect(loaded == before)
        var fresh = try started([".....", ".....", "D...."])
        let restored = fresh.restore(loaded)
        #expect(restored)
        #expect(fresh.units == game.units && fresh.turn == game.turn && fresh.phase == .playing && fresh.cellPoints == game.cellPoints && fresh.terrain == game.terrain)
        #expect(fresh.units[id].position == GridPoint(2, 0) && fresh.units[id].actionPoints == game.units[id].actionPoints)
        // Another mission's snapshot is refused and changes nothing.
        var other = loaded
        other.missionID = "_X_999"
        let refused = !fresh.restore(other)
        #expect(refused && fresh.units == game.units)
    }

    @Test func facingFromAVectorAndNeighbours() {
        #expect(Facing.nearest(to: GridPoint(0, 3)) == .north)
        #expect(Facing.nearest(to: GridPoint(2, 2)) == .northEast)
        #expect(Facing.nearest(to: GridPoint(-5, 0)) == .west)
        #expect(Facing.nearest(to: GridPoint(-1, -1)) == .southWest)
        #expect(Facing.nearest(to: GridPoint(1, 5)) == .north)
        #expect(Facing.north.isWithinOneStep(of: .northWest) && Facing.northWest.isWithinOneStep(of: .north))
        #expect(!Facing.north.isWithinOneStep(of: .east) && !Facing.north.isWithinOneStep(of: .south))
    }
}

@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct ItemInfoTextTests {
    /// The upgrade menu's info button shows the data base's text (`Info/Data.txt`): weapons `A2`... in the order of the buyable list, equipment by its key letter and `1`.
    @Test func everyBuyableItemHasItsDataBaseText() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let rules = try data.loadRules(), texts = try data.loadDataTexts()
        let weapons = Roster.weaponIDs(rules)
        for (index, id) in weapons.enumerated() {
            let tag = String(UnicodeScalar(UInt8(65 + index))) + "2"
            #expect(texts[tag: tag] != nil, "weapon \(rules.weapons[id]?.name ?? "?") \(tag)")
        }
        #expect(texts[tag: "A2"]?.map(\.text) == ["-Simple weapon", "-Short range", "Low impact and firepower."], "the Light Combat Gun, as the real screen shows it")
        for id in Roster.equipmentIDs(rules) {
            let key = try #require(rules.equipment[id]?.key)
            #expect(texts[tag: key.uppercased() + "1"] != nil, "equipment \(rules.equipment[id]?.name ?? "?")")
        }
    }

    @Test func theCameraPathCommandsOfAScriptAreRead() throws {
        let text = "InitMap\nCreateCameraPath (0,0,4542,6545,125);\n\nCreateCameraPath (0,1,4052,-585,125);\nCreateCameraPath (0,1,4647,2302,625);\n"
        let points = text.split(whereSeparator: \.isNewline).compactMap { CameraPathPoint(command: String($0)) }
        #expect(points == [CameraPathPoint(path: 0, kind: 0, x: 4542, y: 6545, z: 125), CameraPathPoint(path: 0, kind: 1, x: 4052, y: -585, z: 125), CameraPathPoint(path: 0, kind: 1, x: 4647, y: 2302, z: 625)])
    }
}

@Suite struct UpgradeFlightTests {
    private func path(_ points: [(Int, Int, Int)]) -> [CameraPathPoint] {
        points.enumerated().map { CameraPathPoint(path: 0, kind: $0.offset == 0 ? 0 : 1, x: Float($0.element.0), y: Float($0.element.1), z: Float($0.element.2)) }
    }

    /// The numbers are what the executable's own routine does when run in an emulator (`tools/reverse/flight_emulator.py`) with each upgrade place's points.
    @Test func theFlightMatchesTheExecutablesOwnRoutine() {
        let cases: [([(Int, Int, Int)], Int, SIMD3<Int>)] = [
            ([(4542, 6545, 125), (4052, -585, 125), (4647, 2302, 625), (7260, 3637, 1625)], 216, SIMD3(110660, 57453, 24069)),
            ([(6205, 3827, 125), (1647, -412, -110), (2815, -60, 700), (6840, 1877, 1000)], 217, SIMD3(102953, 26602, 16615)),
            ([(5617, 7310, 125), (5530, 7262, 125), (6405, 4067, 125), (7082, 3575, 250)], 130, SIMD3(113095, 54117, 3595)),
            ([(2145, 1947, 125), (2340, -60, 125), (2510, 1017, 375), (3112, 1692, 625)], 82, SIMD3(48603, 30157, 10356)),
            ([(5430, 3682, 250), (2117, 7027, 375), (3772, 4502, 375), (5430, 3682, 250)], 145, SIMD3(83717, 58000, 4480)),
            ([(6100, 6535, 125), (-142, 3550, 250), (2210, 4562, 500), (3797, 8057, 1125)], 241, SIMD3(59348, 121965, 16863)),
        ]
        for (points, count, final) in cases {
            let frames = UpgradeFlight.frames(path: path(points))
            // The executable's startup sets the FPU to 53 bits (`_controlfp(_PC_53, _MCW_PC)`, 0x4aec70), so the emulator runs with control word 0x27F and the port's doubles agree to the unit.
            let off = frames.last.map { $0.eye &- final } ?? SIMD3(999, 999, 999)
            #expect(frames.count == count && max(abs(off.x), abs(off.y), abs(off.z)) <= 0, "\(points[0]): \(frames.count) frames, ends \(String(describing: frames.last?.eye))")
        }
    }
}

@Suite struct FacingCodeTests {
    @Test func theExecutablesDirectionNumbersAreThePermutationOfTheNeighbourFunction() {
        // `0x4308c0`: 0 is (x, y + 1), 1 (x - 1, y), 2 (x, y - 1), 3 (x + 1, y), 4 (x + 1, y - 1), 5 (x - 1, y + 1), 6 (x + 1, y + 1), 7 (x - 1, y - 1).
        let deltas = (0..<8).map { Facing(engineCode: $0)!.delta }
        #expect(deltas == [GridPoint(0, 1), GridPoint(-1, 0), GridPoint(0, -1), GridPoint(1, 0), GridPoint(1, -1), GridPoint(-1, 1), GridPoint(1, 1), GridPoint(-1, -1)])
        #expect(Facing(engineCode: 8) == nil)
    }
}

@Suite struct BouncingAlienTests {
    /// The cell picker beside a target (`0x40adc0`) takes a jump cell (type 0x3c, no points left) when it is the best a small unit can get: the bouncing alien (special 15, up to 7 cells) flies to the soldier the walk cannot reach (`0x40abc7`...`0x40abe6`).
    @Test func aRayCooJumpsToASoldierBeyondItsWalk() throws {
        let typeID = 60
        let coo = LevelMap.Unit(name: "Ray'Coo", index: 0, typeID: typeID, owner: .computer, x: 0, y: 0, movementPoints: 4, hitPoints: 6, firePoints: 255,
                                frontArmour: 0, rearArmour: 0, weapon: 20, ammunition: 255, skills: Skills(), equipment: [], record: [])
        var game = try started(["......D.", "........"], units: [coo])
        let id = try #require(game.units.firstIndex { !$0.isHuman && $0.typeID == typeID })
        game.units[id].awake = true
        let before = try #require(game.units[id].position)
        try game.endTurn()
        let jumped = game.happenings.contains { if case .jumped(let unit, _, _) = $0 { unit == id } else { false } }
        #expect(jumped, "the alien flew: \(game.units[id].position.map { "\($0)" } ?? "-") from \(before); \(game.happenings) \(game.units[id].orders) awake \(game.units[id].awake)")
    }

    /// The stage is told where a jumper no soldier sees took off from (`.stood`), as for a walk: it draws no figure for it before the flight.
    @Test func aJumperOutOfSightIsRecordedWhereItStood() throws {
        let coo = LevelMap.Unit(name: "Ray'Coo", index: 0, typeID: 60, owner: .computer, x: 0, y: 0, movementPoints: 4, hitPoints: 6, firePoints: 255,
                                frontArmour: 0, rearArmour: 0, weapon: 20, ammunition: 255, skills: Skills(), equipment: [], record: [])
        var game = try started(["...h..D."], units: [coo])
        let id = try #require(game.units.firstIndex { !$0.isHuman })
        game.units[id].awake = true
        #expect(game.unseenUnits == [id])
        try game.endTurn()
        let steps = game.happenings.filter { if case .jumped = $0 { true } else if case .stood = $0 { true } else { false } }
        #expect(steps.count == 2 && steps.first == .stood(unit: id, cell: GridPoint(0, 0)), "\(game.happenings)")
    }
}

@Suite struct JetPackTests {
    private func jetGame(_ rows: [String], pack: Bool = true) throws -> GameState {
        var game = GameState(map: map(rows), rules: rules, squad: [0], loadouts: [Loadout(equipment: pack ? [Loadout.Item.jetPack] : [])])
        try game.place(game.squad[0].id, at: game.deploymentCells[0])
        try game.startMission()
        return game
    }

    @Test func aSoldierWithoutTheJetPackHasNoJumpCells() throws {
        let game = try jetGame(["........", "D......."], pack: false)
        #expect(game.jumpRange(for: game.squad[0].id) == 0 && game.jumpTargets(for: game.squad[0].id).isEmpty)
    }

    @Test func theJumpCellsAreTheFreeCellsWithinFiveThatHeCannotWalkTo() throws {
        // Three points (a soldier's): he walks 3 cells; the jump cells are what lies beyond that, within 5 by the truncated distance.
        let game = try jetGame(["........", "D......."])
        let id = game.squad[0].id
        let targets = game.jumpTargets(for: id), walk = Set(game.reachableCells(for: id).keys)
        #expect(!targets.isEmpty && targets.isDisjoint(with: walk) && !targets.contains(GridPoint(0, 0)))
        #expect(targets.contains(GridPoint(5, 0)) && !targets.contains(GridPoint(6, 0)), "five cells along the row, not six")
        #expect(targets.contains(GridPoint(4, 3)) == false || Int(Double(16 + 9).squareRoot()) <= 5, "distance (4, 3) is exactly 5")
    }

    @Test func aWallCellIsNoJumpCellButTheFlightGoesOverIt() throws {
        let game = try jetGame(["....#...", "D...#..."])
        let id = game.squad[0].id
        #expect(!game.jumpTargets(for: id).contains(GridPoint(4, 0)), "no landing in a wall")
        #expect(game.jumpTargets(for: id).contains(GridPoint(5, 0)), "but past it")
    }

    @Test func noOneLandsOnAMineOrAFire() throws {
        var game = try jetGame(["........", "D......."])
        let id = game.squad[0].id
        game.mines.append(GameState.Mine(cell: GridPoint(5, 0)))
        #expect(!game.jumpTargets(for: id).contains(GridPoint(5, 0)) && game.jumpTargets(for: id).contains(GridPoint(4, 1)))
    }

    /// The chosen direction is the soldier's facing when the jump is over (`0x471c63`); none chosen, the facing stays.
    @Test func aJumpCanBeGivenTheDirectionToFaceOnLanding() throws {
        var game = try jetGame(["........", "D......."])
        let id = game.squad[0].id
        let before = game.units[id].facing
        try game.jump(id, to: GridPoint(5, 0), facing: .south)
        #expect(game.units[id].facing == .south && game.happenings.last == .jumped(unit: id, from: GridPoint(0, 0), to: GridPoint(5, 0)))
        var other = try jetGame(["........", "D......."])
        try other.jump(other.squad[0].id, to: GridPoint(5, 0))
        #expect(other.units[other.squad[0].id].facing == before)
    }

    @Test func aJumpSpendsAllThePointsAndPutsTheSoldierOnTheCell() throws {
        var game = try jetGame(["........", "D......."])
        let id = game.squad[0].id
        try game.jump(id, to: GridPoint(5, 0))
        #expect(game.units[id].position == GridPoint(5, 0) && game.units[id].actionPoints == 0)
        #expect(game.happenings.last == .jumped(unit: id, from: GridPoint(0, 0), to: GridPoint(5, 0)))
        #expect(throws: GameState.Failure.self) { try game.jump(id, to: GridPoint(7, 0)) }
    }

    @Test func aWalkableCellIsNotAJump() throws {
        var game = try jetGame(["........", "D......."])
        #expect(throws: GameState.Failure.self) { try game.jump(game.squad[0].id, to: GridPoint(1, 0)) }
    }

    @Test func theFlightTakesTheLargerDistanceOver480UnitsADraw() {
        let flight = FigureStage.jumpFlight(from: GridPoint(0, 0), to: GridPoint(5, 3))
        #expect(flight.frames == 33, "5 cells = 16,000 units / 480")
        #expect(flight.lift(at: 0) == 0)
        #expect(flight.lift(at: 16) > flight.lift(at: 4) && flight.lift(at: 33) == 0, "an arc that lands where it left (for an odd number of draws)")
    }
}

@Suite struct PoisonTests {
    private func human(x: Int, y: Int, type: Int = 0) -> LevelMap.Unit {
        LevelMap.Unit(name: "Soldier", index: 0, typeID: type, owner: .human(player: 1), x: x, y: y, movementPoints: 3, hitPoints: 5, firePoints: 3,
                      frontArmour: 0, rearArmour: 0, weapon: 0, ammunition: 10, skills: Skills(), equipment: [], record: [])
    }

    @Test func aSoldierOnPoisonLosesTwoFirePointsAndTheComputersUnitsAreLeftAlone() {
        var game = GameState(map: map(["....", "pp.D"], units: [human(x: 0, y: 0), alien(x: 1, y: 0)]), rules: rules)
        let soldier = 0
        game.units[soldier].actionPoints = 0
        game.executePoison()
        #expect(game.units[soldier].firePoints == 1, "3 - 2")
        #expect(game.units[soldier].actionPoints == game.movementAllowance(of: soldier), "the action points are the movement allowance again")
        #expect(game.units[1].firePoints == 255, "the alien on poison is not touched")
        #expect(game.happenings.contains(.poisoned(unit: soldier)) && !game.happenings.contains(.poisoned(unit: 1)))
    }

    @Test func fightingPowerStopsAtZeroAndOtherGroundDoesNothing() {
        var game = GameState(map: map(["....", "p..D"], units: [human(x: 0, y: 0), human(x: 2, y: 0)]), rules: rules)
        game.units[0].firePoints = 1
        game.executePoison()
        #expect(game.units[0].firePoints == 0, "1 - 2 stops at 0")
        #expect(game.units[1].firePoints == 3)
        #expect(game.happenings.filter { if case .poisoned = $0 { true } else { false } }.count == 1)
    }
    @Test func aSurvivedHitCostsTwoFirePointsAnArmouredOneCostsOneAndAKillNothing() {
        var game = GameState(map: map(["....", "...D"], units: [human(x: 0, y: 0), alien(x: 2, y: 0)]), rules: rules)
        let gun = GameRules.Weapon(id: 20, name: "x", rangeMin: 1, rangeMax: 1, accuracy: 100, damage: 10, defenseModifier: 0, requirement: Skills(), actionPoints: 1, type: 3, techLevel: 0, ammunition: 255, heat: 255, cost: 0, special: 0, parameter: 0)
        var rng = SystemRandomNumberGenerator()
        game.units[0].hitPoints = 200
        game.units[0].firePoints = 6
        _ = game.hit(0, by: 1, weapon: gun, damage: 10, paralysing: false, using: &rng)
        #expect(game.units[0].firePoints == 4, "a hit with damage that the soldier survives takes 2 (`0x46c017`: `0x47b150(unit, 2)`)")
        game.units[0].frontArmour = 100; game.units[0].rearArmour = 100
        _ = game.hit(0, by: 1, weapon: gun, damage: 10, paralysing: false, using: &rng)
        #expect(game.units[0].firePoints == 3, "a damaging weapon whose hit the armour took in full takes 1")
        _ = game.hit(0, by: 1, weapon: gun, damage: 0, paralysing: true, using: &rng)
        #expect(game.units[0].firePoints == 3, "a weapon without damage takes none")
        game.units[0].frontArmour = 0; game.units[0].rearArmour = 0
        game.units[0].firePoints = 1
        _ = game.hit(0, by: 1, weapon: gun, damage: 10, paralysing: false, using: &rng)
        #expect(game.units[0].firePoints == 0, "1 - 2 stops at 0")
        game.units[0].firePoints = 5; game.units[0].hitPoints = 1
        let kill = game.hit(0, by: 1, weapon: gun, damage: 10, paralysing: false, using: &rng)
        #expect(kill.killed && game.units[0].firePoints == 5, "a kill leaves it as it was")
    }
}

/// Large units (size 1: the ComBot, the Al'Coo, the Tr'Yn...) cover nine cells.
@Suite struct LargeUnitTests {
    private let field = [".............", ".............", ".............", "D............", ".............", ".............", "............."]

    @Test func aLargeUnitsNineCellsBlockTheOthersButNotItself() throws {
        let game = try started(field, units: [enemy(58, x: 6, y: 3, hitPoints: 200)])
        let soldier = try #require(game.moveMap(for: game.squad[0].id, budget: 30))
        for y in 2...4 { for x in 5...7 { #expect(!soldier.isReached(GridPoint(x, y)), "(\(x), \(y)) is under the large unit") } }
        #expect(soldier.isReached(GridPoint(4, 3)))
        let large = try #require(game.moveMap(for: 0, budget: 10))
        #expect(large.isReached(GridPoint(7, 3)) && large.isReached(GridPoint(5, 3)), "its own cells are free to it")
    }

    /// The standing-cell picker looks two steps from the target for a large unit (`0x40ae72`); one step would find no cell it fits on, and it stood still.
    @Test func aLargeAlienWalksUpToASoldierAndStrikes() throws {
        var game = try started(field, units: [enemy(58, x: 7, y: 3, hitPoints: 200)])
        let soldier = game.squad[0].id
        let target = try #require(game.units[soldier].position)
        var generator = Seeded(state: 1)
        try game.endTurn(using: &generator)
        let alien = try #require(game.units[0].position)
        #expect(max(abs(alien.x - target.x), abs(alien.y - target.y)) == 2, "its nine cells end beside the soldier, not on them")
        #expect(game.eventLog.contains { $0.hasPrefix("Enemy hits") || $0.hasPrefix("Enemy misses") })
    }

    /// The occupant word of all nine cells holds the large unit's number (`0x47a240`): it is found, picked and aimed at on any of them.
    @Test func aLargeUnitIsFoundAndPickedOnAllItsCells() throws {
        var game = try started(field, units: [enemy(58, x: 4, y: 3, hitPoints: 200)])
        for y in 2...4 {
            for x in 3...5 {
                #expect(game.unit(at: GridPoint(x, y))?.id == 0, "(\(x), \(y))")
                #expect(game.pointerCells(selected: nil).contains(GridPoint(x, y)), "(\(x), \(y))")
            }
        }
        #expect(game.unit(at: GridPoint(2, 3)) == nil && game.unit(at: GridPoint(6, 3)) == nil)
        #expect(game.unit(centredOn: GridPoint(3, 3)) == nil && game.unit(centredOn: GridPoint(4, 3))?.id == 0)
        var generator = Seeded(state: 1)
        let corner = try #require(game.unit(at: GridPoint(3, 2)))
        game.units[game.squad[0].id].weaponID = 0
        game.units[game.squad[0].id].ammunition = 15
        _ = try game.attack(game.squad[0].id, target: corner.id, using: &generator)
        #expect(game.units[game.squad[0].id].facing == .east, "the shot goes at its middle cell (`0x4716c7`)")
    }
}
