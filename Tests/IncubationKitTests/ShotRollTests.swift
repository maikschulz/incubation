import Testing
@testable import IncubationKit

private let rules = GameRules(script: """
    SetCtrlMapInfo (0, 0, 0, 0, "Undefined");
    SetCtrlMapInfo (1, 1, 0, 0, "Free Place");
    SetCtrlMapInfo (2, 2, 255, 255, "Wall");
    SetWeaponInfo ( 0, "Light Combat Gun", 1,10, 60, 2, 1, 0,0,0,0, 1, 1, 0, 7, 2, 10, 0, 0);
    SetWeaponInfo ( 2, "Bazooka", 1,10, 60, 9, 1, 0,0,0,0, 2, 2, 0, 7, 2, 10, 0, 0);
    SetUnitInfo (0, "Human Soldier (1)", "A.3DI", 0, 3, 5, 3, 255, 255, 0, 0, 0, 10, 0, 18, "#");
    SetUnitInfo (30, "Barrel", "A_BARAL1.3DI", 252, 0, 1, 255, 0, 0, 0, 12, 2, 0, 0, 20, "#");
    SetUnitInfo (50, "Ray'Ther", "A.3DI", 255, 6, 2, 255, 0, 0, 20, 0, 1, 1, 0, 18, "A");
    SetUnitInfo (66, "Bea'Coo", "A.3DI", 255, 6, 30, 255, 0, 0, 20, 16, 1, 1, 0, 18, "A");
    """)

private func unit(_ type: Int, x: Int, y: Int) -> LevelMap.Unit {
    LevelMap.Unit(name: "u\(type)", index: 0, typeID: type, owner: type == 30 ? .equipment : .computer, x: x, y: y, movementPoints: 6, hitPoints: 2, firePoints: 255,
                  frontArmour: 0, rearArmour: 0, weapon: 0, ammunition: 255, skills: Skills(), equipment: [], record: [])
}

/// Two soldiers at (0, 0) and (1, 0) of an open 20 x 3 field, the units given further east.
private func game(_ units: [LevelMap.Unit]) throws -> GameState {
    let cells = (0..<60).map { LevelMap.Cell(terrainClass: 1, unitIndex: nil, objectWord: 0, actionPoints: $0 < 2 ? 1 : 0) }
    var state = GameState(map: LevelMap(id: "_T_001", levelName: "Level01a", worldSet: "A00", width: 20, height: 3, cells: cells, units: units), rules: rules, squad: [0, 0])
    for (index, soldier) in state.squad.enumerated() { try state.place(soldier.id, at: state.deploymentCells[index]) }
    try state.startMission()
    return state
}

/// The shot function's own roll (`0x46b458`...`0x46bd23`).
@Suite struct ShotRollTests {
    @Test func theRollTakesTheRangeFormulaAndOutOfRangeTheWeaponsAccuracy() throws {
        let state = try game([unit(50, x: 5, y: 0), unit(50, x: 15, y: 0)])
        let soldier = state.squad[0].id, near = try #require(state.units.firstIndex { $0.position == GridPoint(5, 0) }), far = try #require(state.units.firstIndex { $0.position == GridPoint(15, 0) })
        let weapon = try #require(rules.weapons[0])
        #expect(state.rollChance(attacker: soldier, victim: near, weapon: weapon) == 100 - ((101 - 60) / 10) * 5)
        #expect(state.rollChance(attacker: soldier, victim: far, weapon: weapon) == 60, "15 cells with a range of 10")
    }

    @Test func aBannerNearTheShooterDoublesTheRollButNotTheChanceShown() throws {
        var state = try game([unit(50, x: 5, y: 0)])
        let soldier = state.squad[0].id, bearer = state.squad[1].id
        let alien = try #require(state.units.firstIndex { $0.owner == .computer }), weapon = try #require(rules.weapons[0])
        let shown = try #require(state.attackPreview(attacker: soldier, target: alien)?.hitChance)
        state.units[bearer].equipment.append(Loadout.Item.banner)
        #expect(state.rollChance(attacker: soldier, victim: alien, weapon: weapon) == shown * 2)
        #expect(state.attackPreview(attacker: soldier, target: alien)?.hitChance == shown)
    }

    @Test func aBarrelThatWouldBeDamagedIsHitWithoutARoll() throws {
        let state = try game([unit(30, x: 5, y: 0), unit(50, x: 6, y: 0)])
        let barrel = try #require(state.units.firstIndex { $0.typeID == 30 }), alien = try #require(state.units.firstIndex { $0.typeID == 50 })
        let strike = Strike(cell: GridPoint(5, 0), kind: Strike.full)
        #expect(state.isSureHit(strike, damage: 2, victim: barrel))
        #expect(!state.isSureHit(strike, damage: 0, victim: barrel))
        #expect(!state.isSureHit(strike, damage: 2, victim: alien))
        #expect(state.isSureHit(Strike(cell: GridPoint(6, 0), kind: Strike.field), damage: 0, victim: alien))
    }

    @Test func aWeaponOfTypeTwoBringsAThousandToTheBeaCoo() throws {
        let state = try game([unit(66, x: 5, y: 0), unit(50, x: 6, y: 0)])
        let bea = try #require(state.units.firstIndex { $0.typeID == 66 }), ray = try #require(state.units.firstIndex { $0.typeID == 50 })
        let gun = try #require(rules.weapons[0]), bazooka = try #require(rules.weapons[2])
        let strike = Strike(cell: GridPoint(5, 0), kind: Strike.full)
        #expect(state.shotDamage(of: strike, weapon: bazooka, victim: bea) == 1000)
        #expect(state.shotDamage(of: strike, weapon: gun, victim: bea) == 2)
        #expect(state.shotDamage(of: strike, weapon: bazooka, victim: ray) == 9)
    }
}
