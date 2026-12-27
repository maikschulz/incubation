import Foundation
import Testing
import simd
@testable import IncubationKit

private let rules = GameRules(script: """
    SetCtrlMapInfo (0, 0, 0, 0, "Undefined");
    SetCtrlMapInfo (1, 1, 0, 0, "Free Place");
    SetWeaponInfo ( 0, "Light Combat Gun", 1,10, 3, 2, 1, 0,0,0,0, 1, 1, 0, 7, 2, 10, 0, 0);
    SetWeaponInfo (20, "Claws", 1,1, 100,2, 0, 0,0,0,0, 1, 0, 0, 255, 255,0, 0, 0);
    SetUnitInfo (0, "Human Soldier (1)", "A.3DI", 0, 3, 5, 0, 255, 255, 0, 0, 0, 10, 0, 18, "#");
    SetUnitInfo (1, "Human Soldier (2)", "A.3DI", 1, 3, 5, 0, 255, 255, 0, 0, 0, 10, 0, 18, "#");
    SetUnitInfo (2, "Human Soldier (3)", "A.3DI", 2, 3, 5, 0, 255, 255, 0, 0, 0, 10, 0, 18, "#");
    SetUnitInfo (23, "Sgt. Bratt", "A.3DI", 0, 3, 5, 0, 255, 255, 0, 0, 0, 10, 0, 18, "#");
    SetUnitInfo (50, "Ray'Ther", "A.3DI", 255, 6, 2, 255, 0, 0, 20, 0, 1, 1, 0, 18, "A");
    """)

private func field(units: [LevelMap.Unit]) -> LevelMap {
    let cells = (0..<(12 * 3)).map { index in
        LevelMap.Cell(terrainClass: 0, unitIndex: nil, objectWord: 0, actionPoints: index < 3 ? 1 : 0)
    }
    return LevelMap(id: "_T_001", levelName: "Level01a", worldSet: "A00", width: 12, height: 3, cells: cells, units: units)
}

private func alien(x: Int, y: Int) -> LevelMap.Unit {
    LevelMap.Unit(name: "Ray'Ther", index: 0, typeID: 50, owner: .computer, x: x, y: y, movementPoints: 6, hitPoints: 2, firePoints: 255,
                  frontArmour: 0, rearArmour: 0, weapon: 20, ammunition: 255, skills: Skills(), equipment: [], record: [])
}

private let catalogue = CharacterCatalogue(models: ["P0_000", "P1_000", "PC_000"], animations: [])

/// `solid`: the figures' block mesh has a polygon, so that the picture shows who is drawn.
private func stage(solid: Bool = false) throws -> FigureStage {
    let model = try CharacterModel(data: syntheticModel())
    let animation = try CharacterAnimation(data: syntheticAnimation())
    // The soldiers' fight clip `F0` is 60 frames: 10 draws at 6 frames a draw.
    let fight = try CharacterAnimation(data: syntheticAnimation(length: 60))
    let actor = FigureStage.Actor(model: model, standing: animation, walking: animation, fighting: fight, striking: nil)
    let block = makeObject(vertices: [SIMD3(-800, -800, 0), SIMD3(800, -800, 0), SIMD3(800, 800, 0), SIMD3(-800, 800, 0)], polygons: [polygonRecord(indices: [0, 1, 2, 3])])
    let library = makeLibrary(solid ? [("T_BLOCK", block)] : [])
    let objects = try ObjectLibrary(directory: library.directory, payload: library.payload)
    return FigureStage(actors: ["P0_000": actor, "P1_000": actor, "PC_000": actor], objects: objects)
}

/// Runs the stage at 30 frames a second until it has nothing left to play; the time it took, in seconds.
@discardableResult
private func play(_ stage: FigureStage, from start: Double = 0, limit: Int = 3000, each: (() -> Void)? = nil) -> Double {
    var now = start
    var frames = 0
    while stage.advance(now: now) && frames < limit {
        each?()
        now += 1.0 / 30
        frames += 1
    }
    return now - start
}

@Suite struct TubeOpeningTests {
    /// `OpenTube` (`0x410f10`) draws on after the 19 draws of the lid until its smoke is gone (`0x4110e5`...), so what follows (the camera to the next grate) waits: 0.95 s of swing, the smoke from the tenth draw for up to 34 ticks (delay 0...14, life 20).
    @Test func aTubeWaitsForItsSmokeAndADoorDoesNot() throws {
        let tube = try stage()
        tube.enqueue([.opened(cell: GridPoint(4, 1), tube: true, sound: "tube")])
        let tubeTime = play(tube)
        #expect(tubeTime > 1.9 && tubeTime < 2.8, "swing 0.95 s + smoke to about 2.2 s: \(tubeTime)")
        let door = try stage()
        door.enqueue([.opened(cell: GridPoint(4, 1), tube: false, sound: "door")])
        #expect(play(door) < 1.2)
    }

    /// The smoke rises from the grate cell's object (`0x423770`), which on an upper deck is far above the floor the scenery has under the wall.
    @Test func theSmokeRisesFromTheGratesOwnHeight() throws {
        let tube = try stage()
        tube.wallHeight = { $0 == GridPoint(4, 1) ? 13_599 : nil }
        tube.enqueue([.opened(cell: GridPoint(4, 1), tube: true, sound: "tube")])
        var lowest = Float.infinity
        play(tube) { lowest = min(lowest, tube.spriteBlobs.map(\.position.y).min() ?? .infinity) }
        #expect(lowest >= 13_599 && lowest < 16_000, "\(lowest)")
    }
}

@Suite struct StandingFigureTests {
    /// The stand slots run on the draws counted as the picture is made: a lone unit gets its turn and stands still again.
    @Test func aWaitingFigureMovesNowAndThen() throws {
        let stage = try stage()
        stage.reconcile(GameState(map: field(units: [alien(x: 5, y: 1)]), rules: rules), catalogue: catalogue)
        var moving = 0, still = 0
        for draw in 0..<6000 {
            _ = stage.mesh(now: Double(draw) / FigureStage.interfaceDrawsPerSecond)
            if stage.standSlots.frame(of: 0) > 0 { moving += 1 } else { still += 1 }
        }
        #expect(moving > 0 && still > 0, "moving \(moving), still \(still)")
    }
}

@Suite struct ParaBombSequenceTests {
    /// `ParaBombs` lays its mines after the bombs (`0x470803`, once `0x4160f0` has no blob left): the picture hides them until the sequence is over.
    @Test func theMinesShowOnlyWhenTheBombsAreDone() throws {
        let stage = try stage()
        stage.enqueue([.paraBombs(drops: [GameState.BombDrop(cell: GridPoint(3, 1), delay: 0)], camera: 0, mines: [GridPoint(5, 1), GridPoint(6, 1)])])
        #expect(stage.hiddenMineCells == [GridPoint(5, 1), GridPoint(6, 1)])
        var seen = false
        play(stage) { if stage.hiddenMineCells.count == 2 { seen = true } }
        #expect(seen && stage.hiddenMineCells.isEmpty && !stage.isBusy)
    }
}

@Suite struct PushSequenceTests {
    /// `0x46d530` shows a pushed thing at 0, 1/3, 2/3 and the whole of each cell's way. When it has stopped, the picture of the things is asked to take it back at once, while the dust still plays (it was drawn by neither until the dust had gone).
    @Test func aPushedThingStopsOnItsCellAndIsHandedBack() throws {
        let stage = try stage()
        stage.objectModels = [3: "BLOCK.3DI"]
        var handedBack = false, stillBusy = false
        stage.onSightRefresh = { if stage.pushed.isEmpty { handedBack = true; stillBusy = stage.isBusy } }
        stage.enqueue([.pushed(unit: 3, pusher: 0, from: GridPoint(2, 1), path: [GridPoint(3, 1), GridPoint(4, 1)], fell: false)])
        var places: [Float] = []
        play(stage) { if let thing = stage.pushed[3] { places.append(thing.position.x / Battlefield.cellSize) } }
        #expect(places.first == 2)
        #expect(places.allSatisfy { $0 <= 4 }, "never past the cell it stops on: \(places.max() ?? 0)")
        #expect(places.allSatisfy { abs($0 * 3 - ($0 * 3).rounded()) < 0.001 })
        #expect(handedBack && stillBusy)
    }
}

@Suite struct MoveWorldTests {
    @Test func theUnitsFallBehindTheSlidingSceneryOneStepADrawAndThenItStandsStill() throws {
        let stage = try stage()
        stage.enqueue([.moveWorld(eye: SIMD3(100, 50, 0), target: SIMD3(0, 0, 400), frames: 84, step: SIMD3(0, 0, 1600))])
        #expect(stage.advance(now: 0) && stage.worldSlide?.shift == .zero)
        _ = stage.advance(now: 1.0)
        #expect(stage.worldSlide?.shift.z == Float(32000), "20 draws in the first second")
        #expect(stage.worldSlide?.eye.x == 100 && stage.worldSlide?.target.z == Float(32400), "the eye stays in the scenery's places, the target goes the other way")
        _ = stage.advance(now: 4.3)
        #expect(stage.worldSlide?.shift.z == Float(134400), "84 draws at most, then 30 more with the scenery still")
        _ = stage.advance(now: 6.0)
        #expect(stage.worldSlide == nil && !stage.isBusy)
    }
}

@Suite struct FigureStageTests {
    private func started(units: [LevelMap.Unit] = [alien(x: 8, y: 0)]) throws -> GameState {
        var game = GameState(map: field(units: units), rules: rules)
        for (index, soldier) in game.squad.enumerated() { try game.place(soldier.id, at: game.deploymentCells[index]) }
        try game.startMission()
        return game
    }

    @Test func movesAndShotsAreRecordedInOrder() throws {
        var game = try started()
        let soldier = game.squad[2].id
        let start = game.units[soldier].position!
        let target = GridPoint(start.x + 2, start.y)
        try game.move(soldier, to: target)
        #expect(game.happenings == [.moved(unit: soldier, path: [GridPoint(start.x + 1, start.y), target])])
    }

    /// The flight turns the figure once, along the line from take-off to landing (`0x41169f`), and it lands that way; the chosen direction is the unit's only after the reaction fire (`0x471c63`).
    @Test func aJumpFliesAndLandsAlongItsLine() throws {
        let game = try started()
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let soldier = game.squad[2].id
        let start = game.units[soldier].position!
        stage.enqueue([.jumped(unit: soldier, from: start, to: GridPoint(start.x + 6, start.y))])
        _ = stage.advance(now: 0)
        _ = stage.advance(now: 0.3)
        let eastward = Float.pi / 2
        #expect(stage.figures[soldier]!.lift > 0, "in the air")
        #expect(abs(stage.figures[soldier]!.yaw - eastward) < 0.001, "faces where it flies")
        play(stage, from: 0.3)
        #expect(abs(stage.figures[soldier]!.yaw - eastward) < 0.001)
    }

    /// The step function of the walk (`0x40ebb0`) sets the camera each draw for every unit that walks: the view looks at the player's soldier as he goes, whatever the "Enemy Move" option says.
    @Test func theViewFollowsTheSoldierOnHisOwnWalk() throws {
        let game = try started()
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let soldier = game.squad[2].id
        let start = game.units[soldier].position!
        stage.enqueue([.moved(unit: soldier, path: [GridPoint(start.x + 1, start.y), GridPoint(start.x + 2, start.y)])])
        var now = 0.0, seen: [SIMD3<Float>] = []
        while stage.advance(now: now) && now < 10 {
            if let focus = stage.walkFocus { seen.append(focus); #expect(stage.walkFocusIsOwn) }
            now += 1.0 / 20
        }
        #expect(seen.count > 5, "the aim is set on every draw of the walk")
        #expect(seen.last!.x > seen.first!.x + Battlefield.cellSize / 2, "and goes along with the walker")
    }

    /// A walk of kind 2 (`0x46e813`) and the unit view's own walk (`0x46e8bc` in the mode 1) go through the walker's eyes (`0x40ea30`): the point of view stands on him, looks where he goes, and has the wide lens only for the kind 2.
    @Test func aSoldiersWalkCanBeShownFromHisEyes() throws {
        for wide in [true, false] {
            let game = try started()
            let stage = try stage()
            stage.reconcile(game, catalogue: catalogue)
            let soldier = game.squad[2].id
            let start = game.units[soldier].position!
            stage.traits = [soldier: (large: false, species: 1, height: 1600)]
            stage.ownWalkLook = (eyes: true, wide: wide)
            stage.enqueue([.moved(unit: soldier, path: [GridPoint(start.x + 1, start.y), GridPoint(start.x + 2, start.y)])])
            var now = 0.0, views: [FigureStage.PointOfView] = []
            while stage.advance(now: now) && now < 10 {
                if let view = stage.pointOfView { views.append(view) }
                now += 1.0 / 20
            }
            #expect(views.count > 5 && views.allSatisfy { $0.own && $0.wide == wide }, "the eyes of the soldier, wide lens: \(wide)")
            #expect(stage.walkFocus == nil, "no follow camera while the eyes are on")
            #expect(views.last!.eye.x > views.first!.eye.x + Battlefield.cellSize / 2, "the eye goes with him")
        }
    }

    /// The eyes' walk hides the walker for each step (`0x46e825`, `0x46e8d2`), and the unit view turns the follow of a walker in sight into that walk (`0x46e8bc`).
    @Test func aWalkerSeenThroughItsEyesIsNotDrawn() throws {
        let game = try started(units: [alien(x: 8, y: 0)])
        let alienID = game.units.firstIndex { !$0.isHuman }!
        let from = game.units[alienID].position!
        let path = [GridPoint(from.x - 1, from.y), GridPoint(from.x - 2, from.y)]
        func walking(_ view: FigureStage.PlayerView, seenBefore: Bool) throws -> (stage: FigureStage, vertices: Int) {
            let stage = try stage(solid: true)
            stage.reconcile(game, catalogue: catalogue)
            stage.computerUnits = [alienID]
            stage.eyeHeights = [alienID: 1600]
            stage.seenAt = { _, cell in seenBefore || cell != from }
            stage.playerView = view
            stage.enqueue([.moved(unit: alienID, path: path)])
            _ = stage.advance(now: 0)
            _ = stage.advance(now: 0.1)
            return (stage, stage.mesh(now: 0.1).vertices.count)
        }
        let followed = try walking(.other, seenBefore: true)
        #expect(followed.stage.pointOfView == nil && followed.stage.walkFocus != nil && followed.stage.walkerBehindTheEyes == nil)

        let unitView = try walking(.unit, seenBefore: true)
        #expect(unitView.stage.pointOfView?.wide == false && unitView.stage.walkFocus == nil && unitView.stage.walkerBehindTheEyes == alienID)
        #expect(unitView.vertices == followed.vertices - 4, "the walker's model, one square here, is left out")

        let intoSight = try walking(.other, seenBefore: false)
        #expect(intoSight.stage.pointOfView?.wide == true && intoSight.stage.walkerBehindTheEyes == alienID)

        let overview = try walking(.overview, seenBefore: false)
        #expect(overview.stage.walkerBehindTheEyes == nil && overview.vertices == followed.vertices, "the overview draws the map from above")

        var now = 0.1
        while intoSight.stage.advance(now: now) && now < 10 { now += 1.0 / 20 }
        #expect(intoSight.stage.walkerBehindTheEyes == nil && intoSight.stage.figures[alienID] != nil, "drawn again after the walk")
    }

    @Test func aShotIsRecordedWithItsOutcome() throws {
        var game = try started(units: [alien(x: 4, y: 0)])
        game.units[game.squad[2].id].weaponID = 0
        game.units[game.squad[2].id].ammunition = 5
        let shooter = game.squad[2].id
        // A seeded generator is not needed: whatever happens is recorded, and the log agrees with the result.
        var generator = SystemRandomNumberGenerator()
        let result = try game.attack(shooter, target: 0 + game.units.firstIndex { !$0.isHuman }!, using: &generator)
        guard case .shot(let attacker, _, let hit, let killed, let melee, _, _, _)? = game.happenings.last(where: { if case .shot = $0 { true } else { false } }) else { Issue.record("no shot recorded"); return }
        #expect(attacker == shooter && hit == result.hit && killed == result.defenderKilled)
        #expect(melee == false || game.units[shooter].weaponID != 0)
    }

    @Test func aKillReportsItsExperienceAndTheSkillLevelsItRaises() throws {
        var game = try started(units: [alien(x: 4, y: 0)])
        let shooter = game.squad[2].id, target = game.units.firstIndex { !$0.isHuman }!
        game.units[shooter].weaponID = 0
        game.units[shooter].ammunition = 255
        game.units[target].hitPoints = 1
        game.units[shooter].skillBase = 5        // one point short of a level (every 6 of the code's units make one)
        var generator = SystemRandomNumberGenerator()
        var tries = 0
        while game.units[target].hitPoints > 0, tries < 60 {
            game.units[shooter].actionPoints = game.units[shooter].maxActionPoints; game.units[shooter].heat = 0
            _ = try? game.attack(shooter, target: target, using: &generator)
            tries += 1
        }
        guard game.units[target].hitPoints == 0,
              case .shot(_, _, _, true, _, _, let experience, let levels)? = game.happenings.last(where: { if case .shot(_, _, _, true, _, _, _, _) = $0 { true } else { false } }) else { Issue.record("no kill in 60 shots"); return }
        let figure = game.rules.unitTypes[game.units[target].typeID]?.experience ?? 0
        #expect(experience == GameState.experienceScore(after: figure, total: 12, difficulty: game.difficulty) - 12, "the kill's figure scaled by the soldier's score (`0x47afd0`)")
        #expect(levels == (5 + experience) / 6 - 5 / 6 && game.units[shooter].experience == experience)
    }

    @Test func aWeaponHeatsWithEveryShotAndSignalsItsLimit() throws {
        var game = try started(units: [alien(x: 4, y: 0)])
        let shooter = game.squad[2].id, target = game.units.firstIndex { !$0.isHuman }!
        game.units[shooter].weaponID = 0          // the Light Combat Gun: heat limit 2 (`SetWeaponInfo`)
        game.units[shooter].ammunition = 5
        game.units[target].hitPoints = 500
        var generator = SystemRandomNumberGenerator()
        _ = try game.attack(shooter, target: target, using: &generator)
        #expect(game.units[shooter].heat == 1)
        #expect(!game.happenings.contains { if case .weaponAlert = $0 { true } else { false } })
        _ = try game.attack(shooter, target: target, using: &generator)
        #expect(game.units[shooter].heat == 2)
        #expect(game.happenings.last == .weaponAlert(unit: shooter, hot: true), "at the limit the game stops to say the weapon runs hot")
        // Fired at its limit the weapon may fail (`0x46d1b0`): a roll of 0...39 gives "damaged" or "jammed" on 15 of 40, and then the shot is given up, with the status that the cell overlay marks.
        var jammed = false
        for _ in 0..<200 where !jammed {
            game.units[shooter].actionPoints = 9; game.units[shooter].ammunition = 50
            do { _ = try game.attack(shooter, target: target, using: &generator) } catch GameState.AttackFailure.weaponJammed { jammed = true }
            catch GameState.AttackFailure.technicalProblems { game.units[shooter].hitPoints = game.units[shooter].maxHitPoints; game.units[shooter].heat = game.heatLimit(of: shooter) ?? 2 }   // roll 30 kills the shooter: stand him up again
        }
        #expect(jammed && [2, 5].contains(game.units[shooter].weaponStatus))
        #expect(game.happenings.contains { if case .malfunction = $0 { true } else { false } }, "the effect sequence of the failing weapon is queued")
        game.units[shooter].heat = 0   // cooled below the limit: no new roll, and the status holds the weapon back
        game.units[shooter].actionPoints = 9
        #expect(throws: GameState.AttackFailure.weaponJammed) { _ = try game.attack(shooter, target: target, using: &generator) }
        #expect(GameState.nextWeaponStatus(5) == 4 && GameState.nextWeaponStatus(4) == 3 && GameState.nextWeaponStatus(3) == 0 && GameState.nextWeaponStatus(2) == 1 && GameState.nextWeaponStatus(1) == 0)
    }

    @Test func anEmptyWeaponSignalsOutOfAmmunition() throws {
        var game = try started(units: [alien(x: 4, y: 0)])
        let shooter = game.squad[2].id, target = game.units.firstIndex { !$0.isHuman }!
        game.units[shooter].weaponID = 0
        game.units[shooter].ammunition = 1
        game.units[target].hitPoints = 500
        var generator = SystemRandomNumberGenerator()
        _ = try game.attack(shooter, target: target, using: &generator)
        #expect(game.happenings.last == .weaponAlert(unit: shooter, hot: false))
    }

    /// How long a shot's firing pose is on, in draws: until the step is over (the release `0x405d40` follows the loop, `0x40e321`).
    private func firingDraws(weapon: Int, melee: Bool) throws -> Double {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let shooter = game.squad[2].id, target = game.units.firstIndex { !$0.isHuman }!
        stage.enqueue([.shot(attacker: shooter, target: target, hit: false, killed: false, melee: melee, weapon: weapon)])
        var began: Double?, ended: Double?, now = 0.0
        while stage.advance(now: now) && now < 20 {
            let playing = stage.figures[shooter]?.clip != nil
            if playing, began == nil { began = now }
            if !playing, began != nil, ended == nil { ended = now }
            now += 1.0 / 60
        }
        return ((ended ?? now) - (try #require(began))) * 20
    }

    @Test func aFightLastsAsManyDrawsAsTheClipHasFramesAfterTheFlyingWeaponsWait() throws {
        // The synthetic clip has 60 frames, 10 draws at the speed 6.0 (`0x405b1e`, `0x405b26`): the preparing loop draws 3 of them, then comes the fight loop, which lasts the clip's 10 draws and, here longer, the 15 of the floating
        // words (`0x40c503`). A bayonet's results are followed by that loop at once.
        let close = try firingDraws(weapon: 30, melee: true)
        #expect(abs(close - 18) < 1, "a close weapon: \(close) draws")
        // A gun first waits for its flying effects and then, while effects live, at least one and at most 21 draws (`0x40e24e`).
        let gun = try firingDraws(weapon: 0, melee: false)
        #expect(gun > close, "a gun: \(gun) draws against \(close)")
    }

    /// The weapon's sound starts after the preparing loop of `length / 3` draws (`0x40bec9`), a third of the clip's draws (a 60-frame clip is 10 draws at 6 frames a draw), not when the animation begins.
    @Test func theShotIsHeardAThirdOfTheWayIntoTheFightAnimation() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let shooter = game.squad[2].id, target = game.units.firstIndex { !$0.isHuman }!
        var heard: Double?, began: Double?, now = 0.0
        stage.onShot = { _, _, _ in heard = now }
        stage.enqueue([.shot(attacker: shooter, target: target, hit: false, killed: false, melee: false)])
        while stage.advance(now: now) && now < 20 {
            if began == nil, stage.figures[shooter]?.clip != nil { began = now }
            now += 1.0 / 60
        }
        let delay = try #require(heard) - (began ?? 0)
        #expect(abs(delay - 3.0 / 20) < 0.05, "60 frames: 10 draws, three of them in, 0.15 s (was \(delay) s)")
    }

    /// The fires of a flame shot are lit when the flames have flown (`0x40d927`, `0x40d93d`), not with the order.
    @Test func theFlameThrowersFiresWaitForTheFlames() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let shooter = game.squad[2].id, target = game.units.firstIndex { !$0.isHuman }!, cell = GridPoint(4, 0)
        stage.enqueue([.shot(attacker: shooter, target: target, hit: true, killed: false, melee: false, weapon: 40), .ignited(cells: [cell])])
        #expect(stage.hiddenFireCells == [cell])
        var impactAt: Double?, litAt: Double?, now = 0.0
        stage.onImpact = { _, _, _, _ in impactAt = now }
        while stage.advance(now: now) && now < 20 {
            if litAt == nil, stage.hiddenFireCells.isEmpty { litAt = now }
            now += 1.0 / 60
        }
        let impact = try #require(impactAt), lit = try #require(litAt)
        #expect(impact > 0.1 && abs(lit - impact) < 0.05, "lit at \(lit), the flames arrive at \(impact)")
    }

    /// A mine the flames replace stays on the floor until they reach it.
    @Test func aMineUnderTheFlamesStaysUntilTheyArrive() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let shooter = game.squad[2].id, target = game.units.firstIndex { !$0.isHuman }!, cell = GridPoint(4, 0)
        stage.mineCells = []   // the state has removed it with the order
        stage.enqueue([.shot(attacker: shooter, target: target, hit: true, killed: false, melee: false, weapon: 40), .ignited(cells: [cell], mines: [cell])])
        #expect(stage.drawnMineCells == [cell])
        var impactAt: Double?, goneAt: Double?, now = 0.0
        stage.onImpact = { _, _, _, _ in impactAt = now }
        while stage.advance(now: now) && now < 20 {
            if goneAt == nil, stage.drawnMineCells.isEmpty { goneAt = now }
            now += 1.0 / 60
        }
        let impact = try #require(impactAt), gone = try #require(goneAt)
        #expect(impact > 0.1 && abs(gone - impact) < 0.05, "gone at \(gone), the flames arrive at \(impact)")
    }

    /// The kill dispatcher sets the model slot's status to 5 as it starts the blood (`0x40dc9c`), and the battle draws only the status 1 and 3 (`0x407132`): the model is there until the hit, gone during the splatter.
    @Test func aKilledUnitsModelIsGoneAsItsSplatterStarts() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let shooter = game.squad[2].id, target = game.units.firstIndex { !$0.isHuman }!
        stage.computerUnits = [target]
        stage.enqueue([.shot(attacker: shooter, target: target, hit: true, killed: true, melee: false)])
        var now = 0.0
        var impactAt: Double?, goneAt: Double?
        stage.onImpact = { _, _, _, _ in impactAt = now }
        while stage.advance(now: now) && now < 20 {
            if goneAt == nil, stage.figures[target] == nil { goneAt = now }
            now += 1.0 / 60
        }
        let impact = try #require(impactAt), gone = try #require(goneAt)
        #expect(impact > 0.1 && gone == impact, "gone at \(gone), hit at \(impact)")
        #expect(now - impact > 0.3, "the splatter plays on without it")
    }

    /// The walk draws 6 times a cell and a step sounds every interval + 1 draws (`0x40eb4f`): 12 draws give a Dec'Ther (2) four taps and a ComBot (8) one, and the walk's end releases them.
    @Test func aWalksStepsSoundByTheDrawsAndTheUnitsType() throws {
        let game = try started(units: [alien(x: 8, y: 0)])
        let walker = game.units.firstIndex { !$0.isHuman }!
        let from = game.units[walker].position!
        for (type, expected) in [(52, ["walk:mdecther:50", "walk:mdecther:50", "walk:mdecther:50", "walk:mdecther:50"]), (20, ["walk:mcombot:50"])] {
            let stage = try stage()
            stage.reconcile(game, catalogue: catalogue)
            stage.computerUnits = [walker]
            stage.typeIDs = [walker: type]
            stage.soundVolumes = [91: 50, 90: 50]
            var heard: [String] = []
            stage.onSound = { heard.append($0) }
            stage.enqueue([.moved(unit: walker, path: [GridPoint(from.x - 1, from.y), GridPoint(from.x - 2, from.y)])])
            play(stage)
            #expect(heard == expected + ["walk-stop"], "type \(type)")
        }
    }

    /// A shot's results sound once: the cry by the victim and the result, then the weapon's own sound.
    @Test func aShotThatKillsASoldierCriesAndRicochets() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let shooter = game.units.firstIndex { !$0.isHuman }!, victim = game.squad[2].id
        stage.computerUnits = [shooter]
        stage.typeIDs = [victim: 0]
        stage.traits = [victim: (large: false, species: 0, height: 1600)]
        var heard: [String] = []
        stage.onSound = { heard.append($0) }
        stage.enqueue([.shot(attacker: shooter, target: victim, hit: true, killed: true, melee: false, weapon: 2)])
        play(stage)
        #expect(heard == ["sp_hum_0", "ricochet"])
    }

    /// The loop that ends a shot draws on while effects live (`0x40e2f2`, `0x42b4a0`): the fountain over a dead soldier, whose sprites come ticks after the kill, plays before anything else happens.
    @Test func nothingElseHappensUntilAKillsEffectsAreGone() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let shooter = game.units.firstIndex { !$0.isHuman }!, victim = game.squad[2].id, other = game.squad[1].id
        stage.computerUnits = [shooter]
        stage.goreLevel = 2   // the soldiers' kills show the fountain
        stage.enqueue([.shot(attacker: shooter, target: victim, hit: true, killed: true, melee: false),
                       .shot(attacker: shooter, target: other, hit: false, killed: false, melee: false)])
        var now = 0.0, shots = 0, sawFountain = false, runningAtNextShot: Bool?
        stage.onShot = { _, _, _ in
            shots += 1
            if shots == 2 { runningAtNextShot = stage.blobs.isRunning }
        }
        while stage.advance(now: now) && now < 30 {
            if shots == 1, stage.blobs.blobs.contains(where: { $0.type == 60 && $0.delay == 0 }) { sawFountain = true }
            now += 1.0 / 60
        }
        #expect(sawFountain)
        #expect(runningAtNextShot == false)
    }

    /// An area weapon's victims are worked through in one pass with the unit aimed at (`0x40da75`...`0x40e0b1`), a blast's in one call (`0x4702c0` to `0x40bd70`): they die at the same moment, not one after the other.
    @Test func everythingOneShotOrBlastKillsGoesAtOnce() throws {
        let game = try started(units: [alien(x: 4, y: 0), alien(x: 5, y: 0), alien(x: 6, y: 0)])
        let aliens = game.units.indices.filter { !game.units[$0].isHuman }
        let shooter = game.squad[2].id, cell = GridPoint(4, 0)
        let cases: [[GameState.Happening]] = [
            [.shot(attacker: shooter, target: aliens[0], hit: true, killed: true, melee: false),
             .damageNumber(cell: cell, kind: .missed),
             .hurt(unit: aliens[1], killed: true, weapon: 12), .hurt(unit: aliens[2], killed: true, weapon: 12)],
            [.blast(cell: cell), .hurt(unit: aliens[0], killed: true, weapon: 36), .hurt(unit: aliens[1], killed: true, weapon: 36), .hurt(unit: aliens[2], killed: true, weapon: 36)],
        ]
        for happenings in cases {
            let stage = try stage()
            stage.reconcile(game, catalogue: catalogue)
            stage.computerUnits = Set(aliens)
            stage.enqueue(happenings)
            var goneAt: [Int: Double] = [:], now = 0.0
            while stage.advance(now: now) && now < 20 {
                for unit in aliens where goneAt[unit] == nil && stage.figures[unit] == nil { goneAt[unit] = now }
                now += 1.0 / 60
            }
            for unit in aliens where goneAt[unit] == nil && stage.figures[unit] == nil { goneAt[unit] = now }
            #expect(goneAt.count == 3 && Set(goneAt.values).count == 1, "gone at \(goneAt)")
        }
    }

    @Test func theExperienceMessageComesWithTheFightAnimationNotWhileTheShooterTurns() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let shooter = game.squad[2].id, target = game.units.firstIndex { !$0.isHuman }!
        stage.enqueue([.shot(attacker: shooter, target: target, hit: true, killed: true, melee: false, weapon: 0, experience: 3)])
        var firstNotice: Double?, clipThen: Bool?, now = 0.0
        while stage.advance(now: now) && now < 20 {
            if stage.experienceNotice != nil, firstNotice == nil { firstNotice = now; clipThen = stage.figures[shooter]?.clip != nil }
            now += 1.0 / 60
        }
        #expect(firstNotice != nil, "the message shows")
        #expect(clipThen == true, "and only once the fight animation runs (the user saw it before the shot, while the soldier still turned)")
        #expect(stage.experienceNotice == nil, "it goes with the attack")
    }

    @Test func theComputersTurnReportsItsProgressAndEndsFull() throws {
        var game = try started(units: [alien(x: 8, y: 0), alien(x: 9, y: 1)])
        for index in game.units.indices where !game.units[index].isHuman { game.units[index].actionPoints = game.movementAllowance(of: index) }   // as every turn after the first starts them
        let mark = game.happenings.count
        try game.endTurn()
        let reports: [(done: Int, total: Int)] = game.happenings[mark...].compactMap { if case .progress(let d, let t) = $0 { return (d, t) } else { return nil } }
        #expect(reports.first?.done == 0 && reports.first?.total == 2, "it starts empty: \(reports.map { "\($0.done)/\($0.total)" })")
        #expect(reports.last?.done == 2 && reports.last?.total == 2, "and ends with every unit done: \(reports)")
        #expect(zip(reports, reports.dropFirst()).allSatisfy { $0.done <= $1.done }, "the count only grows here")
    }

    @Test func theBarFillsAtTheEndOfTheComputersTurnAndGoesBeforeTheNextOrders() throws {
        let stage = try stage()
        stage.enqueue([.progress(done: 0, total: 4), .progress(done: 2, total: 4), .progress(done: 4, total: 4)])
        var seen: [Int] = [], now = 0.0
        while stage.advance(now: now) && now < 5 {
            if let bar = stage.computerProgress { let lit = 1 + 21 * bar.done / bar.total; if seen.last != lit { seen.append(lit) } }
            now += 1.0 / 60
        }
        #expect(seen == [1, 11, 22], "the bar passes 1, 11 and 22 cells: \(seen)")
        #expect(stage.computerProgress == nil && !stage.isBusy, "and is gone when the player may act")
        #expect(now > 0.3, "the full bar stayed for a moment")
    }

    @Test func reactionFireSendsTheCameraBehindTheAttackerOrTheTarget() throws {
        for behindAttacker in [true, false] {
            let game = try started(units: [alien(x: 4, y: 0)])
            let stage = try stage()
            stage.reconcile(game, catalogue: catalogue)
            stage.shotCameraCoin = { behindAttacker }
            let shooter = game.squad[2].id, target = game.units.firstIndex { !$0.isHuman }!
            stage.enqueue([.defenceFire(unit: shooter), .shot(attacker: shooter, target: target, hit: false, killed: false, melee: false)])
            var now = 0.0
            while stage.advance(now: now) && now < 10 { now += 1.0 / 60 }
            let request = try #require(stage.cameraRequest, "the camera was sent")
            let (a, t) = (try #require(stage.figures[shooter]), try #require(stage.figures[target]))
            // The shooter stands left of the target: behind him is further left, behind the target further right; 2,400 away, and it looks at the other one.
            #expect(abs((request.eye?.x ?? 0) - (behindAttacker ? a.x - 2400 : t.x + 2400)) < 1)
            #expect(abs((request.target?.x ?? 0) - (behindAttacker ? t.x : a.x)) < 1)
        }
    }

    /// The attack function's fifth argument is 0 for a soldier's own shot and an alien's (`0x473197`, `0x40a56f`): no cinematic camera.
    @Test func anOrdinaryShotMovesNoCamera() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let shooter = game.squad[2].id, target = game.units.firstIndex { !$0.isHuman }!
        stage.enqueue([.shot(attacker: shooter, target: target, hit: false, killed: false, melee: false)])
        var now = 0.0
        while stage.advance(now: now) && now < 10 { now += 1.0 / 60 }
        #expect(stage.cameraRequest == nil)
    }

    /// An alien's ordinary shot (`0x40c27d`): nothing moves while both stand in the camera's sight; out of sight and far, the eye goes 3,200 behind the alien along the line to the target, looking at the target.
    @Test func anAliensShotSendsTheCameraBehindItWhenTheTargetIsOutOfSight() throws {
        let game = try started(units: [alien(x: 9, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let alienID = game.units.firstIndex { !$0.isHuman }!, target = game.squad[2].id
        stage.computerUnits = [alienID]
        stage.enqueue([.shot(attacker: alienID, target: target, hit: false, killed: false, melee: false)])
        var now = 0.0
        while stage.advance(now: now) && now < 10 { now += 1.0 / 60 }
        #expect(stage.cameraRequest == nil, "both in sight, the free camera off: the camera stays")
        stage.cameraSees = { _, _ in false }
        stage.enqueue([.shot(attacker: alienID, target: target, hit: false, killed: false, melee: false)])
        now = 0
        while stage.advance(now: now) && now < 10 { now += 1.0 / 60 }
        let request = try #require(stage.cameraRequest, "out of sight: the camera goes to the alien")
        let (a, t) = (try #require(stage.figures[alienID]), try #require(stage.figures[target]))
        let dx = t.x - a.x, dz = t.z - a.z
        let length = (dx * dx + dz * dz).squareRoot()
        #expect(abs((request.eye?.x ?? 0) - (a.x - 3200 * dx / length)) < 60, "3,200 behind the alien (the line's slope aside)")
        #expect(abs((request.target?.x ?? 0) - t.x) < 1 && abs((request.target?.z ?? 0) - t.z) < 1)
    }

    /// The attack makes its shooter visible first (`0x46b643`: `0x479370 (unit, 0)`): an alien the squad does not see is shown for its shot, and the camera goes to it, whatever the squad sees.
    @Test func anAlienTheSquadDoesNotSeeIsShownForItsShot() throws {
        let game = try started(units: [alien(x: 9, y: 0)])
        let stage = try stage()
        let alienID = game.units.firstIndex { !$0.isHuman }!, target = game.squad[2].id
        stage.reconcile(game, catalogue: catalogue, hiding: [alienID])
        #expect(stage.figures[alienID] == nil)
        stage.computerUnits = [alienID]
        stage.seenAt = { _, _ in false }
        stage.cameraSees = { _, _ in false }
        stage.enqueue([.stood(unit: alienID, cell: game.units[alienID].position!), .shot(attacker: alienID, target: target, hit: false, killed: false, melee: false)])
        var now = 0.0, shown = false
        while stage.advance(now: now) && now < 10 { shown = shown || stage.figures[alienID] != nil; now += 1.0 / 60 }
        #expect(shown, "the alien has a figure while it fires")
        #expect(stage.cameraRequest != nil, "and the camera goes to it though the squad cannot see it")
    }

    /// `0x413560`: the beam's victims burst into sparks and their figures go in the frame it fires, with no dying movement; the camera glides to the middle one's cell and stays there. The tower's head keeps its old turn until then.
    @Test func aLaserBarrierTakesItsVictimsAwayAsItFiresAndLooksAtTheMiddleOne() throws {
        let game = try started(units: [alien(x: 5, y: 0), alien(x: 7, y: 0), alien(x: 9, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        stage.wallHeight = { $0 == GridPoint(2, 0) ? 3200 : nil }
        let victims = game.units.indices.filter { !game.units[$0].isHuman }.map { GameState.BarrierVictim(unit: $0, cell: game.units[$0].position!) }
        stage.enqueue([.headTurned(cell: GridPoint(2, 0), angle: 0), .barrierBeam(tower: GridPoint(2, 0), direction: 3, length: 9, victims: victims)])
        #expect(stage.headTurns[GridPoint(2, 0)] == 2048 && victims.allSatisfy { stage.figures[$0.unit] != nil })
        #expect(stage.advance(now: 0))
        #expect(stage.headTurns[GridPoint(2, 0)] == 0 && victims.allSatisfy { stage.figures[$0.unit] == nil })
        #expect(stage.blobs.blobs.filter { $0.type == 34 }.count == 3 * 150, "100 from each cell and the laser hit's 50")
        #expect(stage.blobs.blobs.filter { $0.type == 51 && $0.size == 1600 }.map(\.position.y) == [800, 1600, 2400], "from the tower cell's height, at the emitter head")
        let request = try #require(stage.cameraRequest)
        #expect(request.eye == nil && !request.restore && request.target?.x == 7 * Battlefield.cellSize && request.target?.z == 0)
        var now = 0.0
        while stage.advance(now: now) && now < 10 { now += 1.0 / 60 }
        #expect(now < 2 && stage.blobs.isEmpty)
    }

    /// A shot at a cell with no unit by an alien within three cells (`0x40c3e1`...`0x40c3ef`): the unit-view camera goes behind the attacker, 9 half-cells back and 5 up.
    @Test func anAliensShotAtAnEmptyCellSendsTheCameraBehindIt() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let alienID = game.units.firstIndex { !$0.isHuman }!
        stage.computerUnits = [alienID]
        stage.cameraSees = { _, _ in false }
        let cell = GridPoint(2, 0)
        stage.enqueue([.shot(attacker: alienID, target: GameState.cellTarget(cell), hit: true, killed: false, melee: false)])
        var now = 0.0
        while stage.advance(now: now) && now < 10 { now += 1.0 / 60 }
        let request = try #require(stage.cameraRequest)
        let a = try #require(stage.figures[alienID])
        let eye = try #require(request.eye)
        let behind = hypot(eye.x - a.x, eye.z - a.z)
        #expect(behind > 9 * 1600 - 1 && behind < 9 * 1600 + 3200 * 2 + 1, "about nine half-cells (plus 3,200 on an axis) behind the attacker")
        #expect(request.target.map { abs($0.x - a.x) < 1 } ?? false, "looking at the attacker")
    }

    /// A glow's burst (`0x4157b0`): `gfire.wav`, the camera glides to the glow when nobody is caught, the sparks fly until they are gone.
    @Test func aGlowBurstPlaysItsSoundAndSparksAndSendsTheCameraToTheGlow() throws {
        let game = try started(units: [alien(x: 9, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        var sounds: [String] = []
        stage.onSound = { sounds.append($0) }
        stage.enqueue([.glowBurst(cell: GridPoint(5, 1), victims: [], first: false, offset: .zero)])
        let took = play(stage)
        #expect(sounds == ["gfire"])
        let request = try #require(stage.cameraRequest)
        #expect(request.eye == nil && request.liftEye == 12800 && !request.wallTest && request.target.map { abs($0.x - 5 * Battlefield.cellSize) < 1 && abs($0.z - Battlefield.cellSize) < 1 } == true)
        #expect(took > 0.1 && took < 3, "the fifty sparks live five ticks, the rising speed grows by 400 a tick")
    }

    /// The state has lost a burst glow when the turn changes, but the picture keeps it until the playback gets to the burst.
    @Test func aBurstGlowStaysInThePictureUntilItsBurstPlays() throws {
        let game = try started(units: [alien(x: 9, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        stage.enqueue([.glowBurst(cell: GridPoint(5, 1), victims: [], first: false, offset: SIMD2(10, 20))])
        #expect(stage.burstingGlows.map(\.cell) == [GridPoint(5, 1)])
        _ = play(stage)
        #expect(stage.burstingGlows.isEmpty)
    }

    /// `Bridge` (`0x410da0`): `drawbridge.wav` loops through the 80 draws of the movement and stops when the bridge is down, not before the movement.
    @Test func theDrawbridgeSoundLastsExactlyTheMovement() throws {
        let game = try started(units: [alien(x: 9, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        var sounds: [String] = []
        stage.onSound = { sounds.append($0) }
        stage.enqueue([.bridgeMoved(cell: GridPoint(3, 3), from: 960, to: 0)])
        #expect(sounds.isEmpty)
        _ = stage.advance(now: 0)
        #expect(sounds == ["drawbridge-loop"])
        _ = stage.advance(now: 3.9)
        #expect(sounds == ["drawbridge-loop"] && stage.bridgeTurns[GridPoint(3, 3)] ?? 0 > 0)
        _ = stage.advance(now: 4.05)
        #expect(sounds == ["drawbridge-loop", "drawbridge-stop"] && stage.bridgeTurns[GridPoint(3, 3)] == nil)
    }

    /// The weapon failure's effect sequence (`0x40f420`): only "technical problems" (kind 1) goes on to the fire explosion and the blood and the soldier's fall; a jammed or damaged weapon (kinds 2, 3) shows the message and the circle only.
    @Test func onlyTechnicalProblemsBlowUpAndKillTheSoldier() throws {
        for kind in 1...3 {
            let game = try started(units: [alien(x: 9, y: 0)])
            let stage = try stage()
            stage.reconcile(game, catalogue: catalogue)
            let soldier = game.squad[2].id
            stage.enqueue([.malfunction(unit: soldier, kind: kind)])
            _ = stage.advance(now: 0)
            _ = stage.advance(now: 0.05)
            #expect(stage.blobs.blobs.contains { $0.type == 50 } == (kind == 1), "the fire explosion's puffs (type 50) come only with kind 1 (kind \(kind))")
            #expect((stage.figures[soldier] == nil) == (kind == 1), "the dead soldier's model is hidden as the fire starts (kind \(kind))")
        }
    }

    /// A Squee'Coo hit down to five (`0x46f210`): its figure goes at once and the Squee'Ther that follows appears on the cell.
    @Test func aTransformedUnitsFigureGivesWayToTheNewOne() throws {
        let game = try started(units: [alien(x: 8, y: 0), alien(x: 9, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue, hiding: [])
        let aliens = game.units.indices.filter { !game.units[$0].isHuman }
        let (old, new) = (aliens[0], aliens[1])
        stage.reconcile(game, catalogue: catalogue, hiding: [new])
        #expect(stage.figures[old] != nil && stage.figures[new] == nil)
        stage.enqueue([.transformed(unit: old, cell: GridPoint(8, 0)), .appeared(unit: new, cell: GridPoint(8, 0))])
        play(stage)
        #expect(stage.figures[old] == nil && stage.figures[new] != nil, "the old figure is gone and the new one stands there")
    }

    /// The change is made in the draw of the shot's impact (`0x40da52`), not after its blood and numbers. The new unit may take the old one's number.
    @Test(arguments: [false, true]) func theNewUnitStandsThereFromTheImpactOn(sameNumber: Bool) throws {
        let game = try started(units: [alien(x: 8, y: 0), alien(x: 9, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue, hiding: [])
        let shooter = game.squad[0].id
        let aliens = game.units.indices.filter { !game.units[$0].isHuman }
        let (old, new) = (aliens[0], sameNumber ? aliens[0] : aliens[1])
        if !sameNumber { stage.reconcile(game, catalogue: catalogue, hiding: [new]) }
        var hit = false
        stage.onImpact = { _, _, _, _ in hit = true }
        stage.enqueue([.shot(attacker: shooter, target: old, hit: true, killed: false, melee: false),
                       .transformed(unit: old, cell: GridPoint(9, 1)), .appeared(unit: new, cell: GridPoint(9, 1))])
        var now = 0.0
        while !hit && stage.advance(now: now) && now < 10 { now += 1.0 / 60 }
        #expect(hit && stage.isBusy, "the shot is still playing")
        #expect(sameNumber || stage.figures[old] == nil)
        #expect(stage.figures[new]?.x == 9 * Battlefield.cellSize && stage.figures[new]?.z == Battlefield.cellSize)
        play(stage, from: now)
        #expect(stage.figures[new] != nil, "and it stays when the shot is over")
    }

    /// The playback takes at most 8 steps that finish at once in a frame. However the computer's move ends, the bar is down when the playback says it is done: a bar left standing keeps the screen in the computer's mode, with no way to give orders.
    @Test(arguments: 0...20) func theComputersBarGoesWithTheLastStep(instantSteps: Int) throws {
        let game = try started()
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let unit = try #require(game.units.firstIndex { $0.owner == .computer })
        stage.enqueue([.progress(done: 1, total: 1)] + Array(repeating: .stood(unit: unit, cell: GridPoint(8, 0)), count: instantSteps))
        play(stage)
        #expect(!stage.isBusy && stage.computerProgress == nil)
    }

    /// `0x411b00`: the alien is at the roof while the camera turns up to it, the roof breaks, it falls with the camera on it and lands with its sound.
    @Test func aRoofUnitFallsFromTheRoofToTheFloor() throws {
        var game = try started()
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        var sounds: [String] = []
        stage.onSound = { sounds.append($0) }
        let mark = game.happenings.count
        game.roofUnit(spot: GridPoint(8, 1), height: 20, type: 50)
        let unit = try #require(game.units.firstIndex { $0.position == GridPoint(8, 1) })
        stage.enqueue(Array(game.happenings[mark...]))
        stage.reconcile(game, catalogue: catalogue)
        var now = 0.0, lifts: [Float] = [], aimed: [Float] = []
        while stage.advance(now: now) && now < 10 {
            if let lift = stage.figures[unit]?.lift, lifts.last != lift { lifts.append(lift) }
            if let height = stage.cameraRequest?.target?.y, aimed.last != height { aimed.append(height) }
            stage.cameraRequest = nil
            now += 1.0 / 60
        }
        #expect(lifts.first == 32000 && lifts.last == 0 && lifts == lifts.sorted(by: >), "it only comes down: \(lifts)")
        #expect(aimed.first == 32000 && aimed.count > 5 && aimed == aimed.sorted(by: >), "the camera follows it down: \(aimed)")
        #expect(sounds.filter { $0 == "crush" || $0 == "drop" } == ["crush", "drop"])
        #expect(!stage.isBusy)
    }

    /// A door slide takes 10 draws (`0x410d01`): its pose goes from shut to open through the steps, and the stage forgets it when the queue is played.
    @Test func aDoorSlidesOpenOverTenDrawsAndThePoseIsForgottenAtTheEnd() throws {
        let game = try started()
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let cell = GridPoint(5, 5)
        stage.enqueue([.doorMoved(cell: cell, opening: true)])
        #expect(stage.doorPoses[cell] == 0, "it waits shut until its step")
        var now = 0.0, middle: Float?
        while stage.advance(now: now) && now < 5 {
            if middle == nil, now >= 0.25 { middle = stage.doorPoses[cell] }
            now += 1.0 / 60
        }
        #expect(abs((middle ?? -1) - 0.5) < 0.2, "half way at a quarter of a second: \(String(describing: middle))")
        #expect(stage.doorPoses.isEmpty && now >= 0.5 - 0.05)
    }

    @Test func aWalkMovesTheFigureCellByCellToItsDestination() throws {
        var game = try started()
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let soldier = game.squad[2].id
        let start = game.units[soldier].position!
        #expect(stage.figures[soldier]?.x == Float(start.x) * Battlefield.cellSize)

        let mark = game.happenings.count
        try game.move(soldier, to: GridPoint(start.x + 3, start.y))
        stage.enqueue(Array(game.happenings[mark...]))
        #expect(stage.isBusy)
        #expect(stage.figures[soldier]?.x == Float(start.x) * Battlefield.cellSize, "the picture still shows the old place")

        var midway: Float?
        let seconds = play(stage) { if midway == nil, let x = stage.figures[soldier]?.x, x > Float(start.x) * Battlefield.cellSize + 1000 { midway = x } }
        #expect(midway != nil && midway! < Float(start.x + 3) * Battlefield.cellSize, "it passed through the cells in between")
        #expect(!stage.isBusy)
        #expect(stage.figures[soldier]?.x == Float(start.x + 3) * Battlefield.cellSize)
        #expect(abs((stage.figures[soldier]?.yaw ?? 0) - .pi / 2) < 1e-4, "walking east it faces east")
        #expect(stage.figures[soldier]?.clip == nil)
        // Six draws a cell at 20 a second (`0x40ebb0`): three cells take 0.9 s, whatever the animation.
        #expect(abs(seconds - 0.9) < 0.15)
    }

    @Test func anAlienWalksOnlyBeforeEyesThatWouldSeeIt() throws {
        let game = try started(units: [alien(x: 8, y: 0)])
        let alienID = game.units.firstIndex { !$0.isHuman }!
        let from = game.units[alienID].position!, to = GridPoint(from.x - 2, from.y)
        func run(seenAt: @escaping (Int, GridPoint) -> Bool, shown: Bool = true) throws -> (instant: Bool, pov: Bool) {
            let stage = try stage()
            stage.reconcile(game, catalogue: catalogue)
            stage.computerUnits = [alienID]
            stage.eyeHeights = [alienID: 1600]
            stage.seenAt = seenAt
            stage.enemyMoveShown = shown
            stage.enqueue([.moved(unit: alienID, path: [GridPoint(from.x - 1, from.y), to])])
            _ = stage.advance(now: 0)
            _ = stage.advance(now: 0.1)
            let atEnd = stage.figures[alienID]?.x == Float(to.x) * Battlefield.cellSize
            return (atEnd, stage.pointOfView != nil)
        }
        let unseen = try run { _, _ in false }
        #expect(unseen.instant && !unseen.pov, "a move nobody could see happens at once")
        let appears = try run { _, cell in cell == to }
        #expect(!appears.instant && appears.pov, "an alien that comes into sight is shown from its own eyes")
        let inSight = try run { _, _ in true }
        #expect(!inSight.instant && !inSight.pov, "one that was in sight already is watched from where the camera stands")
        let off = try run(seenAt: { _, _ in true }, shown: false)
        #expect(off.instant && !off.pov, "with Enemy Move off nothing is shown")
    }

    @Test func aKilledTargetIsGoneAndTheShooterFacedIt() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let shooter = game.squad[2].id, target = game.units.firstIndex { !$0.isHuman }!
        #expect(stage.figures[target] != nil)

        stage.enqueue([.shot(attacker: shooter, target: target, hit: true, killed: true, melee: false)])
        var shooterYaw: Float = 0
        play(stage) {
            shooterYaw = stage.figures[shooter]?.yaw ?? 0
        }
        #expect(abs(shooterYaw - .pi / 2) < 1e-3, "the shooter turned to face it (east)")
        #expect(stage.figures[target] == nil && stage.figures[shooter] != nil)
    }

    /// The loop that ends a blast (`0x40e2f2`) goes on while the effects it counts are alive (`0x42b4a0`), so a victim's splatter plays out before the next step starts.
    @Test func aBlastsStepLastsUntilItsEffectsAreGone() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let target = game.units.firstIndex { !$0.isHuman }!
        stage.enqueue([.hurt(unit: target, killed: true, weapon: 36)])
        let length = play(stage)
        #expect(stage.figures[target] == nil, "the model went when the step ended")
        #expect(!stage.blobs.isRunning && length > 0.5, "the step ended with the effects, after \(length) s")
    }

    @Test func aMissLeavesTheTargetStanding() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let shooter = game.squad[2].id, target = game.units.firstIndex { !$0.isHuman }!
        stage.enqueue([.shot(attacker: shooter, target: target, hit: false, killed: false, melee: false)])
        play(stage)
        #expect(stage.figures[target] != nil && stage.figures[shooter]?.clip == nil)
    }

    @Test func skippingJumpsToTheStatesPlaces() throws {
        var game = try started()
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let soldier = game.squad[2].id
        let start = game.units[soldier].position!
        try game.move(soldier, to: GridPoint(start.x + 2, start.y))
        stage.enqueue(game.happenings)
        _ = stage.advance(now: 0)
        stage.skip()
        #expect(!stage.isBusy)
        stage.reconcile(game, catalogue: catalogue)
        #expect(stage.figures[soldier]?.x == Float(start.x + 2) * Battlefield.cellSize)
    }

    @Test func reconcileDropsTheDeadAndDoesNotDisturbAPlayback() throws {
        var game = try started()
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let soldier = game.squad[2].id
        let alienID = game.units.firstIndex { !$0.isHuman }!
        #expect(stage.figures.count == game.units.filter(\.isAlive).count, "\(game.units.map(\.name))")
        game.units[alienID].hitPoints = 0
        stage.reconcile(game, catalogue: catalogue)
        #expect(stage.figures[alienID] == nil, "idle: figures follow the state")

        let start = game.units[soldier].position!
        try game.move(soldier, to: GridPoint(start.x + 2, start.y))
        stage.enqueue(game.happenings)
        game.units[game.squad[0].id].hitPoints = 0
        stage.reconcile(game, catalogue: catalogue)
        #expect(stage.figures[game.squad[0].id] != nil, "while a playback runs, nobody is removed or moved")
        #expect(stage.figures[soldier]?.x == Float(start.x) * Battlefield.cellSize)
    }

    @Test func anglesTurnTheShortWay() {
        #expect(abs(FigureStage.difference(0.1, 2 * .pi - 0.1) - -0.2) < 1e-5)
        #expect(FigureStage.turn(0, toward: .pi / 2, by: 0.3) == 0.3)
        #expect(FigureStage.turn(0, toward: .pi / 2, by: 9) == .pi / 2)
        #expect(FigureStage.turn(0.1, toward: 2 * .pi - 0.1, by: 0.1) == 0.0)
    }

    @Test func aPlantedPackBurstsInAFireExplosionAndTheStageWaitsForItToEnd() throws {
        let stage = try stage()
        stage.enqueue([.planted(unit: 0, cell: GridPoint(2, 0))])
        #expect(stage.advance(now: 0) && !stage.blobs.isEmpty)
        #expect(stage.advance(now: 0.5), "the puffs last 8 ticks each, the last 15 + 16 ticks late")
        var now = 0.5
        while stage.advance(now: now) && now < 10 { now += 0.05 }
        #expect(now > 1 && now < 4 && stage.blobs.isEmpty, "over after about \(now) s")
    }

    @Test func aBoxGlidesToItShowsItsMessageForFortyFramesThenGlidesBack() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let soldier = game.squad[0].id
        stage.enqueue([.found(unit: soldier, message: 2, cell: GridPoint(2, 0))])
        #expect(stage.advance(now: 0))
        #expect(stage.cameraRequest?.remember == true && stage.eventMessage == nil, "the camera is kept and glides first, the window waits for it")
        stage.cameraRequest = nil
        #expect(stage.advance(now: 0.15) && stage.eventMessage == 2)
        #expect(stage.advance(now: 2.0), "the window is still up after 40 frames at 20 a second (2 s) from its start")
        #expect(stage.advance(now: 2.2) && stage.eventMessage == nil && stage.cameraRequest?.restore == true, "then the camera glides back")
        #expect(!stage.advance(now: 2.4))
    }

    /// `0x416ad0`: the camera is kept and glides to the soldier's cell looking at the lever, the lever sounds for 10 draws, then the camera glides back.
    @Test func aLeverPullGlidesToItSoundsForTenDrawsAndGlidesBack() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        var sounds: [String] = []
        stage.onSound = { sounds.append($0) }
        stage.reconcile(game, catalogue: catalogue)
        let soldier = game.squad[0].id
        stage.enqueue([.levered(unit: soldier, cell: GridPoint(2, 0), down: true)])
        #expect(stage.advance(now: 0))
        let request = try #require(stage.cameraRequest)
        #expect(request.remember && request.eye != nil && request.target != nil && request.eye?.y == request.target?.y, "a level look from the soldier's cell at the lever")
        #expect(stage.isInScriptSequence && sounds.isEmpty, "the sound waits for the glide")
        stage.cameraRequest = nil
        #expect(stage.advance(now: 0.15) && sounds == ["lever"])
        #expect(stage.advance(now: 0.5), "10 draws are half a second")
        #expect(stage.advance(now: 0.7) && stage.cameraRequest?.restore == true, "then the camera glides back")
        #expect(!stage.advance(now: 0.9))
    }

    /// `Platform` (`0x412a00`): the camera glides onto the platform once, then every draw of the slide puts it (`SetCamera`, no glide) on the eye it had, looking at the platform where it has got to.
    @Test func aPlatformSlideSetsTheCameraOnTheModelEveryDrawAfterTheGlide() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let size = Battlefield.cellSize
        stage.enqueue([.platform(origin: GridPoint(1, 0), centre: GridPoint(1, 0), step: GridPoint(1, 0), distance: 3, carried: [], objects: [])])
        #expect(stage.platformLag[GridPoint(1, 0)] == SIMD2(-3 * size, 0), "the model stands at its start from the moment the move is queued, not at its landing")
        #expect(!stage.isInScriptSequence)
        #expect(stage.advance(now: 0))
        #expect(stage.isInScriptSequence, "a click during the slide is ignored: the executable's loop does not read it")
        #expect(stage.cameraRequest?.set == false, "first the glide onto the platform")
        stage.cameraRequest = nil
        #expect(stage.advance(now: 0.15))
        stage.cameraRequest = nil
        #expect(stage.advance(now: 0.17) && stage.cameraRequest == nil, "no draw has moved the model yet, so the camera stays where the glide left it")
        #expect(stage.advance(now: 0.5))
        let early = try #require(stage.cameraRequest)
        stage.cameraRequest = nil
        #expect(stage.advance(now: 1.5))
        let later = try #require(stage.cameraRequest)
        #expect(early.set && later.set && early.eye == nil, "each draw sets the camera on the eye it has")
        #expect(try #require(later.target).x > (try #require(early.target)).x + size, "and looks at the platform where it has got to")
    }

    /// The state has a platform's soldiers on the landing cells at once, the picture keeps them at the start until the slide runs: the free view of the battle's start stands over that cell (`BattleScreen.syncPhase`).
    @Test func aSoldierOnAPlatformIsAtItsStartUntilItSlides() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let soldier = game.squad[0].id
        #expect(stage.cellOnPlatformStart(of: soldier) == nil, "no platform queued")
        stage.enqueue([.platform(origin: GridPoint(1, 0), centre: GridPoint(1, 0), step: GridPoint(1, 0), distance: 3, carried: [soldier], objects: [])])
        let figure = try #require(stage.figures[soldier])
        #expect(stage.cellOnPlatformStart(of: soldier) == GridPoint(Int((figure.x / Battlefield.cellSize).rounded()), Int((figure.z / Battlefield.cellSize).rounded())))
    }

    /// `Elevator` (`0x4125d0`): the cell is drawn at its old height until the ride runs, then moves 800 a draw with the camera on it; a second ride of the same cell stays where it is until the first is over.
    @Test func anElevatorRidesFromItsOldHeight() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        var sounds: [String] = []
        stage.onSound = { sounds.append($0) }
        let cell = GridPoint(1, 0)
        stage.enqueue([.elevator(cell: cell, delta: -1600), .elevator(cell: cell, delta: 800)])
        #expect(stage.elevatorLag[cell] == 800, "both rides are still to come: the cell is drawn where it started")
        var seen: [Float] = []
        var now = 0.0
        while stage.advance(now: now) && now < 10 {
            #expect(stage.isInScriptSequence)
            if let lag = stage.elevatorLag[cell], lag != seen.last { seen.append(lag) }
            now += 0.05
        }
        #expect(seen == [800, 0, -800], "down 800 a draw past the middle height to its foot, then up again")
        #expect(stage.elevatorLag.isEmpty)
        #expect(sounds == ["elevator-loop", "elevator-stop", "elevator2", "elevator-loop", "elevator-stop", "elevator2"])
    }

    /// An alien the squad did not see before a slide has no figure while the platform carries it (the executable draws the units it flagged visible and refreshes the flags when the sequence ends, `0x4130e6`): it is made when
    /// its own slide is over, at the cell the platform put it on, not at once and not at the end of the whole script.
    @Test func anAlienUnseenBeforeASlideAppearsWhenItsSlideEnds() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        let hidden = game.units.filter { $0.owner == .computer }.map(\.id)
        stage.reconcile(game, catalogue: catalogue, hiding: Set(hidden))
        let unit = try #require(hidden.first)
        #expect(stage.figures[unit] == nil)
        var refreshed = 0
        stage.onSightRefresh = { refreshed += 1 }
        stage.enqueue([.platform(origin: GridPoint(1, 0), centre: GridPoint(1, 0), step: GridPoint(1, 0), distance: 3, carried: [unit], objects: [])])
        stage.reconcile(game, catalogue: catalogue)   // the picture refreshes while the slide is queued: the figure must not appear at the landing cell
        #expect(stage.figures[unit] == nil && stage.pendingAppearances.contains(unit))
        var now = 0.0
        while stage.advance(now: now) && now < 60 { now += 0.04 }
        #expect(!stage.pendingAppearances.contains(unit) && refreshed == 1, "the slide is over: the picture is refreshed")
    }

    /// The platform routine neither shows nor hides a unit (`0x412a00`): a rider no soldier sees is not drawn while it rides.
    @Test func anUnseenRiderIsNotDrawnAndShowsNoSpikeWhileItRides() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        let hidden = game.units.filter { $0.owner == .computer }.map(\.id)
        stage.reconcile(game, catalogue: catalogue, hiding: Set(hidden))
        let unit = try #require(hidden.first)
        let landing = try #require(game.units[unit].position)
        stage.enqueue([.platform(origin: GridPoint(1, 0), centre: GridPoint(1, 0), step: GridPoint(1, 0), distance: 3, carried: [unit], objects: [])])
        stage.markedUnits = [unit: landing]
        stage.reconcile(game, catalogue: catalogue)   // the landing cell may be in sight: no figure may appear there
        #expect(stage.figures[unit] == nil && stage.markerPositions.isEmpty)
    }

    /// A detected rider's spike moves with the platform (`0x4050a0` sets the scene object's position whatever its draw state). The sight is rebuilt at the end of the slide only when a unit is selected (`0x4130e6`).
    @Test(arguments: [true, false]) func aDetectedRidersSpikeRidesThePlatform(selected: Bool) throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.sightRefreshesAfterSlides = selected
        let hidden = game.units.filter { $0.owner == .computer }.map(\.id)
        stage.reconcile(game, catalogue: catalogue, hiding: Set(hidden))
        let unit = try #require(hidden.first)
        let landing = try #require(game.units[unit].position)
        let start = GridPoint(landing.x - 3, landing.y)
        stage.markedUnits = [unit: start]
        var refreshed = 0
        stage.onSightRefresh = { refreshed += 1 }
        stage.enqueue([.platform(origin: GridPoint(1, 0), centre: GridPoint(1, 0), step: GridPoint(1, 0), distance: 3, carried: [unit], objects: [])])
        stage.markedUnits = [unit: landing]   // the picture refreshes with the state's cell while the slide is queued
        let size = Battlefield.cellSize
        #expect(stage.markerPositions == [SIMD2(Float(start.x), Float(start.y)) * size])
        var now = 0.0
        while stage.advance(now: now) && now < 60 { now += 0.04 }
        #expect(stage.figures[unit] == nil)
        #expect(stage.markerPositions == [SIMD2(Float(landing.x), Float(landing.y)) * size], "the spike has arrived with the platform")
        #expect(refreshed == (selected ? 1 : 0))
    }

    /// The sight is rebuilt after every slide (`0x4130e6`), so an alien that waits on a later platform changes before its own ride.
    @Test(arguments: [true, false]) func aWaitingRiderIsJudgedAfterAnEarlierSlide(seen: Bool) throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        let unit = try #require(game.units.firstIndex { $0.owner == .computer })
        stage.reconcile(game, catalogue: catalogue, hiding: [unit])
        let landing = try #require(game.units[unit].position)
        let start = GridPoint(landing.x - 3, landing.y)
        stage.markedUnits = [unit: start]
        var asked: [[Int: GridPoint]] = []
        stage.sightAfterSlide = { asked.append($0); return [unit: seen ? .seen(start, .north) : .hidden] }
        var refreshed = 0
        stage.onSightRefresh = { refreshed += 1 }
        stage.enqueue([.platform(origin: GridPoint(1, 0), centre: GridPoint(1, 0), step: GridPoint(1, 0), distance: 3, carried: [], objects: []),
                       .platform(origin: GridPoint(2, 0), centre: GridPoint(2, 0), step: GridPoint(1, 0), distance: 3, carried: [unit], objects: [])])
        let size = Battlefield.cellSize
        #expect(stage.figures[unit] == nil && stage.markerPositions == [SIMD2(Float(start.x), Float(start.y)) * size])
        var now = 0.0
        while refreshed == 0 && stage.advance(now: now) && now < 60 { now += 0.04 }
        #expect(asked == [[unit: GridPoint(3, 0)]])
        #expect(stage.markerPositions.isEmpty)
        #expect((stage.figures[unit] != nil) == seen)
        if seen { #expect(stage.figures[unit]?.x == Float(start.x) * size, "it waits where it stands") }
    }

    /// The rebuild counts a soldier who has yet to ride where he still stands (`0x4130e6`): an alien off the platforms that he loses sight of by the first slide is gone before his own.
    @Test(arguments: [true, false]) func theSightBetweenSlidesCountsAWaitingSoldierWhereHeStands(selected: Bool) throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.sightRefreshesAfterSlides = selected
        stage.reconcile(game, catalogue: catalogue)
        let soldier = try #require(game.units.firstIndex { $0.owner != .computer })
        let other = try #require(game.units.firstIndex { $0.owner == .computer })
        var asked: [[Int: GridPoint]] = []
        stage.sightAfterSlide = { asked.append($0); return [other: .hidden] }
        var refreshed = 0
        stage.onSightRefresh = { refreshed += 1 }
        stage.enqueue([.platform(origin: GridPoint(1, 0), centre: GridPoint(1, 0), step: GridPoint(1, 0), distance: 3, carried: [], objects: []),
                       .platform(origin: GridPoint(2, 0), centre: GridPoint(2, 0), step: GridPoint(0, 1), distance: 2, carried: [soldier], objects: [])])
        #expect(stage.ridesAhead == [soldier: GridPoint(0, 2)])
        var now = 0.0
        while stage.advance(now: now) && (selected ? asked.isEmpty : now < 2) && now < 60 { now += 0.04 }
        #expect(asked == (selected ? [[soldier: GridPoint(0, 2)]] : []))
        #expect((stage.figures[other] == nil) == selected)
        while stage.advance(now: now) && now < 60 { now += 0.04 }
        #expect(stage.ridesAhead.isEmpty)
    }

    /// An alien no soldier saw jumps into sight: it is not standing on its landing spot while the ones before it move (the user's report).
    @Test(arguments: [true, false]) func anUnseenAlienThatComesIntoSightIsNotThereBeforeItsOwnMove(jumps: Bool) throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        let unit = try #require(game.units.firstIndex { $0.owner == .computer })
        let soldier = try #require(game.units.firstIndex { $0.owner != .computer })
        stage.computerUnits = [unit]
        stage.seenAt = { _, _ in true }
        stage.reconcile(game, catalogue: catalogue, hiding: [unit])
        let landing = try #require(game.units[unit].position)
        let start = GridPoint(landing.x + 3, landing.y)
        stage.markedUnits = [unit: start]
        stage.enqueue([.moved(unit: soldier, path: [try #require(game.units[soldier].position)]), .stood(unit: unit, cell: start),
                       jumps ? .jumped(unit: unit, from: start, to: landing) : .moved(unit: unit, path: [landing])])
        stage.markedUnits = [:]
        stage.reconcile(game, catalogue: catalogue)   // the state has it in sight on the landing cell already
        let size = Battlefield.cellSize
        #expect(stage.figures[unit] == nil)
        #expect(stage.markerPositions == [SIMD2(Float(start.x), Float(start.y)) * size], "its spike stays until it moves")
        var now = 0.0
        while stage.figures[unit] == nil && stage.advance(now: now) && now < 60 { now += 0.04 }
        #expect(stage.figures[unit]?.x == Float(start.x) * size, "it starts from where it was")
        while stage.advance(now: now) && now < 60 { now += 0.04 }
        #expect(stage.figures[unit]?.x == Float(landing.x) * size && stage.markerPositions.isEmpty)
    }

    /// An alien walks in sight and ends on a cell no soldier sees: the state has it there and marks it, but the spike stays away until the walk is over (the user's report: a spike before the move looked like one alien too many).
    @Test func aWalkingAlienShowsItsSpikeOnlyWhenItHasArrived() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let unit = try #require(game.units.firstIndex { $0.owner == .computer })
        let landing = try #require(game.units[unit].position)
        let start = GridPoint(landing.x + 2, landing.y)
        stage.markedUnits = [unit: start]
        #expect(stage.hiddenMarkers == [start], "standing still, it is marked")
        stage.enqueue([.moved(unit: unit, path: [GridPoint(landing.x + 1, landing.y), landing])])
        stage.markedUnits = [unit: landing]   // the state's picture, taken after the queueing
        #expect(stage.hiddenMarkers == [start], "the walk is still to come: the spike stays where it was")
        #expect(stage.advance(now: 0))
        #expect(stage.hiddenMarkers.isEmpty, "and while it plays")
        var now = 0.0
        while stage.advance(now: now) && now < 60 { now += 0.04 }
        #expect(stage.hiddenMarkers == [landing], "arrived: the spike shows")
    }

    @Test func aBridgeDropsAndTurnsWithItsUnitsThenTheyAreGone() throws {
        let game = try started(units: [alien(x: 4, y: 0)])
        let stage = try stage()
        stage.reconcile(game, catalogue: catalogue)
        let soldier = game.squad[0].id
        stage.enqueue([.bridgeFall(centre: GridPoint(1, 0), frames: 30, units: [soldier])])
        #expect(stage.bridgeFalls[GridPoint(1, 0)] == FigureStage.BridgeFall(), "listed from the start, still where it stood")
        #expect(stage.advance(now: 0))
        #expect(stage.cameraRequest?.remember == true && stage.cameraRequest?.set == false, "the camera is kept and glides onto the bridge first")
        stage.cameraRequest = nil
        #expect(stage.advance(now: 0.15))
        #expect(stage.advance(now: 0.65))
        let fall = try #require(stage.bridgeFalls[GridPoint(1, 0)])
        #expect(fall.drop > 0 && fall.yaw != 0 && fall.tiltY != 0 && stage.figures[soldier]?.lift ?? 0 < 0, "the model and the soldier sink")
        let request = try #require(stage.cameraRequest)
        #expect(request.set && request.dive > 0)
        #expect(stage.advance(now: 2.0), "the 30 draws are 1.5 s after the glide")
        #expect(stage.figures[soldier] == nil && stage.bridgeFalls.isEmpty && stage.cameraRequest?.restore == true, "the fallen and the model are gone and the camera goes back")
        stage.cameraRequest = nil
        #expect(!stage.advance(now: 2.3))
    }
}

@Suite struct CinematicKindTests {
    @Test func onlyAWeaponAlertHasTheAlertWords() {
        typealias C = FigureStage.Cinematic
        #expect(C(unit: 0, hot: false, progress: 0).isWeaponAlert && C(unit: 0, hot: true, progress: 0).isWeaponAlert)
        #expect(!C(unit: 0, hot: false, progress: 0, skillLevels: 1).isWeaponAlert, "a skill level's camera is not an out-of-ammunition alert")
        #expect(!C(unit: 0, hot: false, progress: 0, healAmount: 3).isWeaponAlert)
        #expect(!C(unit: 0, hot: false, progress: 0, poisoned: true).isWeaponAlert)
    }
}


@Suite struct AppearanceTests {
    /// A unit the script inserts is drawn from its own first step on, not when the state has it nor when the script's `InsertUnit` is played: the second of two inserted aliens stood on the ground, gun in hand, while the first one acted
    /// (the user's report of `_C_103`). One that is already dead by then (the defenders shot it) is still seen to act.
    @Test func anInsertedUnitIsDrawnFromItsOwnFirstStep() throws {
        let game = GameState(map: field(units: [alien(x: 6, y: 1)]), rules: rules, squad: [0])
        let stage = try stage()
        let alienID = game.units.firstIndex { $0.typeID == 50 }!
        stage.computerUnits = [alienID]
        stage.enqueue([.camera(eye: SIMD3(0, 3000, 0), target: .zero), .appeared(unit: alienID, cell: GridPoint(6, 1))])
        stage.reconcile(game, catalogue: catalogue)
        #expect(stage.figures[alienID] == nil, "the state has the alien, the picture waits for its turn")
        stage.cameraIsMoving = { false }
        play(stage)
        #expect(stage.figures[alienID] == nil, "the insertion alone does not draw it: it has not acted yet")
        stage.enqueue([.moved(unit: alienID, path: [GridPoint(5, 1)])])
        play(stage)
        #expect(stage.figures[alienID] != nil, "its own move made it, where the script put it")
    }

    /// Dr. Reich, whom the script inserts when his door is opened, acts at no step of his own and is no alien in the fog: he stands there from the moment he is made, so the camera that comes to show him finds him.
    @Test func anInsertedUnitOfTheSquadsSideIsDrawnAtOnce() throws {
        var game = GameState(map: field(units: [alien(x: 6, y: 1)]), rules: rules, squad: [0])
        let alienID = game.units.firstIndex { $0.typeID == 50 }!
        game.units[alienID].owner = .human(player: 1)
        let stage = try stage()
        stage.enqueue([.appeared(unit: alienID, cell: GridPoint(6, 1))])
        stage.reconcile(game, catalogue: catalogue)
        #expect(stage.figures[alienID] == nil, "not before its moment in the sequence")
        stage.cameraIsMoving = { false }
        play(stage)
        #expect(stage.pendingAppearances.isEmpty && stage.figures[alienID] != nil, "its moment comes with the insertion")
    }

    @Test func aKilledInsertedUnitStillGetsItsFigure() throws {
        var game = GameState(map: field(units: [alien(x: 6, y: 1)]), rules: rules, squad: [0])
        let alienID = game.units.firstIndex { $0.typeID == 50 }!
        game.units[alienID].hitPoints = 0
        let stage = try stage()
        stage.enqueue([.appeared(unit: alienID, cell: GridPoint(6, 1)), .moved(unit: alienID, path: [GridPoint(5, 1)])])
        stage.reconcile(game, catalogue: catalogue)
        play(stage)
        #expect(stage.figures[alienID] != nil, "the model's name was kept although the unit is dead in the final state")
    }
}

@Suite struct EffectCardTests {
    /// The expected values are `Eng3d.dll`'s own (`_E3D_init_matrix_RzRxRy` and `_E3D_c_rotate_coordinate` in the emulator), in the scene's order (x, height, depth).
    @Test func threeAngleWordsTurnAPointAsTheEngineDoes() {
        func turned(_ point: SIMD3<Float>, _ words: SIMD3<Float>) -> SIMD3<Float> { FigureStage.engineTurn(point, words: words * (2 * .pi / 4096)) }
        #expect(simd_length(turned(SIMD3(10000, 0, 0), SIMD3(140, 140, 140)) - SIMD3(9640, -1639, -2083)) < 6)
        #expect(simd_length(turned(SIMD3(10000, 0, 0), SIMD3(700, 700, 700)) - SIMD3(9063, -508, -4191)) < 6)
        #expect(simd_length(turned(SIMD3(0, 10000, 0), SIMD3(3000, 100, 900)) - SIMD3(9990, 355, -209)) < 6)
    }

    /// Of two polygons back to back only the one that faces the eye is drawn (`0x4051fc`), whatever the model: a glowing card is not added twice.
    @Test func onlyThePolygonFacingTheEyeIsKept() throws {
        let corners: [SIMD3<Int>] = [SIMD3(-800, 0, -500), SIMD3(800, 0, -500), SIMD3(800, 0, 500), SIMD3(-800, 0, 500)]
        let card = makeObject(vertices: corners, polygons: [polygonRecord(indices: [0, 1, 2, 3]), polygonRecord(indices: [3, 2, 1, 0])])
        let library = makeLibrary([("A_FUNKE.3DI", card)])
        let prototype = try ObjectLibrary(directory: library.directory, payload: library.payload).prototype(named: "A_FUNKE.3DI")
        func triangles(_ eye: SIMD3<Float>?) -> Int {
            var mesh = RenderMesh()
            mesh.append(prototype, seenFrom: eye) { SIMD3(Float($0.x), Float($0.z), Float($0.y)) }
            return mesh.indices.count / 3
        }
        #expect(triangles(nil) == 4)
        #expect(triangles(SIMD3(0, 0, -20000)) == 2)
        #expect(triangles(SIMD3(0, 0, 20000)) == 2)
    }

    /// A blood card is one polygon with a plane facing -y: the engine draws it only for an eye on that side (`0x4051fc`).
    @Test func aBloodCardIsSeenFromOneSideOnly() throws {
        // Wound as `A_BLUT4`'s polygon is.
        let card = makeObject(vertices: [SIMD3(-800, 0, -500), SIMD3(800, 0, -500), SIMD3(800, 0, 500), SIMD3(-800, 0, 500)], polygons: [polygonRecord(indices: [3, 2, 1, 0])])
        let library = makeLibrary([("A_BLUT4.3DI", card)])
        let stage = FigureStage(actors: [:], objects: try ObjectLibrary(directory: library.directory, payload: library.payload))
        stage.goreLevel = 3
        stage.spawnEffects(atCell: GridPoint(3, 1), killed: false, now: 0)
        #expect(!stage.mesh(now: 0).vertices.isEmpty, "with no camera both sides are drawn")
        stage.viewEye = SIMD3(9600, 16000, -20000)
        #expect(!stage.mesh(now: 0).vertices.isEmpty, "from the lower rows")
        stage.viewEye = SIMD3(9600, 16000, 30000)
        #expect(stage.mesh(now: 0).vertices.isEmpty, "from the higher rows")
    }

    /// The Mine Thrower's burst starts at the cell object's height (`0x4296d7`): on a wall its top, on open ground the floor.
    @Test func aShellBurstsAtTheHeightOfTheCellsObject() throws {
        let library = makeLibrary([])
        let stage = FigureStage(actors: [:], objects: try ObjectLibrary(directory: library.directory, payload: library.payload))
        stage.wallHeight = { $0 == GridPoint(3, 1) ? 8008 : nil }
        stage.spawnEffects(atCell: GridPoint(3, 1), killed: false, now: 0, weapon: 8)
        let onWall = stage.blobs.blobs.filter { $0.type == 5 }
        #expect(onWall.count == 15 && onWall.allSatisfy { $0.position.y == 8008 })
        stage.spawnEffects(atCell: GridPoint(5, 1), killed: false, now: 0, weapon: 8)
        #expect(stage.blobs.blobs.filter { $0.type == 5 && $0.position.y == 0 }.count == 15)
    }
}
