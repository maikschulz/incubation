import Foundation
import Testing
@testable import IncubationKit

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

private let dataAvailable = FileManager.default.fileExists(atPath: GameData.defaultRoot.path)

/// A small field with real rules: a soldier at (2, 2) and aliens placed by the test.
private func field(aliens: [GridPoint], soldierWeapon: Int, heat: Int = 0, type: Int? = nil) throws -> GameState {
    let data = try GameData(root: GameData.defaultRoot)
    let rules = try data.loadRules()
    let size = 12
    var cells: [LevelMap.Cell] = []
    for y in 0..<size { for x in 0..<size { cells.append(LevelMap.Cell(terrainClass: 1, unitIndex: nil, objectWord: 0, actionPoints: x == 2 && y == 2 ? 1 : 0)) } }
    func unit(_ name: String, _ x: Int, _ y: Int, owner: LevelMap.Owner, type: Int) -> LevelMap.Unit {
        LevelMap.Unit(name: name, index: 0, typeID: type, owner: owner, x: x, y: y, movementPoints: 5, hitPoints: 20, firePoints: 3, frontArmour: 0, rearArmour: 0, weapon: 0, ammunition: 9,
                      skills: Skills(), equipment: [], record: [])
    }
    // A small, living alien without a special ability, which every weapon marks.
    let alienType = rules.unitTypes.values.filter { $0.player == 255 && $0.special == 0 && $0.size == 0 && $0.species == 1 }.map(\.id).min() ?? 50
    let units = aliens.map { unit("Alien", $0.x, $0.y, owner: .computer, type: type ?? alienType) }
    var game = GameState(map: LevelMap(id: "_T_010", levelName: "Level01a", worldSet: "A00", width: size, height: size, cells: cells, units: units), rules: rules, squad: [0])
    try game.place(game.squad[0].id, at: GridPoint(2, 2))
    try game.startMission()
    let id = game.squad[0].id
    game.units[id].weaponID = soldierWeapon
    game.units[id].ammunition = 9
    game.units[id].actionPoints = 9
    game.units[id].heat = heat
    return game
}

@Suite(.enabled(if: dataAvailable))
struct WeaponModeTests {
    @Test func theWeaponTogglesAreTheExecutablesTable() throws {
        let rules = try GameData(root: GameData.defaultRoot).loadRules()
        for (first, second) in [(6, 41), (7, 40), (8, 42), (9, 43), (10, 45), (11, 44), (13, 46), (14, 47)] {
            #expect(rules.weaponToggles[first] == second && rules.weaponToggles[second] == first, "\(first) and \(second)")
        }
        #expect(rules.weaponToggles[0] == 0 && rules.weaponToggles[3] == 3 && rules.weaponToggles[15] == 15, "the others have no second mode")
    }

    @Test func theButtonSwitchesTheWeaponForNothingAndTheNextTurnSwitchesItBack() throws {
        var game = try field(aliens: [GridPoint(2, 6)], soldierWeapon: 7)
        let id = game.squad[0].id
        let points = game.units[id].actionPoints
        #expect(game.canToggleWeapon(id))
        try game.toggleWeaponMode(id)
        #expect(game.units[id].weaponID == 40 && game.units[id].actionPoints == points && game.units[id].ammunition == 9)
        game.units[id].hitPoints = 200   // the alien's turn must not kill him, whatever it rolls
        var rng = Seeded(state: 3)
        try game.endTurn(using: &rng)
        #expect(game.units[id].weaponID == 7, "a second mode lasts one turn")
        game.units[id].weaponID = 3
        #expect(!game.canToggleWeapon(id), "the sniper rifle has one mode")
    }

    @Test func eachWeaponReachesTheCellsTheExecutablesAreaFunctionGives() throws {
        var game = try field(aliens: [GridPoint(2, 6)], soldierWeapon: 8)
        let id = game.squad[0].id
        let target = GridPoint(2, 6)
        var rng = Seeded(state: 1)
        func strikes(_ weapon: Int) -> [Strike] { game.strikes(weapon: weapon, attacker: id, target: target, using: &rng) }
        #expect(strikes(0) == [Strike(cell: target, kind: 0x50)])
        #expect(strikes(7) == [Strike(cell: target, kind: 0x51)])
        let thrower = strikes(8)
        #expect(thrower.count == 9 && thrower.filter { $0.kind == 0x50 }.map(\.cell) == [target] && thrower.filter { $0.kind == 0x51 }.count == 8)
        #expect(strikes(40).count == 9 && strikes(40).allSatisfy { $0.kind == 0x51 })
        #expect(strikes(43) == [Strike(cell: target, kind: 0x54)] && strikes(45) == [Strike(cell: target, kind: 0x55)])
        #expect(strikes(13).count == 19 && strikes(13).dropLast().allSatisfy { $0.kind == 0x50 && abs($0.cell.x - 2) <= 2 && abs($0.cell.y - 6) <= 2 })
        #expect(strikes(18).isEmpty, "no such weapon")
        // The damage shares: the second kind passes on 70 per cent, the first all.
        #expect(Strike(cell: target, kind: 0x50).damage(of: 10) == 10 && Strike(cell: target, kind: 0x51).damage(of: 10) == 7 && Strike(cell: target, kind: 0x55).damage(of: 10) == 0)
        game.units[id].facing = .north
        _ = game
    }

    @Test func theMultiTargetDestroyerHitsEveryoneWithinFourCellsAheadOfTheShooter() throws {
        let game = try field(aliens: [GridPoint(2, 8), GridPoint(3, 9), GridPoint(2, 12 - 1), GridPoint(9, 2)], soldierWeapon: 11)
        let id = game.squad[0].id
        var copy = game
        copy.units[id].facing = .north
        var rng = Seeded(state: 1)
        let cells = Set(copy.strikes(weapon: 11, attacker: id, target: GridPoint(2, 8), using: &rng).map(\.cell))
        #expect(cells == [GridPoint(2, 8), GridPoint(3, 9), GridPoint(2, 11)], "within four of the aim and in front of the shooter; the alien far to the east is not")
        var all = copy.strikes(weapon: 44, attacker: id, target: GridPoint(2, 8), using: &rng).map(\.cell)
        all.sort { ($0.x, $0.y) < ($1.x, $1.y) }
        #expect(all == [GridPoint(2, 8), GridPoint(2, 11), GridPoint(3, 9)], "the second mode takes every unit nearer than four, from any side")
    }

    @Test func theHighEnergyLasersSecondModeParalysesAndTheMegaLasersTakesOverAndOverheats() throws {
        var game = try field(aliens: [GridPoint(2, 5)], soldierWeapon: 45)
        let id = game.squad[0].id, alien = game.units.firstIndex { !$0.isHuman }!
        // A weapon at its heat limit may fail (`0x46d1b0`): the shots below are tried with successive seeds until one that rolls no failure.
        func attackWithoutFailure(_ state: inout GameState, _ shooter: Int, _ target: Int) {
            for seed in 1...400 {
                var copy = state, rng = Seeded(state: UInt64(seed))
                if (try? copy.attack(shooter, target: target, using: &rng)) != nil { state = copy; return }
            }
            Issue.record("every seed rolled a weapon failure")
        }
        #expect(game.units[alien].actionPoints > 0)
        attackWithoutFailure(&game, id, alien)
        #expect(game.units[alien].actionPoints == 0 && game.units[alien].hitPoints == 20 && !game.units[alien].isHuman == true, "no damage, and held for the turn")

        var other = try field(aliens: [GridPoint(2, 5)], soldierWeapon: 47)
        let hunter = other.squad[0].id, prey = other.units.firstIndex { !$0.isHuman }!
        let limit = try #require(other.rules.weapons[47]?.heat)
        #expect(other.attackPreview(attacker: hunter, target: prey) == nil, "too strong to be taken over")
        other.units[prey].hitPoints = 3
        attackWithoutFailure(&other, hunter, prey)
        #expect(other.units[prey].isHuman, "the survivor changes sides")
        #expect(other.units[hunter].heat == limit, "and the weapon is at its heat limit at once")
    }

    @Test func anExplosiveShellHurtsTheUnitsBesideTheAim() throws {
        var game = try field(aliens: [GridPoint(2, 6), GridPoint(3, 6)], soldierWeapon: 8)
        let id = game.squad[0].id
        let aimed = game.units.firstIndex { $0.position == GridPoint(2, 6) }!, beside = game.units.firstIndex { $0.position == GridPoint(3, 6) }!
        var rng = Seeded(state: 9)
        let result = try game.attack(id, target: aimed, using: &rng)
        #expect(result.hit)
        #expect(game.units[beside].hitPoints < 20, "the neighbour takes 70 per cent")
        #expect(game.happenings.contains { if case .hurt(let unit, _, _) = $0 { unit == beside } else { false } })
    }
}

@Suite struct FacingRuleTests {
    /// Measured by running the executable's direction function (`0x46a760`) on every vector: the edges of the three sectors.
    @Test func theDirectionRuleIsTheExecutables() {
        #expect(Facing.nearest(to: GridPoint(66, 100)) == .north && Facing.nearest(to: GridPoint(67, 100)) == .northEast)
        #expect(Facing.nearest(to: GridPoint(100, 150)) == .northEast && Facing.nearest(to: GridPoint(100, 151)) == .north)
        #expect(Facing.nearest(to: GridPoint(200, 100)) == .northEast && Facing.nearest(to: GridPoint(201, 100)) == .east)
        #expect(Facing.nearest(to: GridPoint(-3, -3)) == .southWest && Facing.nearest(to: GridPoint(-5, 0)) == .west && Facing.nearest(to: GridPoint(0, -2)) == .south)
    }
}

@Suite struct AttackMapClassTests {
    /// `0x42ff30` writes 0x1e for a chance up to 20, 0x1f up to 50, 0x20 up to 70, 0x21 up to 90 and 0x22 above; the computer's attack step takes the highest.
    @Test func theComputerRanksTargetsByClassesOfChance() {
        #expect([0, 20, 21, 50, 51, 70, 71, 90, 91, 100].map(GameState.chanceClass) == [0, 0, 1, 1, 2, 2, 3, 3, 4, 4])
    }
}

@Suite(.enabled(if: dataAvailable))
struct LaserMarkTests {
    private func marked(weapon: Int, hitPoints: Int = 3, type: Int? = nil) throws -> Bool {
        var game = try field(aliens: [GridPoint(2, 5)], soldierWeapon: weapon, type: type)
        let alien = try #require(game.units.firstIndex { $0.owner == .computer })
        game.units[alien].hitPoints = hitPoints
        return game.attackPreview(attacker: game.squad[0].id, target: alien) != nil
    }

    /// A unit type of the game's table, not the concrete block or the Norc'Yn, which no weapon marks.
    private func type(_ matches: (GameRules.UnitType) -> Bool) throws -> Int {
        let rules = try GameData(root: GameData.defaultRoot).loadRules()
        return try #require(rules.unitTypes.values.filter { $0.id != 35 && $0.id != 61 && matches($0) }.map(\.id).min())
    }

    @Test func theTakeOverMarksOnlyWeakSmallOrganicTargets() throws {
        #expect(try marked(weapon: 47))
        #expect(try !marked(weapon: 47, hitPoints: 4))
        #expect(try !marked(weapon: 47, type: type { $0.size == 1 }))
        #expect(try !marked(weapon: 47, type: type { $0.species == 2 }))
        #expect(try marked(weapon: 14, hitPoints: 20), "the first mode has no limit")
    }

    @Test func theParalysingBeamMarksNoMachine() throws {
        #expect(try marked(weapon: 45, hitPoints: 20))
        #expect(try !marked(weapon: 45, type: type { $0.species == 3 }))
        #expect(try marked(weapon: 10, type: type { $0.species == 3 }), "the first mode marks machines")
    }
}
