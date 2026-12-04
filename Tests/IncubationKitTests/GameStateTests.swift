import Foundation
import Testing
@testable import IncubationKit

private let rules = GameRules(script: """
    SetCtrlMapInfo (0, 0, 0, 0, "Undefined");
    SetCtrlMapInfo (1, 1, 0, 0, "Free Place");
    SetCtrlMapInfo (2, 2, 255, 255, "Wall");
    SetCtrlMapInfo (5, 5, 1, 0, "Debris");
    SetUnitInfo (0, "Human Soldier (1)", "A.3DI", 0, 3, 5, 0, 255, 255, 0, 0, 0, 10, 0, 18, "#");
    SetUnitInfo (1, "Human Soldier (2)", "A.3DI", 1, 3, 5, 0, 255, 255, 0, 0, 0, 10, 0, 18, "#");
    SetUnitInfo (50, "Ray'Ther", "A.3DI", 255, 6, 2, 255, 0, 0, 20, 0, 1, 1, 0, 18, "A");
    """)

private func map(_ rows: [String], units: [LevelMap.Unit] = []) -> LevelMap {
    // Rows are written top to bottom, as on the screen; row 0 is the last line. '#' wall, ',' debris,
    // 'D' deployment cell, '.' open ground.
    var cells: [LevelMap.Cell] = []
    for line in rows.reversed() {
        for character in line {
            let terrain: UInt8 = character == "#" ? 2 : character == "," ? 5 : character == "D" ? 1 : 0
            cells.append(LevelMap.Cell(terrainClass: terrain, unitIndex: nil, objectWord: 0, actionPoints: character == "D" ? 1 : 0))
        }
    }
    return LevelMap(id: "_T_001", levelName: "Level01a", worldSet: "A00", width: rows[0].count, height: rows.count, cells: cells, units: units)
}

private func alien(x: Int, y: Int) -> LevelMap.Unit {
    LevelMap.Unit(name: "Ray'Ther", index: 0, typeID: 50, owner: .computer, x: x, y: y, movementPoints: 6, hitPoints: 0, firePoints: 255,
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

    @Test func mapUnitsStartInPlaceWithTheirTypesHitPointsWhenTheRecordHasNone() {
        let game = GameState(map: map(["....", "D..."], units: [alien(x: 2, y: 1)]), rules: rules)
        let ray = game.units[0]
        #expect(ray.position == GridPoint(2, 1) && ray.maxActionPoints == 6 && ray.hitPoints == 2)
        #expect(game.unit(at: GridPoint(2, 1))?.name == "Ray'Ther")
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
        var game = try started([".....", "D...."])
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
        let plates = withField.vertices.count - playing.vertices.count
        #expect(plates == (reachable + 1) * 4, "a plate per reachable cell and one under the selected unit")
        #expect(withField.vertices.contains { $0.color == SIMD3(0.2, 1, 0.3) })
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
