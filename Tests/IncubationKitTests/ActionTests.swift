import Foundation
import Testing
@testable import IncubationKit

private let rules = GameRules(script: """
    SetCtrlMapInfo (0, 0, 0, 0, "Undefined");
    SetCtrlMapInfo (1, 1, 0, 0, "Free Place");
    SetCtrlMapInfo (2, 2, 255, 255, "Wall");
    SetWeaponInfo ( 0, "Light Combat Gun", 1,10, 3, 2, 1, 0,0,0,0, 1, 1, 0, 7, 2, 10, 0, 0);
    SetWeaponInfo ( 1, "Advanced Combat Gun", 1,10, 3, 3, 1, 1,0,0,0, 1, 1, 0, 8, 3, 20, 1, 31);
    SetWeaponInfo ( 2, "Standard Assault Rifle", 1,20, 4, 4, 1, 3,0,0,0, 1, 1, 0, 10, 4, 30, 1, 30);
    SetWeaponInfo ( 5, "Heavy Machine Gun", 1,20, 3, 4, 0, 5,0,0,0, 3, 1, 1, 9, 3, 40, 0, 0);
    SetWeaponInfo ( 6, "Rapid Fire Machine Gun", 1,20, 3, 4, 1, 3,0,0,0, 1, 1, 1, 9, 3, 40, 0, 0);
    SetWeaponInfo (41, "Rapid Fire Machine Gun", 1,20, 3, 4, 0, 3,0,0,0, 2, 1, 1, 9, 3, 40, 0, 0);
    SetWeaponInfo2 (6, "W_RFM_0", 41, 1, 6, "G");
    SetWeaponInfo2 (41, "W_RFM_0", 6, 2, 6, "*");
    SetWeaponInfo ( 9, "Plasma Gun", 1,10, 100, 8, 1, 0,0,0,0, 1, 3, 0, 10, 2, 0, 0, 0);
    SetWeaponInfo (10, "High Energy Laser", 1,40, 90, 10, 1, 0,5,3,1, 1, 3, 4, 255, 3, 70, 0, 0);
    SetWeaponInfo (17, "Explosives", 1,1, 100, 40, 1, 0,0,0,0, 1, 3, 0, 255, 255, 0, 0, 0);
    SetWeaponInfo (36, "ParaBomb", 1,1, 100, 100, 1, 0,0,0,0, 1, 2, 0, 255, 0, 0, 0, 0);
    SetWeaponInfo (37, "Mine", 1,1, 100, 5, 1, 0,0,0,0, 1, 2, 0, 255, 0, 0, 0, 0);
    SetWeaponInfo (42, "Mine Thrower", 1,20, 0, 0, 1, 0,0,0,0, 3, 2, 0, 5, 255, 0, 0, 0);
    SetWeaponInfo (43, "Plasma Gun", 1,10, 100, 0, 1, 0,0,0,0, 1, 3, 0, 10, 2, 0, 0, 0);
    SetWeaponInfo (46, "Mine Thrower Enhanced", 1,20, 0, 0, 1, 0,0,0,0, 3, 2, 0, 5, 255, 0, 0, 0);
    SetWeaponInfo (20, "Claws", 1,1, 100,2, 0, 0,0,0,0, 1, 0, 0, 255, 255,0, 0, 0);
    SetWeaponInfo (25, "Spore Cannon", 1,20, 10, 8, 0, 0,0,0,0, 3, 3, 9, 255, 255, 0, 6, 0);
    SetWeaponInfo (30, "Light Bayonet", 1,1, 100, 3, 0, 0,0,0,0, 1, 4, 4, 255, 255,20, 1, 2);
    SetWeaponInfo (31, "Light Bayonet", 1,1, 100, 3, 0, 0,0,0,0, 1, 4, 4, 255, 255,20, 1, 1);
    SetUnitInfo (0, "Human Soldier (1)", "A.3DI", 0, 3, 5, 0, 255, 255, 0, 0, 0, 10, 0, 18, "#");
    SetUnitInfo (1, "Human Soldier (2)", "A.3DI", 1, 3, 5, 0, 255, 255, 0, 0, 0, 10, 0, 18, "#");
    SetUnitInfo (2, "Human Soldier (3)", "A.3DI", 2, 3, 5, 0, 255, 255, 0, 0, 0, 10, 0, 18, "#");
    SetUnitInfo (23, "Sgt. Bratt", "A.3DI", 0, 3, 5, 0, 255, 255, 0, 0, 0, 10, 0, 18, "#");
    SetUnitInfo (24, "Spider", "A.3DI", 0, 10, 1, 255, 0, 0, 17, 0, 3, 0, 0, 4, "#");
    SetUnitInfo (52, "Dec'Ther", "A.3DI", 255, 7, 1, 255, 0, 0, 20, 0, 1, 1, 0, 10, "C");
    SetUnitInfo (58, "Tr'Yn", "A.3DI", 255, 10, 200, 255, 9, 1, 20, 6, 1, 7, 1, 60, "I");
    SetUnitInfo (50, "Ray'Ther", "A.3DI", 255, 6, 2, 255, 0, 0, 20, 0, 1, 1, 0, 18, "A");
    SetUnitInfo (53, "Ee'Ther", "A.3DI", 255, 6, 20, 255, 3, 3, 20, 2, 1, 1, 0, 18, "A");
    SetUnitInfo (54, "Squee'Ther", "A.3DI", 255, 6, 4, 255, 0, 0, 20, 0, 1, 1, 0, 18, "A");
    SetUnitInfo (55, "Cy'Coo", "A.3DI", 255, 6, 4, 255, 100, 100, 2, 1, 1, 1, 0, 17, "F");
    SetUnitInfo (57, "Squee'Coo", "A.3DI", 255, 6, 10, 255, 0, 0, 20, 9, 1, 1, 0, 18, "A");
    """)

private func map(_ rows: [String], units: [LevelMap.Unit] = []) -> LevelMap {
    var cells: [LevelMap.Cell] = []
    for line in rows.reversed() {
        for character in line {
            cells.append(LevelMap.Cell(terrainClass: character == "#" ? 2 : character == "D" ? 1 : 0, unitIndex: nil, objectWord: 0,
                                       actionPoints: character == "D" ? 1 : 0))
        }
    }
    return LevelMap(id: "_T_001", levelName: "Level01a", worldSet: "A00", width: rows[0].count, height: rows.count, cells: cells, units: units)
}

private func alien(x: Int, y: Int) -> LevelMap.Unit {
    LevelMap.Unit(name: "Ray'Ther", index: 0, typeID: 50, owner: .computer, x: x, y: y, movementPoints: 6, hitPoints: 2, firePoints: 255,
                  frontArmour: 0, rearArmour: 0, weapon: 20, ammunition: 255, skills: Skills(), equipment: [], record: [])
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

private let wide = [String(repeating: ".", count: 24), "DDD" + String(repeating: ".", count: 21)]

/// A started game on an open field with the default squad (Bratt and two soldiers) and a far sleeping alien.
private func game(units: [LevelMap.Unit] = [alien(x: 23, y: 1)]) throws -> GameState {
    var game = GameState(map: map(wide, units: units), rules: rules)
    for (index, soldier) in game.squad.enumerated() { try game.place(soldier.id, at: game.deploymentCells[index]) }
    try game.startMission()
    return game
}

@Suite struct EquipmentTests {
    @Test func armourComesFromTheEquipmentTable() {
        #expect(GameState.armour(for: []) == (0, 0))
        #expect(GameState.armour(for: [Loadout.Item.lightArmour]) == (3, 2))
        #expect(GameState.armour(for: [Loadout.Item.standardArmour]) == (4, 2))
        #expect(GameState.armour(for: [Loadout.Item.attackArmour]) == (5, 0))
        #expect(GameState.armour(for: [Loadout.Item.heavyArmour]) == (6, 4))
        #expect(GameState.armour(for: [Loadout.Item.lightArmour, Loadout.Item.heavyArmour]) == (6, 4), "the strongest counts")
    }

    @Test func actionPointsFollowEquipmentAndFightingStrength() {
        #expect(GameState.actionPointLimit(base: 3, equipment: [], firePoints: 3) == 3)
        #expect(GameState.actionPointLimit(base: 3, equipment: [Loadout.Item.servoSystem], firePoints: 3) == 4)
        #expect(GameState.actionPointLimit(base: 3, equipment: [Loadout.Item.heavyArmour], firePoints: 3) == 2)
        #expect(GameState.actionPointLimit(base: 3, equipment: [Loadout.Item.servoSystem, Loadout.Item.heavyArmour], firePoints: 3) == 3)
        #expect(GameState.actionPointLimit(base: 6, equipment: [], firePoints: 1) == 2, "fighting strength 1: two points")
        #expect(GameState.actionPointLimit(base: 6, equipment: [], firePoints: 0) == 1, "and 0: one")
        #expect(GameState.actionPointLimit(base: 6, equipment: [], firePoints: 255) == 6, "aliens are unaffected")
    }

    @Test func theDefaultSquadIsBrattAndTwoSoldiersWithTheirLoadouts() throws {
        let game = try game()
        #expect(game.squad.map(\.typeID) == [23, 0, 1])
        let bratt = game.squad[0], first = game.squad[1], second = game.squad[2]
        #expect(bratt.weaponID == 2 && bratt.ammunition == 10 && (bratt.frontArmour, bratt.rearArmour) == (4, 2))
        #expect(first.weaponID == 1 && first.ammunition == 8 && (first.frontArmour, first.rearArmour) == (3, 2))
        #expect(second.weaponID == 0 && second.equipment.contains(Loadout.Item.lightStimulant))
        #expect(game.squad.allSatisfy { $0.maxActionPoints == 3 && $0.actionPoints == 3 })
    }

    @Test func anAmmoPackDoublesTheRounds() {
        let game = GameState(map: map(wide), rules: rules, squad: [0], loadouts: [Loadout(weapon: 2, equipment: [Loadout.Item.ammoPack])])
        #expect(game.squad[0].ammunition == 20)
    }

    @Test func aServoSystemAndHeavyArmourChangeTheActionPointsAtTheStart() {
        let servo = GameState(map: map(wide), rules: rules, squad: [0], loadouts: [Loadout(equipment: [Loadout.Item.servoSystem])])
        #expect(servo.squad[0].maxActionPoints == 4 && servo.squad[0].actionPoints == 4)
        let heavy = GameState(map: map(wide), rules: rules, squad: [0], loadouts: [Loadout(equipment: [Loadout.Item.heavyArmour])])
        #expect(heavy.squad[0].maxActionPoints == 2 && heavy.squad[0].frontArmour == 6)
    }

    @Test func closeCombatSwitchesToTheBayonet() throws {
        var game = try game(units: [alien(x: 1, y: 1)])
        let bratt = game.squad[0].id   // at (0, 0) with the rifle; the alien stands diagonally next to it
        // The mark judges the rifle even next to the alien (100 - (97 / 20) = 96); the shot itself takes the bayonet (`0x46f7e0`).
        #expect(game.attackPreview(attacker: bratt, target: 0)?.hitChance == 96)
        #expect(game.shotWeapon(of: game.units[bratt], at: game.units[0])?.id == 30)
        game.units[0].position = GridPoint(5, 0)
        // The rifle at distance 5: accuracy 4 over range 20: 100 - (97 / 20) * 5 = 80.
        #expect(game.attackPreview(attacker: bratt, target: 0)?.hitChance == 80)
        #expect(game.shotWeapon(of: game.units[bratt], at: game.units[0])?.id == 2)
        game.units[0].position = GridPoint(1, 0)
        var rng = Seeded(state: 1)
        game.units[0].hitPoints = 100
        _ = try game.attack(bratt, target: 0, using: &rng)
        #expect(game.units[bratt].ammunition == 10, "a bayonet thrust uses no round")
    }

    @Test func aSoldierWhoCannotFireHasNoMarksAndAPressFiresNothing() throws {
        var game = try game(units: [alien(x: 3, y: 0)])
        let bratt = game.squad[0].id
        var rng = Seeded(state: 1)
        #expect(game.markRefusal(of: bratt) == nil)
        game.units[bratt].actionPoints = 0
        #expect(game.markRefusal(of: bratt) == .notEnoughActionPoints)
        #expect(game.attackPreview(attacker: bratt, target: 0) != nil, "the shot test itself asks for no points: reaction fire has none")
        #expect(throws: GameState.AttackFailure.notEnoughActionPoints) { try game.attack(bratt, target: 0, using: &rng) }
        game.units[bratt].actionPoints = 4
        game.units[bratt].firePoints = 1
        #expect(game.markRefusal(of: bratt) == .inPanic)
        game.units[bratt].firePoints = 3
        game.units[bratt].ammunition = 0
        #expect(game.markRefusal(of: bratt) == nil, "an empty rifle still has its bayonet")
        game.units[bratt].weaponID = 5   // Heavy Machine Gun: 3 points, no bayonet
        #expect(game.markRefusal(of: bratt) == .noAmmunition)
        game.units[bratt].ammunition = 9
        game.units[bratt].actionPoints = 2
        #expect(game.markRefusal(of: bratt) == .notEnoughActionPoints)
        game.units[bratt].weaponID = 41   // the machine gun's second mode asks for 2 rounds
        game.units[bratt].ammunition = 1
        #expect(game.markRefusal(of: bratt) == .noAmmunition)
    }

    @Test func theModelsOfUnitsMadeInBattleAreAskedForAtTheStart() throws {
        let game = try game()
        #expect(game.scriptedUnitTypes.isSuperset(of: [GameState.spiderTypeID, GameState.squeeTherTypeID]), "a unit without a model is drawn as a white block")
    }

    @Test func aTurnBeginsWithTheFirstSoldierWhoHasActionPoints() throws {
        var game = try game()
        let squad = game.squad.map(\.id)
        #expect(game.firstToMove == squad[0])
        game.units[squad[0]].actionPoints = 0
        #expect(game.firstToMove == squad[1])
        game.units[squad[1]].hitPoints = 0
        #expect(game.firstToMove == squad[2])
        game.units[squad[2]].actionPoints = 0
        #expect(game.firstToMove == squad[0], "with no points anywhere, the first living one")
    }

    @Test func theFirstSoldierIsTheOnePutOnTheMapFirst() throws {
        var game = GameState(map: map(wide, units: [alien(x: 23, y: 1)]), rules: rules)
        let squad = game.squad.map(\.id), cells = game.deploymentCells
        try game.place(squad[2], at: cells[0])
        try game.place(squad[0], at: cells[1])
        try game.place(squad[1], at: cells[2])
        #expect(game.squadInRecordOrder.map(\.id) == [squad[2], squad[0], squad[1]])
        try game.unplace(squad[2])
        try game.place(squad[2], at: cells[0])
        #expect(game.squadInRecordOrder.map(\.id) == [squad[2], squad[0], squad[1]], "put back at once, he takes the record he freed")
        try game.unplace(squad[2])
        try game.unplace(squad[0])
        try game.place(squad[0], at: cells[1])
        try game.place(squad[2], at: cells[0])
        #expect(game.squadInRecordOrder.map(\.id) == [squad[0], squad[2], squad[1]], "the two freed records are taken in turn; the third keeps his")
        try game.startMission()
        #expect(game.firstToMove == squad[0])
    }
}

@Suite struct BoxItemTests {
    @Test func aDamageAbsorberTakesHitsAndWearsDownByOnePointEach() throws {
        var game = try game(units: [alien(x: 0, y: 1)])
        let bratt = game.squad[0].id
        game.units[0].hitPoints = 100
        game.units[0].absorberPoints = 2
        var rng = Seeded(state: 7)
        var hits = 0, lost = 0
        for _ in 0..<40 where hits < 3 {
            game.units[bratt].actionPoints = 9
            let before = game.units[0].hitPoints
            let result = try game.attack(bratt, target: 0, using: &rng)
            if result.hit {
                hits += 1
                if hits <= 2 { #expect(game.units[0].hitPoints == before && result.damage == 0, "hit \(hits) was absorbed") } else { lost = before - game.units[0].hitPoints }
            }
        }
        #expect(hits == 3 && game.units[0].absorberPoints == 0 && lost > 0, "the third hit hurts")
    }

    @Test func aCoolerDoublesTheHeatLimit() throws {
        func limit(cooler: Bool) throws -> Int? {
            var game = try game(units: [alien(x: 5, y: 0)])
            let bratt = game.squad[0].id
            game.units[bratt].weaponID = 0          // the Light Combat Gun: heat limit 2
            if cooler { game.units[bratt].equipment.append(Loadout.Item.cooler) }
            return game.heatLimit(of: bratt)
        }
        #expect(try limit(cooler: false) == 2 && limit(cooler: true) == 4)
    }

    @Test func anExplosionPackDestroysAnEntryPointAndIsKept() throws {
        var game = try game()
        let bratt = game.squad[0].id
        try game.turn(bratt, to: .north)
        game.cellPoints[24] = 70
        #expect(game.usableCell(for: bratt) == nil, "a cell of 70 needs the pack")
        game.units[bratt].equipment.append(Loadout.Item.explosionPack)
        #expect(game.usableCell(for: bratt) == GridPoint(0, 1))
        let points = game.units[bratt].actionPoints
        try game.use(bratt)
        #expect(game.cellPoints[24] == 71 && game.units[bratt].actionPoints == points - 1)
        #expect(game.units[bratt].equipment.contains(Loadout.Item.explosionPack), "the executable does not use the pack up")
        #expect(game.happenings.contains(.planted(unit: bratt, cell: GridPoint(0, 1))) && game.soundCues.contains("explosion2"))
        #expect(game.usableCell(for: bratt) == nil, "a destroyed entry point is not a target")
    }

    @Test func theHandCursorRuleIsTheExecutablesAndAJammedDoorNeedsTheCrowbar() throws {
        var game = try game()
        let bratt = game.squad[0].id
        try game.turn(bratt, to: .north)            // faces (0, 1), the cell of index 24 (the squad stands on the row y = 0)
        for (points, usable) in [(5, false), (10, true), (31, true), (32, false), (49, true), (50, false)] {
            game.cellPoints[24] = UInt8(points)
            #expect((game.usableCell(for: bratt) != nil) == usable, "cell code \(points)")
        }
        game.cellPoints[24] = 33
        #expect(game.usableCell(for: bratt) == nil, "a jammed door needs the crowbar")
        game.units[bratt].equipment.append(Loadout.Item.crowbar)
        #expect(game.usableCell(for: bratt) == GridPoint(0, 1))
    }
}

@Suite struct ActionTests {
    @Test func defenseModeNeedsTwoPointsTakesAllOfThemAndNeedsAProjectileWeapon() throws {
        var state = try game()
        let bratt = state.squad[0].id
        try state.defend(bratt)
        #expect(state.units[bratt].actionPoints == 0 && state.units[bratt].defending && state.units[bratt].defenceOrder == 1, "`0x473341`: the points go to 0")
        #expect(throws: GameState.ActionFailure.needsActionPoints(2)) { try state.defend(bratt) }
        var one = try game()
        one.units[one.squad[0].id].actionPoints = 1
        #expect(throws: GameState.ActionFailure.needsActionPoints(2)) { try one.defend(one.squad[0].id) }

        // The Heavy Machine Gun is a projectile weapon but its record's Def column is even (`0x4753e0`): no defence; the laser's is odd.
        var heavy = try game()
        heavy.units[heavy.squad[0].id].weaponID = 5
        #expect(throws: GameState.ActionFailure.noDefendMode) { try heavy.defend(heavy.squad[0].id) }
        var laser = try game()
        laser.units[laser.squad[0].id].weaponID = 10
        try laser.defend(laser.squad[0].id)
    }

    @Test func aDefendingUnitFiresAtAnAlienThatComesIntoRange() throws {
        var state = try game(units: [alien(x: 12, y: 1)])
        let bratt = state.squad[0].id
        state.units[0].hitPoints = 60   // it must live through the fire for the turn to go on
        try state.turn(bratt, to: .east)
        try state.defend(bratt)
        var rng = Seeded(state: 8)
        try state.endTurn(using: &rng)
        #expect(state.eventLog.contains { $0.contains("fires in defense") }, "\(state.eventLog)")
        #expect(!state.units[bratt].defending, "the mode ends with the turn")
    }

    @Test func aDefenderWithABayonetAnswersAnAdjacentAlienWithItAndSpendsNoAmmunition() throws {
        var state = try game(units: [alien(x: 3, y: 0)])
        state.units[0].hitPoints = 99
        let soldier = state.squad[2].id
        state.units[soldier].weaponID = 2
        state.units[soldier].ammunition = 10
        state.units[soldier].facing = .east
        try state.defend(soldier)
        var rng = Seeded(state: 4)
        state.reactionFire(against: 0, using: &rng)
        #expect(state.eventLog.contains { $0.contains("fires in defense") }, "\(state.eventLog)")
        #expect(state.units[soldier].ammunition == 10 && state.units[soldier].defending, "the bayonet takes no ammunition")
    }

    @Test func defendersFireInTheOrderTheyWentIntoDefenceOnceEachAndForNoPoints() throws {
        // `0x46cca0` walks the defenders by `+0x59` (the count `0x478500` made), one shot each, and takes no action points.
        var state = try game(units: [alien(x: 8, y: 1)])
        state.units[0].hitPoints = 99
        let first = state.squad[1].id, second = state.squad[0].id
        for id in [first, second] { state.units[id].facing = .east }
        try state.defend(first)
        try state.defend(second)
        #expect(state.units[first].defenceOrder == 1 && state.units[second].defenceOrder == 2)
        var rng = Seeded(state: 3)
        state.reactionFire(against: 0, using: &rng)
        let fired = state.eventLog.filter { $0.contains("fires in defense") }
        #expect(fired.count == 2 && fired[0].hasPrefix(state.units[first].name) && fired[1].hasPrefix(state.units[second].name), "\(fired)")
        #expect(state.units[first].actionPoints == 0 && state.units[second].actionPoints == 0)
    }

    @Test func aDefenderOutOfAmmunitionLeavesDefenceAfterItsShot() throws {
        var state = try game(units: [alien(x: 8, y: 1)])
        state.units[0].hitPoints = 99
        let soldier = state.squad[0].id
        state.units[soldier].facing = .east
        try state.defend(soldier)
        state.units[soldier].ammunition = 1
        var rng = Seeded(state: 3)
        state.reactionFire(against: 0, using: &rng)
        #expect(state.units[soldier].ammunition == 0 && !state.units[soldier].defending && state.units[soldier].defenceOrder == 0, "`0x46ce0e`: no ammunition left ends the defence (`0x4104a0`, order 0)")
    }

    @Test func aShotIsAnsweredLikeAMove() throws {
        // `0x473224` / `0x40a5ac`: after an attack the other side's defenders fire at the attacker.
        func unit(x: Int, weapon: Int) -> LevelMap.Unit {
            LevelMap.Unit(name: "Ray'Ther", index: 0, typeID: 50, owner: .computer, x: x, y: 1, movementPoints: 6, hitPoints: 2, firePoints: 255,
                          frontArmour: 0, rearArmour: 0, weapon: weapon, ammunition: 7, skills: Skills(), equipment: [], record: [])
        }
        var state = try game(units: [unit(x: 6, weapon: 20), unit(x: 9, weapon: 0)])
        state.units[0].hitPoints = 99
        let soldier = state.squad[0].id
        state.units[soldier].facing = .east
        state.units[1].defending = true
        state.units[1].defenceOrder = 1
        state.units[1].facing = .west
        var rng = Seeded(state: 9)
        let before = state.units[1].ammunition
        _ = try state.attack(soldier, target: 0, using: &rng)
        #expect(state.units[1].ammunition == before - 1 && state.eventLog.contains { $0.contains("fires in defense") }, "\(state.eventLog)")
    }

    /// The Cy'Coo (special 1, armour 100 front and rear) is immune until it attacks: `0x46b96d` clears its armour bytes as the attack starts, so the soldiers in defence, whose fire answers the attack, hurt it.
    @Test func aCyCooOpensItsArmourWhenItAttacksSoTheDefendersCanHurtIt() throws {
        func cyCoo(x: Int) -> LevelMap.Unit {
            LevelMap.Unit(name: "Cy'Coo", index: 0, typeID: 55, owner: .computer, x: x, y: 1, movementPoints: 6, hitPoints: 40, firePoints: 255,
                          frontArmour: 100, rearArmour: 100, weapon: 2, ammunition: 255, skills: Skills(), equipment: [], record: [])
        }
        var state = try game(units: [cyCoo(x: 6)])
        let soldier = state.squad[0].id
        state.units[soldier].facing = .east
        state.units[soldier].hitPoints = 99
        try state.defend(soldier)
        #expect(state.units[0].frontArmour == 100 && state.units[0].rearArmour == 100)
        var rng = Seeded(state: 5)
        _ = try state.shoot(0, at: soldier, using: &rng)
        #expect(state.units[0].frontArmour == 0 && state.units[0].rearArmour == 0, "its armour is open from the attack on")
        state.reactionFire(against: 0, using: &rng)
        #expect(state.eventLog.contains { $0.contains("fires in defense") }, "\(state.eventLog)")
        #expect(state.units[0].hitPoints < 40, "the defender's fire hurts it: \(state.eventLog)")
    }

    /// The Spore Cannon (weapon special 6) is aimed at the cell the target stood on when its side's turn began (`+0x51`/`+0x52`, `0x46a2b3`, `0x4302a8`): the range and the line are those of that cell, and the shell lands there, so a soldier who has
    /// stepped away is not hit and a shell that finds nobody is a shot at the empty cell.
    @Test func aSporeCannonAimsAtWhereTheTargetStoodWhenItsTurnBegan() throws {
        let cyCoo = LevelMap.Unit(name: "Cy'Coo", index: 0, typeID: 55, owner: .computer, x: 12, y: 1, movementPoints: 6, hitPoints: 40, firePoints: 255,
                                  frontArmour: 100, rearArmour: 100, weapon: 25, ammunition: 255, skills: Skills(), equipment: [], record: [])
        var state = try game(units: [cyCoo])
        let soldier = state.squad[0].id
        let start = try #require(state.units[soldier].position)
        #expect(state.units[soldier].turnStart == start)
        state.units[soldier].position = start &+ GridPoint(0, 0)
        let before = try #require(state.attackPreview(attacker: 0, target: soldier))
        state.units[soldier].position = GridPoint(start.x + 6, 1)   // stepped six cells toward it
        let after = try #require(state.attackPreview(attacker: 0, target: soldier))
        #expect(after.distance == before.distance, "the range is still that of the cell it started the turn on")
        state.units[soldier].hitPoints = 99
        var rng = Seeded(state: 3)
        state.happenings.removeAll()
        _ = try state.shoot(0, at: soldier, using: &rng)
        #expect(state.units[soldier].hitPoints == 99, "it is not where the shell lands")
        let shots = state.happenings.compactMap { happening -> Int? in if case .shot(_, let target, _, _, _, _, _, _) = happening { target } else { nil } }
        #expect(shots == [GameState.cellTarget(start)], "a shot at the empty cell: \(shots)")
    }

    /// The player's click passes the unit's own cell to the shot function (`0x473197`), so a Spore Cannon taken over by the Enhanced Laser Gun hits where the target stands, with the chance worked out from its old cell.
    @Test func aTakenOverSporeCannonHitsWhereTheTargetStands() throws {
        let cyCoo = LevelMap.Unit(name: "Cy'Coo", index: 0, typeID: 55, owner: .computer, x: 12, y: 1, movementPoints: 6, hitPoints: 40, firePoints: 255,
                                  frontArmour: 100, rearArmour: 100, weapon: 25, ammunition: 255, skills: Skills(), equipment: [], record: [])
        var state = try game(units: [cyCoo, alien(x: 20, y: 1)])
        state.units[0].owner = .human(player: 1)
        state.units[0].actionPoints = 20
        state.units[1].position = GridPoint(16, 1)   // no longer on the cell it began its side's turn on
        var rng = Seeded(state: 3)
        state.happenings.removeAll()
        _ = try state.shoot(0, at: 1, using: &rng)
        let shots = state.happenings.compactMap { happening -> Int? in if case .shot(_, let target, _, _, _, _, _, _) = happening { target } else { nil } }
        #expect(shots == [1], "the shell goes to the unit: \(shots)")
    }

    /// Each side's units are stamped when that side's turn begins (`0x478230` runs for the owner whose turn it is): the squad's during the computer's turn is where it stood when the player's turn began, and the computer's cells
    /// are those it starts its own turn on.
    @Test func eachSidesTurnStartCellIsStampedWhenItsOwnTurnBegins() throws {
        var state = try game(units: [alien(x: 23, y: 1)])
        let soldier = state.squad[0].id
        let start = try #require(state.units[soldier].position)
        state.units[0].position = GridPoint(22, 1)
        var rng = Seeded(state: 1)
        try state.endTurn(using: &rng)
        #expect(state.units[0].turnStart == GridPoint(22, 1), "the alien's stamp is where it began the computer's turn, wherever it moved after")
        #expect(state.units[soldier].turnStart == state.units[soldier].position && state.units[soldier].turnStart == start, "the new player's turn stamped the soldier")
    }

    /// The computer's attack step ends by setting the armour bytes back to the type's (`0x40a5bd`, `0x40a5c6`): the Cy'Coo is open for the shot and the soldiers' answer only.
    @Test func aCyCooIsArmouredAgainWhenItsAttackStepIsOver() throws {
        let cyCoo = LevelMap.Unit(name: "Cy'Coo", index: 0, typeID: 55, owner: .computer, x: 6, y: 1, movementPoints: 6, hitPoints: 40, firePoints: 255,
                                  frontArmour: 100, rearArmour: 100, weapon: 2, ammunition: 255, skills: Skills(), equipment: [], record: [])
        var state = try game(units: [cyCoo])
        let soldier = state.squad[0].id
        state.units[soldier].facing = .east
        state.units[soldier].hitPoints = 99
        try state.defend(soldier)
        var rng = Seeded(state: 5)
        state.runComputerTurn(using: &rng)
        #expect(state.eventLog.contains { $0.contains("Cy'Coo") }, "it attacked: \(state.eventLog)")
        #expect(state.units[0].frontArmour == 100 && state.units[0].rearArmour == 100, "armoured again after the step")
        #expect(state.units[0].hitPoints < 40 || state.eventLog.contains { $0.contains("fires in defense") }, "the soldier's answer came while it was open: \(state.eventLog)")
    }

    /// The move step returns without setting the unit's "acted" flag when the path crosses another unit (`0x40abc1`): the unit behind keeps its points and is tried again once the one in front has moved, so both go.
    @Test func aUnitWhosePathIsBlockedByItsMateGoesOnceTheMateHasMoved() throws {
        let corridor = ["#" + String(repeating: "#", count: 23), "DDD" + String(repeating: ".", count: 21), String(repeating: "#", count: 24)]
        var game = GameState(map: map(corridor, units: [alien(x: 11, y: 1), alien(x: 10, y: 1)]), rules: rules)
        for (index, soldier) in game.squad.enumerated() { try game.place(soldier.id, at: game.deploymentCells[index]) }
        try game.startMission()
        var rng = Seeded(state: 9)
        game.runComputerTurn(using: &rng)
        let behind = try #require(game.units[0].position), front = try #require(game.units[1].position)
        #expect(front.x < 10, "the one in front walked: \(front)")
        #expect(behind.x < 11, "the one behind walked too once the way was free: \(behind)")
    }

    @Test func aBannerGivesItsSideNearbyOnePointAndAllRoundFire() throws {
        // `0x475160` calls `0x46fad0` and adds a point; the same test lets a defender ignore the arc.
        var state = try game(units: [alien(x: 8, y: 1)])
        state.units[0].hitPoints = 99
        let bearer = state.squad[1].id, near = state.squad[0].id
        state.units[bearer].equipment.append(Loadout.Item.banner)
        #expect(state.movementAllowance(of: near) == state.units[near].maxActionPoints + 1, "within 3 cells")
        #expect(state.movementAllowance(of: state.squad[2].id) == state.units[state.squad[2].id].maxActionPoints + 1)
        state.units[near].facing = .west   // turned away from the alien in the east
        state.units[near].actionPoints = state.units[near].maxActionPoints
        try state.defend(near)
        var rng = Seeded(state: 3)
        state.reactionFire(against: 0, using: &rng)
        #expect(state.eventLog.contains { $0.contains("fires in defense") }, "the banner's side fires in every direction")
    }

    @Test func fightingStrengthComesBackOnePointATurnAndTwoNearABanner() throws {
        // `0x478230`: below its maximum a unit gains one a turn when it has any, two near its side's banner, and a rest adds one; a unit at 0 gets back only through a rest or a banner.
        var state = try game()
        let a = state.squad[0].id, b = state.squad[1].id, c = state.squad[2].id
        state.units[a].firePoints = 1; state.units[b].firePoints = 0; state.units[c].firePoints = 0
        state.units[b].equipment.append(Loadout.Item.banner)
        try state.endTurn()
        #expect(state.units[a].firePoints == 3, "banner within three cells: 1 + 2")
        #expect(state.units[b].firePoints == 2 && state.units[c].firePoints == 2, "0 + 2 with the banner")
        var plain = try game()
        let p = plain.squad[0].id
        plain.units[p].firePoints = 0
        try plain.endTurn()
        #expect(plain.units[p].firePoints == 0, "no banner, nothing at 0")
        plain.units[p].firePoints = 1
        try plain.endTurn()
        #expect(plain.units[p].firePoints == 2)
    }

    @Test func aKillsExperienceFallsWithTheSoldiersScore() {
        // `0x47afd0`: figure x (top - top x score / 72) below 72, the figure up to 108, half of it above; 4, 3 or 1 on the three difficulties; the sum cut to a whole number and to 144.
        #expect(GameState.experienceScore(after: 2, total: 12, difficulty: 0) == 12 + 2 * (4 - 4 * 12 / 72))
        #expect(GameState.experienceScore(after: 2, total: 12, difficulty: 2) == 12 + 2 * (1 - 1 * 12 / 72))
        #expect(GameState.experienceScore(after: 3, total: 72, difficulty: 0) == 75, "the figure itself from 72 to 108")
        #expect(GameState.experienceScore(after: 3, total: 120, difficulty: 0) == 121, "half of 3 is 1.5 and the sum 121.5 is cut")
        #expect(GameState.experienceScore(after: 1, total: 120, difficulty: 0) == 120, "a figure of 1 gives nothing at all up there")
        #expect(GameState.experienceScore(after: 9, total: 140, difficulty: 0) == 144)
    }

    @Test func aLaidMineIsAMineLikeAnyOther() throws {
        // The Mine Thrower's impact (`0x40d776`) calls `0x42fa70` with the cell alone: the mine has no owner, and `ExecuteBomb` goes off under whoever steps on it.
        var state = try game(units: [alien(x: 9, y: 1)])
        let soldier = state.squad[0].id, other = state.squad[1].id
        state.units[soldier].weaponID = 42; state.units[soldier].ammunition = 5; state.units[soldier].facing = .east
        var rng = Seeded(state: 4)
        let cell = GridPoint(6, 1)
        try state.place(soldier, at: cell, using: &rng)
        #expect(state.mines.count == 1 && state.units[soldier].ammunition == 4 && state.units[soldier].actionPoints == 0)
        #expect(!state.placementTargets(for: soldier).contains(cell), "only a cell with nothing on it")
        state.units[0].position = GridPoint(7, 1)
        state.units[0].hitPoints = 100
        state.triggerMines(of: other, along: [cell], using: &rng)   // the layer's own side sets it off
        #expect(state.mines.isEmpty && state.units[0].hitPoints < 100, "the blast reaches the cells round it")
    }

    @Test func theEnergyFieldIsOfferedOnUnitsOnly() throws {
        // `0x4300e4`: the attack map marks units (of either side), never an empty cell; the shortest range is 1, so not the gunner's own.
        var state = try game(units: [alien(x: 9, y: 1)])
        let shooter = state.squad[0].id
        state.units[shooter].weaponID = 43; state.units[shooter].ammunition = 2
        let targets = state.placementTargets(for: shooter)
        #expect(targets.contains(state.squad[1].position!) && targets.contains(GridPoint(9, 1)))
        #expect(!targets.contains(state.units[shooter].position!) && targets.allSatisfy { state.unit(at: $0) != nil })
    }

    @Test func aSpiderLaunchedAtACellBecomesAUnitTheSquadControls() throws {
        var state = try game()
        let soldier = state.squad[0].id
        state.units[soldier].weaponID = 46; state.units[soldier].ammunition = 5
        var rng = Seeded(state: 4)
        let before = state.units.count
        try state.place(soldier, at: GridPoint(6, 1), using: &rng)
        #expect(state.units.count == before + 1 && state.units.last?.typeID == 24 && state.units.last?.isHuman == true && state.units.last?.position == GridPoint(6, 1))
        #expect(state.units.last?.actionPoints == 0, "it is controlled in the turns after")
    }

    @Test func anEnergyFieldIsOneShieldedCellThatOnlyATechnicalProblemTakesDown() throws {
        // `0x42fb90` puts `A_SHILD.3DI` on the aimed cell (state 3); a unit on it takes no damage (`0x46bbf8`) and the shield goes only on a weapon's roll 30 (`0x46d374`, inside `0x46d1b0`; firing does not take it down). Revitalising and standing still are the manual's.
        var state = try game(units: [alien(x: 9, y: 1)])
        let shooter = state.squad[0].id, other = state.squad[1].id
        state.units[shooter].weaponID = 43; state.units[shooter].ammunition = 10
        state.units[other].firePoints = 0
        var rng = Seeded(state: 4)
        let cell = state.units[other].position!
        // The field is put on the cell of the soldier standing there (a unit is not an obstacle for it).
        state.units[shooter].position = GridPoint(cell.x - 1, cell.y)
        try state.place(shooter, at: cell, using: &rng)
        #expect(state.fields.count == 1 && state.inField(other) && !state.inField(shooter) && state.units[other].firePoints == 3, "one cell, revitalised")
        #expect(throws: GameState.Failure.inEnergyField) { try state.move(other, to: GridPoint(cell.x, cell.y + 1)) }
        let hitPoints = state.units[other].hitPoints
        let result = state.hit(other, by: 0, weapon: GameRules.Weapon(id: 20, name: "x", rangeMin: 1, rangeMax: 1, accuracy: 100, damage: 10, defenseModifier: 0, requirement: Skills(), actionPoints: 1, type: 3, techLevel: 0, ammunition: 255, heat: 255, cost: 0, special: 0, parameter: 0), damage: 10, paralysing: false, using: &rng)
        #expect(result.damage == 0 && state.units[other].hitPoints == hitPoints, "no damage in the field")
        try state.endTurn()
        #expect(state.fields.count == 1 && state.fields[0].phase == 1, "made with phase 2, one turn start counts it down (`0x42ed60`)")
        var later = state
        try later.endTurn()
        #expect(later.fields.isEmpty, "the second turn start takes it down")
        // A weapon at its heat limit that rolls 30 takes the shield on its unit's cell down; any other roll leaves it.
        var found = false
        for seed in 1...400 {
            var probe = state
            probe.units[other].position = cell
            probe.units[other].weaponID = 0
            guard let limit = probe.heatLimit(of: other) else { continue }
            probe.units[other].heat = limit
            var generator = Seeded(state: UInt64(seed))
            try? probe.rollWeaponMalfunction(of: other, limit: limit, using: &generator)
            let technical = probe.eventLog.last?.contains("technical problems") == true
            #expect(probe.fields.isEmpty == technical)
            found = found || technical
        }
        #expect(found, "some seed rolls 30")
    }

    @Test func parabombsLayMinesOnFreeCellsAndAlienTreadingOnOneIsBlownUp() throws {
        var state = try game(units: [alien(x: 9, y: 1)])
        var rng = Seeded(state: 11)
        state.dropMines(x: 4, y: 0, w: 5, h: 2, using: &rng)
        #expect(!state.mines.isEmpty && state.mines.count <= 60 && state.mines.allSatisfy { (4...8).contains($0.cell.x) && (0...1).contains($0.cell.y) }, "an area of 5 x 2 cells from (4, 0)")
        #expect(Set(state.mines.map(\.cell)).count == state.mines.count, "one mine to a cell")
        #expect(!state.mines.contains { state.unit(at: $0.cell) != nil }, "never under a unit")
        // The soldiers' move map refuses a mine cell, the aliens' does not (`0x430ceb`).
        let soldier = state.squad[0].id
        let mine = state.mines[0].cell
        #expect(state.moveMap(for: soldier)?.isReached(mine) != true)
        // An alien ending a step on one sets it off: the blast hurts it (30) and the soldier beside it; the mine is gone.
        state.units[0].position = mine; state.units[0].hitPoints = 100
        let neighbour = GridPoint(mine.x + 1, mine.y)
        state.units[soldier].position = neighbour; state.units[soldier].hitPoints = 100
        state.triggerMines(of: 0, along: [mine], using: &rng)
        #expect(!state.mines.contains { $0.cell == mine } && state.units[0].hitPoints < 100 && state.units[soldier].hitPoints < 100, "the blast reaches the neighbours")
        #expect(state.happenings.contains { if case .blast(let cell) = $0 { cell == mine } else { false } })
    }

    @Test func aMineBlastAlwaysMeetsTheFrontArmour() throws {
        // `ExecuteBomb` (`0x4704b6`) gives the damage roll the direction 0xff, which matches neither rear facing of the victim, so a Gore'Ther (armour 100 in front, 0 behind) is never hurt by a mine
        // whichever way it faces (the project passed the victim's own facing, which always counted as "from behind": the Gore'Thers of "Way to the Fort A" died on the mines).
        var rng = Seeded(state: 5)
        for facing in Facing.allCases {
            var state = try game(units: [alien(x: 9, y: 1)])
            state.units[0].frontArmour = 100; state.units[0].rearArmour = 0; state.units[0].hitPoints = 4; state.units[0].facing = facing
            let cell = state.units[0].position!
            state.mines = [GameState.Mine(cell: cell)]
            state.triggerMines(of: 0, along: [cell], using: &rng)
            #expect(state.units[0].isAlive && state.units[0].hitPoints == 4, "facing \(facing)")
        }
    }

    @Test func aFlameThrowersMarkLeavesNineFiresThatCloseTheirCellsToEveryoneAndReplaceMines() throws {
        // `0x42f840` called nine times round the aim (phase 4 centre, 3 ring); the move map closes a cell on fire to every unit (`0x430cd5`).
        // The field is two rows high, so the ring is cut by its edges: the aim in the top row leaves 6 cells.
        var state = try game(units: [alien(x: 14, y: 0)])
        let aim = GridPoint(8, 0)
        state.mines = [GameState.Mine(cell: GridPoint(9, 0))]
        let burned = state.ignite(around: aim).burned
        #expect(state.fires.count == 6 && state.fires.first { $0.cell == aim }?.phase == 4 && state.fires.filter { $0.phase == 3 }.count == 5)
        #expect(state.mines.isEmpty && burned == [GridPoint(9, 0)], "the fire replaces a mine")
        #expect(state.ignite(around: aim).lit.isEmpty, "cells already burning are not lit again")
        let soldier = state.squad[0].id
        for fire in state.fires { #expect(state.moveMap(for: soldier)?.isReached(fire.cell) != true) }
        #expect(state.moveMap(for: 0)?.isReached(aim) != true, "closed to the aliens as well")
    }

    @Test func aMineGoingOffLeavesTheMineBesideIt() throws {
        // `ExecuteBomb` (`0x4702c0`) damages units only: no chain.
        var state = try game(units: [alien(x: 14, y: 6)])
        let target = state.units.first { !$0.isHuman }!.id
        state.mines = [GameState.Mine(cell: GridPoint(8, 3)), GameState.Mine(cell: GridPoint(9, 3))]
        var generator = SystemRandomNumberGenerator()
        state.triggerMines(of: target, along: [GridPoint(8, 3)], using: &generator)
        #expect(state.mines.map(\.cell) == [GridPoint(9, 3)])
    }

    @Test func explosivesBlowTheCarrierUpWithTheirTarget() throws {
        // The strike list of weapon 17 holds the shooter's own cell at full damage (`AreaOfEffect`): a spider with one hit point does not survive its own attack.
        var state = try game(units: [alien(x: 1, y: 1)])
        let soldier = state.squad[0].id
        state.units[soldier].weaponID = 17; state.units[soldier].hitPoints = 1; state.units[soldier].ammunition = 255
        state.units[0].hitPoints = 99
        var rng = Seeded(state: 4)
        _ = try state.attack(soldier, target: 0, using: &rng)
        #expect(!state.units[soldier].isAlive)
    }

    @Test func aDefenderIgnoresAliensBehindIt() throws {
        var state = try game(units: [alien(x: 12, y: 1)])
        let bratt = state.squad[0].id
        try state.turn(bratt, to: .west)   // facing away from the alien in the east
        try state.defend(bratt)
        var rng = Seeded(state: 8)
        try state.endTurn(using: &rng)
        #expect(!state.eventLog.contains { $0.contains("fires in defense") })
    }

    @Test func restingSpendsAllPointsAndGivesOneMoreNextTurn() throws {
        var state = try game()
        let soldier = state.squad[1].id
        try state.rest(soldier)
        #expect(state.units[soldier].actionPoints == 0)
        try state.endTurn()
        #expect(state.units[soldier].actionPoints == 4 && state.turn == 2)
        try state.endTurn()
        #expect(state.units[soldier].actionPoints == 3, "the bonus lasts one turn")

        let mover = state.squad[0].id
        try state.move(mover, to: GridPoint(0, 1))
        #expect(throws: GameState.ActionFailure.alreadyMoved) { try state.rest(mover) }

        // The rule is the state byte +0x39 (`0x472641`), not the points: a stimulant, which gives points, makes a unit that has acted too, and a unit rests once a turn.
        let drinker = state.squad[2].id
        try state.takeStimulant(drinker)
        #expect(throws: GameState.ActionFailure.alreadyMoved) { try state.rest(drinker) }
        let turned = state.squad[1].id
        try state.turn(turned, to: .west)   // turning is no action
        try state.rest(turned)
        #expect(throws: GameState.ActionFailure.alreadyMoved) { try state.rest(turned) }
    }

    @Test func stimulantsAddActionPointsAndAreUsedUp() throws {
        var state = try game()
        let soldier = state.squad[2].id   // carries a light stimulant
        try state.takeStimulant(soldier)
        #expect(state.units[soldier].actionPoints == 4 && !state.units[soldier].equipment.contains(Loadout.Item.lightStimulant))
        #expect(throws: GameState.ActionFailure.noStimulant) { try state.takeStimulant(soldier) }

        var heavy = try game()
        let other = heavy.squad[1].id
        heavy.units[other].equipment = [Loadout.Item.heavyStimulant]
        heavy.units[other].firePoints = 1
        heavy.refreshLimits(of: other)
        #expect(heavy.units[other].maxActionPoints == 2)
        try heavy.takeStimulant(other)
        #expect(heavy.units[other].firePoints == 1 && heavy.units[other].maxActionPoints == 2, "the executable gives the stimulant no effect on the fire points (`0x4785b0`)")
        #expect(heavy.units[other].actionPoints == 2 + 2)
        var spent = try game()
        let tired = spent.squad[2].id
        spent.units[tired].actionPoints = 0
        #expect(throws: GameState.ActionFailure.needsActionPoints(1)) { try spent.takeStimulant(tired) }
    }

    @Test func medicKitsHealOneOrThreeHitPointsAndTheUnitInFront() throws {
        var state = try game()
        let bratt = state.squad[0].id
        #expect(throws: GameState.ActionFailure.nothingToHeal) { try state.heal(bratt) }
        state.units[bratt].hitPoints = 2
        try state.heal(bratt)
        #expect(state.units[bratt].hitPoints == 3 && state.units[bratt].actionPoints == 2, "small kit: one point, one action point")

        // Bratt faces the soldier at (1, 0) and heals them.
        let neighbour = state.squad[1].id
        state.units[neighbour].hitPoints = 1
        try state.turn(bratt, to: .east)
        state.units[bratt].hitPoints = state.units[bratt].maxHitPoints
        try state.heal(bratt)
        #expect(state.units[neighbour].hitPoints == 2)

        state.units[bratt].equipment = [Loadout.Item.largeMedicKit]
        state.units[neighbour].hitPoints = 1
        try state.heal(bratt)
        #expect(state.units[neighbour].hitPoints == 4, "large kit: three points (`0x4753c0`)")
        #expect(throws: GameState.ActionFailure.noMedicKit) { try state.heal(state.squad[2].id) }
    }

    @Test func injuriesLowerFightingStrengthAndWithItTheActionPoints() throws {
        var state = try game(units: [alien(x: 1, y: 1)])
        let target = state.squad[1].id   // light combat gun, light armour (3 front, 2 rear): claws do at most 2
        // Hit it with something that gets through armour: a laser from the alien's side.
        state.units[0].weaponID = 10
        state.units[0].firePoints = 255
        var rng = Seeded(state: 2)
        for _ in 0..<3 {
            state.units[target].hitPoints = 200   // a survivor: a kill takes no fighting strength (`0x46bf3c`)
            let before = state.units[target].firePoints
            _ = try? state.shoot(0, at: target, using: &rng)
            #expect(state.units[target].firePoints <= before)
        }
        #expect(state.units[target].firePoints < 3, "wounds cost fighting strength")
        #expect(state.units[target].maxActionPoints <= 3)
    }
}

@Suite struct StatisticsTests {
    @Test func theResultIsKillsTimesDifficultyLessTwiceTheLossesPlusTheVerdict() {
        #expect(MissionStatistics(kills: 10, losses: 0).result(difficulty: 1, bonus: 100) == 120, "the real report: 10 kills, Result 120")
        #expect(MissionStatistics(kills: 10, losses: 2).result(difficulty: 2, bonus: 100) == 126)
        #expect(MissionStatistics(kills: 3, losses: 1).result(difficulty: 0, bonus: -100) == -99, "a lost mission")
    }

    @Test func aKillCountsForTheShooterAndTheCountersTakeTheDeathsInOnce() throws {
        var state = try game(units: [alien(x: 5, y: 1)])
        let soldier = state.squad[0].id
        state.units[0].hitPoints = 0   // the alien (unit 0 of the map) is dead
        state.settleDeaths(killer: soldier)
        state.settleDeaths(killer: soldier)
        #expect(state.statistics == MissionStatistics(kills: 1, losses: 0, fallen: 0))
        // A soldier killed by the enemy is a loss and a fallen.
        state.units[state.squad[1].id].hitPoints = 0
        state.settleDeaths(killer: 0)
        #expect(state.statistics == MissionStatistics(kills: 1, losses: 1, fallen: 1))
        #expect(state.report.kills == 1 && state.report.losses == 1 && state.report.fallen == 1 && state.report.decorations == 1)
    }

    @Test func aWeaponsTechnicalProblemsKillTheShooterAndCountOnlyAsALoss() throws {
        let state = try game()
        var found = false
        for seed in 1...400 {
            var probe = state
            let shooter = probe.squad[1].id
            probe.units[shooter].weaponID = 0
            guard let limit = probe.heatLimit(of: shooter) else { continue }
            probe.units[shooter].heat = limit
            var generator = Seeded(state: UInt64(seed))
            do { try probe.rollWeaponMalfunction(of: shooter, limit: limit, using: &generator) } catch GameState.AttackFailure.technicalProblems {
                found = true
                #expect(!probe.units[shooter].isAlive)
                #expect(probe.statistics == MissionStatistics(kills: 0, losses: 1, fallen: 0), "the script-style death: a loss only")
                break
            } catch {}
        }
        #expect(found, "some seed rolls 30")
    }
}

@Suite struct ScriptCreatedTypesTests {
    @Test func theTypesAScriptPutsOnTheMapAreKnownBeforeTheFirstComes() {
        let script = MissionScript(text: """
            :NextTurn;
            >EnvVarGreaterNum (_B,1);
            InsertUnit (255,50,"",2,0,9,11,2);
            InsertUnitWithGroup (0,21,"Dr.Reich",0,0,16,37,5);
            GroundUnit (1,1,2,2,55);
            RoofUnit (19,25,20,58);
            <
            [END]
            """)
        #expect(script.createdUnitTypes == [50, 21, 55, 58])
    }
}

/// The ground's turn-start update (`0x470ab0`, `0x42ed60`, `0x4157b0`; `Glows.swift`).
@Suite struct GroundUpdateTests {
    @Test func aGlowTurnsRedAtTheNextTurnStartAndBurstsAtTheOneAfter() throws {
        // Bratt stands on (0, 0), the soldiers on (1, 0) and (2, 0): the glow on (2, 0) reaches the cells (1, 0) and (2, 0) but not Bratt's; the shield on (1, 0) keeps its soldier safe.
        var state = try game()
        var rng = Seeded(state: 1)
        let (bratt, shielded, victim) = (state.squad[0].id, state.squad[1].id, state.squad[2].id)
        let cell = GridPoint(2, 0)
        state.setGroundFire(x: cell.x, y: cell.y, z: 0, w: 1, h: 1, count: 5, using: &rng)   // (x, y, z, w, h, count): one cell, tried five times
        #expect(state.glows.map(\.kind) == [2] && state.glows[0].model == "GLOW1.3DI", "one glow a cell, of kind 2")
        state.units[bratt].position = GridPoint(0, 0)
        try state.endTurn()
        #expect(state.glows.map(\.kind) == [1] && state.glows[0].model == "GLOW2.3DI", "GLOW2 after the first turn start")
        #expect(state.squad.allSatisfy { $0.isAlive })
        state.addShield(at: GridPoint(1, 0))   // the field of a Plasma Gun; it also has a turn start left
        try state.endTurn()
        #expect(state.glows.isEmpty, "burst at the second")
        #expect(!state.units[victim].isAlive && state.units[shielded].isAlive && state.units[bratt].isAlive, "the unit on the glow's cell dies, the shielded one and the one outside do not")
        #expect(state.statistics.losses == 0 && state.statistics.fallen == 0, "no counter is called by the burst")
        #expect(state.happenings.contains { if case .glowBurst(cell, let victims, true, _) = $0 { return victims == [victim] }; return false })
    }

    @Test func aFireBurnsDownAndAShieldWearsOff() throws {
        var state = try game()
        state.ignite(around: GridPoint(10, 1))
        #expect(state.fires.count == 6 && state.fires.filter { $0.phase == 4 }.count == 1, "the map has two rows: three columns of two cells")
        try state.endTurn(); try state.endTurn()
        #expect(state.fires.count == 6 && state.fires.allSatisfy { $0.phase <= 2 })
        try state.endTurn()
        #expect(state.fires.count == 1 && state.fires[0].phase == 1, "the ring (phase 3) is gone after three turn starts, the centre has one more")
        try state.endTurn()
        #expect(state.fires.isEmpty)
    }
}

@Suite struct SqueeCooTests {
    private func squee(x: Int, y: Int, hitPoints: Int = 7) -> LevelMap.Unit {
        LevelMap.Unit(name: "Squee'Coo", index: 0, typeID: 57, owner: .computer, x: x, y: y, movementPoints: 6, hitPoints: hitPoints, firePoints: 255,
                      frontArmour: 0, rearArmour: 0, weapon: 20, ammunition: 255, skills: Skills(), equipment: [], record: [])
    }

    /// `0x46f210`, kind 4, special 9 (called by the hit dispatcher `0x40da52` for a unit hit, damaged and alive): hit down to 5 hit points or fewer by a weapon of type 1, 2 or 4, the Squee'Coo is taken off the map and a Squee'Ther (type 54, player
    /// 0xff) stands on its cell with its group; no kill or loss is counted.
    @Test func aSqueeCooHitDownToFiveTurnsIntoASqueeTher() throws {
        for seed in 1...200 {
            var state = try game(units: [squee(x: 4, y: 1)])
            let shooter = state.squad[0].id, old = state.units.firstIndex { $0.typeID == 57 }!
            state.units[old].group = 7
            state.units[shooter].weaponID = 0
            #expect([1, 2, 4].contains(state.rules.weapons[0]?.type ?? 0), "the test's weapon is of a type the transformation wants")
            var rng = Seeded(state: UInt64(seed))
            state.units[shooter].position = GridPoint(2, 1)
            guard let result = try? state.shoot(shooter, at: old, using: &rng), result.hit else { continue }
            #expect(state.units[old].hitPoints > 0 || state.units[old].position == nil)
            if result.defenderKilled { continue }   // a lucky roll killed it outright (7 hit points)
            let hurt = 7 - result.damage
            if hurt > 5 { #expect(state.units[old].isAlive && state.units[old].typeID == 57, "still above five: unchanged"); continue }
            #expect(state.happenings.contains { if case .transformed(old, GridPoint(4, 1)) = $0 { true } else { false } }, "taken off the map")
            let new = state.units[old]   // the lowest free record is its own: nothing lower is dead (`0x477830`)
            #expect(new.typeID == 54 && new.owner == .computer && new.position == GridPoint(4, 1) && new.group == 7 && new.hitPoints == 4)
            #expect(state.happenings.contains { if case .transformed(old, GridPoint(4, 1)) = $0 { true } else { false } })
            #expect(state.statistics.kills == 0 && state.statistics.losses == 0, "no kill is counted for the shot that did not kill")
            return
        }
        Issue.record("no seed hit the Squee'Coo down to five or fewer")
    }

    @Test func aWeaponOfAnotherTypeLeavesItAlone() throws {
        var state = try game(units: [squee(x: 4, y: 1)])
        let shooter = state.squad[0].id, old = state.units.firstIndex { $0.typeID == 57 }!
        state.units[old].hitPoints = 5
        state.transformSpecials(survivors: [old], attacker: shooter)
        #expect(state.units[old].typeID == ([1, 2, 4].contains(state.rules.weapons[state.units[shooter].weaponID]?.type ?? 0) ? 54 : 57))
        var other = state
        other.units[old].hitPoints = 6
        other.transformSpecials(survivors: [old], attacker: shooter)
        #expect(other.units[old].hitPoints == 6, "above five: unchanged")
    }

    /// The creator fills **the lowest record whose hit points are 0** (`0x477830`): a dead alien's record before the Squee'Coo's own, which then stays free for the next one made. Record 199 is never handed out.
    @Test func theCreatorTakesTheLowestFreeRecord() throws {
        var state = try game(units: [squee(x: 9, y: 9, hitPoints: 0), squee(x: 4, y: 1)])
        let squeeCoo = try #require(state.units.firstIndex { $0.typeID == 57 && $0.isAlive })
        let deadRecord = try #require(state.units.firstIndex { !$0.isAlive && !$0.isHuman })
        #expect(deadRecord < squeeCoo)
        let shooter = state.squad[0].id
        state.units[squeeCoo].hitPoints = 5
        let count = state.units.count
        state.transformSpecials(survivors: [squeeCoo], attacker: shooter)
        #expect(state.units.count == count, "no record is added")
        #expect(state.units[deadRecord].typeID == 54 && state.units[deadRecord].isAlive && state.units[deadRecord].position == GridPoint(4, 1))
        #expect(!state.units[squeeCoo].isAlive, "its own record is free now")
        #expect(!state.countedDeaths.contains(deadRecord), "the record's old death is not the new unit's")
        let second = state.insertUnit(player: 255, typeID: 54, name: "", at: GridPoint(6, 1), facing: .north, group: 0)
        #expect(second == squeeCoo, "the next one takes the next free record")
        let third = state.insertUnit(player: 255, typeID: 54, name: "", at: GridPoint(7, 1), facing: .north, group: 0)
        #expect(third == count, "none free: after the last")
        var fallen = state
        let soldier = fallen.squad[0].id
        fallen.units[soldier].hitPoints = 0; fallen.units[soldier].position = nil
        for index in fallen.units.indices where index != soldier { fallen.units[index].hitPoints = max(fallen.units[index].hitPoints, 1) }
        #expect(fallen.freeRecord() == soldier, "a fallen soldier's record is free like any other (`0x477830` looks at the hit points only)")
        let before = fallen.report.soldiers.count
        _ = fallen.insertUnit(player: 255, typeID: 54, name: "", at: GridPoint(8, 1), facing: .north, group: 0)
        #expect(!fallen.units[soldier].isHuman && fallen.report.soldiers.count == before, "the report still lists him, as fallen, in his place")
        #expect(fallen.report.soldiers.filter { !$0.survived }.count == 1)
    }
}

/// The unit panel's action buttons are offered by the selected unit's state (`0x472570`): the user's report that the defence button stays when fewer than 2 action points are left.
@Suite struct ActionButtonTests {
    @Test func defenceNeedsTwoActionPointsAndAWeaponForIt() throws {
        var state = try game()
        let id = state.squad[1].id
        state.units[id].actionPoints = 3
        #expect(state.isOffered(.defend, to: id) == (state.rules.weapons[state.units[id].weaponID]?.allowsDefence == true))
        state.units[id].actionPoints = 1
        #expect(!state.isOffered(.defend, to: id), "less than two points: the button is gone")
    }

    @Test func defenceIsTheWeaponRecordsOddDefColumnNotItsType() throws {
        let rules = try GameData(root: GameData.defaultRoot).loadRules()
        for id in [0, 1, 2, 3, 4, 6, 10, 14, 16, 29] { #expect(rules.weapons[id]?.allowsDefence == true, "weapon \(id)") }
        for id in [5, 7, 8, 9, 11, 13, 15, 41, 45] { #expect(rules.weapons[id]?.allowsDefence == false, "weapon \(id)") }
    }

    @Test func theWeaponModeButtonNeedsTheOtherModesPointsAndAmmunition() throws {
        var state = try game()
        let id = state.squad[1].id
        state.units[id].weaponID = 6                       // Rapid Fire Machine Gun; its second mode (41) asks for 2 rounds
        state.units[id].actionPoints = 20
        state.units[id].ammunition = 5
        #expect(state.rules.weaponModeAmmunition[41] == 2)
        #expect(state.isOffered(.weaponMode, to: id))
        state.units[id].ammunition = 1
        #expect(!state.isOffered(.weaponMode, to: id), "one round is not enough for the second mode")
        state.units[id].ammunition = 255
        #expect(state.isOffered(.weaponMode, to: id), "no limit")
    }

    @Test func restIsGoneOnceTheUnitHasActed() throws {
        var state = try game()
        let id = state.squad[1].id
        #expect(state.isOffered(.rest, to: id))
        state.units[id].acted = true
        #expect(!state.isOffered(.rest, to: id))
    }

    @Test func firstAidNeedsAKitAndSomeoneHurt() throws {
        var state = try game()
        let id = state.squad[1].id
        state.units[id].equipment = [Loadout.Item.smallMedicKit]
        state.units[id].actionPoints = 3
        #expect(!state.isOffered(.heal, to: id), "nobody is hurt")
        state.units[id].hitPoints = max(state.units[id].maxHitPoints - 1, 0)
        #expect(state.isOffered(.heal, to: id))
        state.units[id].actionPoints = 0
        #expect(!state.isOffered(.heal, to: id), "no action point left")
        state.units[id].actionPoints = 3
        state.units[id].equipment = []
        #expect(!state.isOffered(.heal, to: id), "no kit")
    }

    @Test func aStimulantNeedsOneActionPointAndTheItem() throws {
        var state = try game()
        let id = state.squad[1].id
        state.units[id].equipment = [Loadout.Item.lightStimulant]
        state.units[id].actionPoints = 1
        #expect(state.isOffered(.stimulant, to: id))
        state.units[id].actionPoints = 0
        #expect(!state.isOffered(.stimulant, to: id))
        state.units[id].actionPoints = 2
        state.units[id].equipment = []
        #expect(!state.isOffered(.stimulant, to: id))
    }

    @Test func useIsOfferedOnlyInFrontOfSomethingToUse() throws {
        var state = try game()
        let id = state.squad[state.squad.count - 1].id
        state.units[id].actionPoints = 3
        let position = try #require(state.units[id].position)
        state.place(id, at: position, facing: .east)
        #expect(!state.isOffered(.use, to: id) || state.usableCell(for: id) != nil)
        let front = position &+ Facing.east.delta
        state.setCellPoints(front, to: 31)
        #expect(state.isOffered(.use, to: id), "a closed door in front")
        state.units[id].actionPoints = 0
        #expect(!state.isOffered(.use, to: id))
    }
}

@Suite struct RegenerationTests {
    @Test func anEeTherHasAllItsHitPointsAgainWhenItsTurnStarts() throws {
        let ee = LevelMap.Unit(name: "Ee'Ther", index: 0, typeID: 53, owner: .computer, x: 23, y: 1, movementPoints: 6, hitPoints: 20, firePoints: 255,
                               frontArmour: 3, rearArmour: 3, weapon: 20, ammunition: 255, skills: Skills(), equipment: [], record: [])
        let other = LevelMap.Unit(name: "Ee'Ther", index: 1, typeID: 53, owner: .computer, x: 25, y: 1, movementPoints: 6, hitPoints: 20, firePoints: 255,
                                  frontArmour: 3, rearArmour: 3, weapon: 20, ammunition: 255, skills: Skills(), equipment: [], record: [])
        var state = try game(units: [ee, other])   // a second one stays an alien, so the mission goes on after the take-over
        let id = try #require(state.units.firstIndex { $0.typeID == 53 })
        state.units[id].hitPoints = 3   // the laser's two points a shot, ten shots over
        var generator = Seeded(state: 7)
        try state.endTurn(using: &generator)
        #expect(state.units[id].hitPoints == 20, "special 2 regenerates (`0x4759b0` -> `0x46f210` kind 5)")

        // Taken over by the Enhanced Laser Gun it regenerates when the player's turn starts, to the type's points plus a twelfth of its experience byte, 15 at most (`0x475240`).
        state.units[id].owner = .human(player: 1)
        state.units[id].experienceTotal = 24
        state.units[id].hitPoints = 3
        try state.endTurn(using: &generator)
        #expect(state.units[id].hitPoints == 15)
    }
}

@Suite struct BroodTests {
    /// `0x46f210` kind 5, special 6: the Tr'Yn makes three Dec'Thers as its side's turn starts.
    @Test func aTrYnBringsForthThreeDecThersEachOfItsTurns() throws {
        let tryn = LevelMap.Unit(name: "Tr'Yn", index: 0, typeID: 58, owner: .computer, x: 23, y: 1, movementPoints: 0, hitPoints: 200, firePoints: 255,
                                 frontArmour: 9, rearArmour: 1, weapon: 20, ammunition: 255, skills: Skills(), equipment: [], record: [])
        var state = try game(units: [tryn])
        let mother = try #require(state.units.firstIndex { $0.typeID == 58 })
        state.units[mother].facing = .west
        let mark = state.happenings.count
        var generator = Seeded(state: 7)
        try state.endTurn(using: &generator)
        let brood = state.happenings[mark...].compactMap { if case .appeared(let unit, let cell) = $0, state.units[unit].typeID == 52 { cell } else { nil } }
        #expect(brood.count == 3)
        #expect(brood.first == GridPoint(21, 1) || brood.first == GridPoint(21, 0), "two cells to the west of it")
        #expect(brood.allSatisfy { abs($0.x - 21) <= 1 })
    }
}

/// The turns the executable makes by itself (`0x47a8e0`, `0x4792a0`).
@Suite struct AutoFacingTests {
    @Test func aSelectedSoldierTurnsToTheBestTarget() throws {
        var state = try game(units: [alien(x: 8, y: 0), alien(x: 0, y: 1)])
        let soldier = state.squad[0].id
        state.units[soldier].position = GridPoint(0, 0)
        state.units[soldier].facing = .south
        // The adjacent alien has the higher chance and is nearer.
        state.faceBestTarget(soldier)
        #expect(state.units[soldier].facing == .north)
        state.units[soldier].facing = .south
        state.units[soldier].actionPoints = 0
        state.faceBestTarget(soldier)
        #expect(state.units[soldier].facing == .south, "no points, no turn")
    }

    @Test func aNewUnitFacesTheNearestSoldier() throws {
        var state = try game()
        let made = state.insertUnit(player: 255, typeID: 50, name: "", at: GridPoint(12, 1), facing: .north, group: 0)
        let inserted = try #require(made)
        #expect(state.units[inserted].facing == .west)
        #expect(state.units[inserted].experienceTotal == 0 && state.units[inserted].firePoints == 255)
    }

    /// The fourth number of `InsertUnit` is the starting level; the creator stores it times 12 in a byte (`0x479e80`).
    @Test func theCreatorStoresTheLevelAsExperience() throws {
        var state = try game()
        let second = state.insertUnit(player: 255, typeID: 50, name: "", at: GridPoint(12, 1), facing: .north, group: 0, level: 2)
        let most = state.insertUnit(player: 255, typeID: 50, name: "", at: GridPoint(14, 1), facing: .north, group: 0, level: 255)
        #expect(state.units[try #require(second)].experienceTotal == 24)
        #expect(state.units[try #require(most)].experienceTotal == 244)
    }

    @Test func anAlienEndsItsTurnFacingTheNearestSoldier() throws {
        var state = try game(units: [alien(x: 12, y: 1)])
        let id = try #require(state.units.firstIndex { $0.owner == .computer })
        state.units[id].facing = .north
        state.units[id].actionPoints = 3
        state.endUnitTurn(id)
        #expect(state.units[id].facing == .west && state.units[id].actionPoints == 0)
        #expect(state.happenings.contains(.turned(unit: id, facing: .west)))
    }
}

/// The area weapons (`0x46aa10`).
@Suite struct SweepTests {
    /// Your own cell has no direction (`0x46a760` gives 0xff), so the plasma gun never reaches the one who fires it.
    @Test func thePlasmaGunNeverReachesItsOwnShooter() throws {
        var state = try game(units: [alien(x: 0, y: 1)])
        let soldier = state.squad[0].id
        state.units[soldier].position = GridPoint(0, 0)
        state.units[soldier].facing = .north
        var generator = Seeded(state: 1)
        let cells = state.strikes(weapon: 9, attacker: soldier, target: GridPoint(0, 1), using: &generator).map(\.cell)
        #expect(cells.contains(GridPoint(0, 1)) && !cells.contains(GridPoint(0, 0)))
    }

    /// The Plasma Gun's bolts and the Rapid Fire burst's rounds are drawn at every unit of the sweep, hit or not (`0x40cf65`, `0x40d269`): the shot names their cells, in the order of the map.
    @Test(arguments: [9, 41]) func anAreaShotNamesEveryCellItIsDrawnAt(weapon: Int) throws {
        var state = try game(units: [alien(x: 9, y: 1), alien(x: 8, y: 1)])
        let soldier = state.squad[0].id
        state.units[soldier].position = GridPoint(5, 1)
        state.units[soldier].weaponID = weapon
        state.units[soldier].ammunition = 9
        state.units[soldier].actionPoints = 20
        var generator = Seeded(state: 1)
        state.happenings.removeAll()
        _ = try state.shoot(soldier, at: 1, using: &generator)
        let volleys = state.happenings.compactMap { happening -> [GridPoint]? in if case .volley(let cells) = happening { cells } else { nil } }
        #expect(volleys == [[GridPoint(8, 1), GridPoint(9, 1)]])
    }
}
