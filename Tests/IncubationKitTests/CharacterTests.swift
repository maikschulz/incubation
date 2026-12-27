import Foundation
import Testing
import simd
@testable import IncubationKit

/// Builds the engine's serialised character files.
struct Writer {
    var bytes: [UInt8] = []
    mutating func u16(_ v: Int) { bytes += [UInt8(v & 0xFF), UInt8(v >> 8 & 0xFF)] }
    mutating func u32(_ v: Int) { bytes += (0..<4).map { UInt8(v >> (8 * $0) & 0xFF) } }
    mutating func f32(_ v: Float) { u32(Int(v.bitPattern)) }
    mutating func string(_ s: String) { u32(s.utf8.count); bytes += Array(s.utf8) }
}

/// A model with a root at height 100 and a child 10 units along its x axis, carrying the mesh "T_BLOCK".
func syntheticModel() -> Data {
    var w = Writer()
    w.u32(1); w.string("V100ModelDesc"); w.u32(0); w.u32(2)
    for (mesh, name) in [("", "Root"), ("T_BLOCK", "Block")] {
        w.string("V100PartDesc"); w.u16(0); w.string(mesh); w.u16(0); w.string("V100Part"); w.string(name); w.u32(1); w.u16(0)
    }
    w.u16(1); w.string("SkeletonDesc"); w.u16(1); w.u32(2); w.string("SkeletonNode")
    func node(_ name: String, _ parent: String, _ rows: [[Float]]) {
        w.u16(0); w.string(name); w.string(parent)
        for row in rows { for v in row { w.f32(v) } }
    }
    node("Root", "ROOT", [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 100], [0, 0, 0, 1]])
    node("Block", "Root", [[1, 0, 0, 10], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]])
    w.u16(0); w.string("V100Model"); w.string("T_000")
    return Data(w.bytes)
}

func syntheticAnimation(version: Int = 1, travel: Bool = false, length: Float = 10) -> Data {
    var w = Writer()
    w.u32(1); w.string("KeyFramedAnimationDesc"); w.u16(version)
    if version == 0 { w.u16(1) } else { w.u32(1) }
    w.f32(20); w.string("BREAK")
    if version != 0 { w.u16(0) }
    w.u32(2)
    func track(kind: String, key: String, property: String, bone: String, keys: [(Float, [Float])]) {
        w.string(kind + "MovementDesc")
        if version == 0 { w.u16(0); w.u16(2) } else { w.u16(1) }
        w.u32(keys.count); w.string(key)
        for (frame, values) in keys { w.u16(0); w.f32(frame); for v in values { w.f32(v) } }
        if version == 0 { w.u16(0) } else { w.u32(3) }
        w.u32(100); w.string(bone); w.string(property)
        w.bytes += [UInt8](repeating: 0, count: 6)
        w.string(kind + "Movement"); w.string("\(bone).\(property)"); w.u32(3); w.u16(0)
    }
    // The root rises by 40 over ten frames; the child turns a quarter about z (quaternion x y z w).
    track(kind: "LinearVector", key: "LinearVectorKey", property: "Position", bone: "Root", keys: [(0, [0, 0, 0]), (length, [travel ? 30 : 0, travel ? 20 : 0, 40])])
    let h = Float(0.5).squareRoot()
    track(kind: "LinearRotation", key: "LinearRotationKey", property: "Rotation matrix", bone: "Block", keys: [(0, [0, 0, 0, 1]), (length, [0, 0, h, h])])
    w.string("SkeletonDesc")   // what follows is not read
    return Data(w.bytes)
}

@Suite struct CharacterFormatTests {
    @Test func readsPartsAndSkeleton() throws {
        let model = try CharacterModel(data: syntheticModel())
        #expect(model.name == "T_000")
        #expect(model.parts == [.init(mesh: "", name: "Root"), .init(mesh: "T_BLOCK", name: "Block")])
        #expect(model.nodes.map(\.name) == ["Root", "Block"] && model.nodes.map(\.parent) == [nil, "Root"])
        // Stored row by row with the translation in the last column.
        #expect(model.nodes[0].local.columns.3 == SIMD4(0, 0, 100, 1))
        #expect(model.nodes[1].local.columns.3 == SIMD4(10, 0, 0, 1))
    }

    @Test func globalTransformsChainFromParents() throws {
        let model = try CharacterModel(data: syntheticModel())
        let globals = model.globalTransforms(animation: nil, frame: 0)
        #expect(globals[1].columns.3 == SIMD4(10, 0, 100, 1))
    }

    @Test func readsAnimationsOfBothVersions() throws {
        for version in [1, 0] {
            let animation = try CharacterAnimation(data: syntheticAnimation(version: version))
            #expect(animation.events == [.init(frame: 20, name: "BREAK")], "version \(version)")
            #expect(animation.tracks.map(\.bone) == ["Root", "Block"] && animation.tracks.map(\.property) == [.position, .rotation])
            #expect(animation.tracks[0].keys.count == 2 && animation.duration == 10)
            #expect(animation.frame(ofEvent: "BREAK") == 20)
        }
    }

    @Test func positionKeysAreOffsetsFromTheBindTranslation() throws {
        let model = try CharacterModel(data: syntheticModel())
        let animation = try CharacterAnimation(data: syntheticAnimation())
        #expect(model.localTransforms(animation: animation, frame: 0)[0].columns.3.z == 100)
        #expect(model.localTransforms(animation: animation, frame: 5)[0].columns.3.z == 120, "halfway: 100 + 20")
        #expect(model.localTransforms(animation: animation, frame: 99)[0].columns.3.z == 140, "past the end the last key holds")
    }

    @Test func inPlaceDropsTheRootsTravelButKeepsItsBobbing() throws {
        let model = try CharacterModel(data: syntheticModel())
        let animation = try CharacterAnimation(data: syntheticAnimation(travel: true))
        let walking = model.localTransforms(animation: animation, frame: 10)[0].columns.3
        #expect(walking == SIMD4(30, 20, 140, 1), "a walk cycle carries the root forward")
        let inPlace = model.localTransforms(animation: animation, frame: 10, inPlace: true)
        #expect(inPlace[0].columns.3 == SIMD4(0, 0, 140, 1), "in place only the height changes")
        #expect(inPlace[1].columns.3 == SIMD4(10, 0, 0, 1), "children are not roots")
    }

    @Test func anUprightFigureStandsOnItsCell() {
        let upright = CharacterModel.placement(x: 100, z: 200, yaw: 0)
        #expect(upright * SIMD4<Float>(0, 1000, 0, 1) == SIMD4(100, 1000, 200, 1))
    }

    @Test func animationsForAnotherSkeletonWithDummyBonesDoNotFit() throws {
        let model = try CharacterModel(data: syntheticModel())
        #expect(try CharacterAnimation(data: syntheticAnimation()).fits(model))
        let foreign = CharacterAnimation(tracks: [.init(bone: "Dummy01", property: .rotation, keys: []), .init(bone: "Root", property: .position, keys: [])],
                                         events: [], duration: 1)
        #expect(!foreign.fits(model))
        let fewerBones = CharacterAnimation(tracks: [.init(bone: "Banner", property: .rotation, keys: []), .init(bone: "Bip01 R Arm1", property: .rotation, keys: [])],
                                            events: [], duration: 1)
        #expect(fewerBones.fits(model), "tracks for bones a model lacks move nothing, and are harmless")
    }

    @Test func rotationKeysUseTheTransposedMatrix() throws {
        let model = try CharacterModel(data: syntheticModel())
        let animation = try CharacterAnimation(data: syntheticAnimation())
        // A quarter turn about +z in the standard convention takes x to y; the stored convention is the transpose.
        let local = model.localTransforms(animation: animation, frame: 10)[1]
        #expect(abs(local.columns.0.x) < 1e-6 && abs(local.columns.0.y - -1) < 1e-6, "the first column is (0, -1, 0)")
        #expect(local.columns.3 == SIMD4(10, 0, 0, 1), "the translation stays")
        let halfway = model.localTransforms(animation: animation, frame: 5)[1]
        #expect(abs(simd_length(SIMD3(halfway.columns.0.x, halfway.columns.0.y, halfway.columns.0.z)) - 1) < 1e-5, "interpolated rotations stay rotations")
    }

    @Test func rejectsTruncatedAndForeignFiles() {
        let model = syntheticModel()
        #expect(throws: CharacterError.self) { try CharacterModel(data: model.prefix(40)) }
        #expect(throws: CharacterError.self) { try CharacterModel(data: Data([1, 2, 3])) }
        #expect(throws: CharacterError.self) { try CharacterAnimation(data: syntheticAnimation().prefix(60)) }
    }

    @Test func charactersStandFacingNorthWithFeetOnTheGround() throws {
        // A "foot" mesh under the block: one square polygon at z = 0 in object space, 1,600 units wide.
        let objects = try ObjectLibrary(directory: makeLibrary([("T_BLOCK", makeObject(vertices: [SIMD3(-800, -800, 0), SIMD3(800, -800, 0), SIMD3(800, 800, 0), SIMD3(-800, 800, 0)],
                                                                                   polygons: [polygonRecord(indices: [0, 1, 2, 3])]))]).directory,
                                        payload: makeLibrary([("T_BLOCK", makeObject(vertices: [SIMD3(-800, -800, 0), SIMD3(800, -800, 0), SIMD3(800, 800, 0), SIMD3(-800, 800, 0)],
                                                                                    polygons: [polygonRecord(indices: [0, 1, 2, 3])]))]).payload)
        let model = try CharacterModel(data: syntheticModel())
        let mesh = model.mesh(objects: objects)
        #expect(mesh.vertices.count == 4)
        // The block node sits (10, 0, 100) skeleton units up and along x: x = -10 * 16 (a half turn about z), y = 100 * 16.
        let centre = mesh.vertices.map(\.position).reduce(SIMD3<Float>.zero, +) / 4
        #expect(abs(centre.x - -160) < 1e-3 && abs(centre.y - 1600) < 1e-3 && abs(centre.z) < 1e-3)
    }
}

/// Runs against the real install when it is present.
@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct OriginalCharacterTests {
    @Test func everyModelAndAnimationInTheGameParses() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var models = 0, animations = 0, tracks = 0
        for path in try data.files(under: ".", extensions: ["cho"]) {
            let model = try CharacterModel(data: data.data(for: path))
            #expect(!model.nodes.isEmpty && model.parts.count >= model.nodes.count - 8, "\(path)")
            models += 1
        }
        for path in try data.files(under: ".", extensions: ["cha"]) {
            let animation = try CharacterAnimation(data: data.data(for: path))
            tracks += animation.tracks.count
            animations += 1
        }
        #expect(models == 237 && animations == 245)
        #expect(tracks == 7246)
    }

    @Test func theFirstFrameOfAnAnimationIsTheBindPose() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let model = try data.loadCharacterModel("P0_000")
        let animation = try data.loadCharacterAnimation("P0_S0_000")
        let bind = model.localTransforms(animation: nil, frame: 0)
        let first = model.localTransforms(animation: animation, frame: 0)
        for (index, node) in model.nodes.enumerated() {
            for column in 0..<4 {
                let difference = simd_length(bind[index][column] - first[index][column])
                #expect(difference < 2e-3, "\(node.name) column \(column): \(difference)")
            }
        }
    }

    @Test func aWalkCycleCoversOneCell() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let animation = try data.loadCharacterAnimation("P0_M0_000")
        let root = try #require(animation.tracks.first { $0.bone == "Bip000" && $0.property == .position })
        let end = try #require(root.keys.last?.values)
        let distance = (end[0] * end[0] + end[1] * end[1]).squareRoot()
        // A cell is 3,200 vertex units = 200 skeleton units at 16 to one.
        #expect(abs(distance - 200) < 10, "\(distance)")
        #expect(animation.duration == 20)
    }

    @Test func aStandingSoldierIsAboutThreeThousandUnitsTallAndFacesNorth() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let model = try data.loadCharacterModel("P0_000")
        let objects = try data.loadObjectLibrary(worldSet: "A00")
        let mesh = model.mesh(objects: objects)
        #expect(mesh.vertices.count > 300)
        #expect(mesh.boundsMin.y > -50 && mesh.boundsMin.y < 80, "feet on the ground: \(mesh.boundsMin.y)")
        #expect(mesh.boundsMax.y > 2800 && mesh.boundsMax.y < 3300, "height \(mesh.boundsMax.y) width \(mesh.boundsMax.x - mesh.boundsMin.x) depth \(mesh.boundsMax.z - mesh.boundsMin.z)")
        // The right arm is on the right (+x) of a figure facing +z.
        let globals = model.globalTransforms(animation: nil, frame: 0)
        let arm = try #require(model.nodeIndex(named: "Bip01 R Arm"))
        #expect(-globals[arm].columns.3.y > 0 || -globals[arm].columns.3.x > 0)
        let right = try #require(model.nodeIndex(named: "Bip01 R Bein")), left = try #require(model.nodeIndex(named: "Bip01 L Bein"))
        #expect(-globals[right].columns.3.x > -globals[left].columns.3.x, "right leg to the right of the left leg")
    }

    @Test func onlyWholeCharactersAreListed() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let names = try data.characterModelNames()
        #expect(names.filter { $0.split(separator: "_").count != 2 }.sorted() == ["PC_ArmL_011", "PC_ArmR_011"], "no PC_S0_002 (meshes no world has) or _OLD files; the Norc'Yn's arms are units")
        #expect(names.count == 104)
    }

    @Test func theBannerIsInEveryHumanModelButOnlyShowsOnceBought() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let objects = try data.loadObjectLibrary(worldSet: "A00")
        for name in ["P0_000", "P1_000", "P2_001", "P3_005"] {
            let model = try data.loadCharacterModel(name)
            let without = model.mesh(objects: objects).vertices.count, with = model.mesh(objects: objects, showsBanner: true).vertices.count
            #expect(with > without, "\(name) has a pennant that stays out of the picture until the banner is bought")
        }
    }

    @Test func everyChosenAnimationFitsItsModelAndTheBrokenStandsAreSkipped() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let catalogue = try data.loadCharacterCatalogue()
        for name in try data.characterModelNames() where name.wholeMatch(of: /P[0-3]_\d{3}|PC_\d{3}/) != nil {
            let model = try data.loadCharacterModel(name)
            for category in ["S0", "M0", "F0"] {
                let animation = data.loadCharacterAnimation(for: model, named: name, category: category, in: catalogue)
                #expect(animation != nil, "\(name) \(category)")
                #expect(animation?.fits(model) ?? true)
            }
        }
        // P0_S0_004 and P0_S0_007 move Dummy bones the models lack and twist the body; the soldiers stand as P0_000 does.
        for number in ["004", "007"] {
            let model = try data.loadCharacterModel("P0_\(number)")
            #expect(!(try data.loadCharacterAnimation("P0_S0_\(number)")).fits(model))
            let standing = try #require(data.loadCharacterAnimation(for: model, named: "P0_\(number)", category: "S0", in: catalogue))
            #expect(standing == (try data.loadCharacterAnimation("P0_S0_000")))
        }
    }

    @Test func everyStandardModelsPartsExistInTheWorldLibrary() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let objects = try data.loadObjectLibrary(worldSet: "A00")
        var parts = 0
        for name in try data.characterModelNames() where name.wholeMatch(of: /P[0-5C]_\d{3}/) != nil {
            let model = try data.loadCharacterModel(name)
            for part in model.parts where !part.mesh.isEmpty {
                #expect(objects.contains(part.mesh), "\(name): \(part.mesh)")
                parts += 1
            }
        }
        #expect(parts > 1000)
    }
}

@Suite struct CharacterCatalogueTests {
    private let rules = GameRules(script: """
        SetUnitInfo (0, "Human Soldier (1)", "A.3DI", 0, 3, 5, 0, 255, 255, 0, 0, 0, 10, 0, 18, "#");
        SetUnitInfo (50, "Ray'Ther", "A.3DI", 255, 6, 2, 255, 0, 0, 20, 0, 1, 1, 0, 18, "A");
        SetUnitInfo (52, "Dec'Ther", "A.3DI", 255, 7, 1, 255, 0, 0, 22, 0, 1, 1, 0, 10, "C");
        SetUnitInfo (30, "Barrel", "A_BARAL1.3DI", 252, 0, 1, 255, 0, 0, 0, 12, 2, 0, 0, 20, "#");
        """)
    private let catalogue = CharacterCatalogue(models: ["P0_000", "P0_001", "P1_000", "P1_001", "P2_000", "P2_001", "PC_000", "PC_002"],
                                               animations: ["P0_S0_000", "P0_S0_001", "P0_S0_003", "P0_S0_008", "P0_M0_000", "PC_S0_002", "PC_M0_000"])

    private func unit(type: Int, owner: LevelMap.Owner, weapon: Int = 0) -> GameState.Combatant {
        GameState.Combatant(id: 0, name: "u", typeID: type, owner: owner, position: GridPoint(0, 0), facing: .north, maxActionPoints: 3,
                            actionPoints: 3, hitPoints: 5, maxHitPoints: 5, weaponID: weapon, ammunition: 7, frontArmour: 0, rearArmour: 0,
                            firePoints: 3, equipment: [])
    }

    @Test func aSecondModeHasTheModelTheExecutablesTableGivesIt() {
        // `0x42d840`/`0x42d7d0`, read for every weapon: 40 -> 7, 41 -> 6, 42 -> 8 ... (the Flame Thrower's mode B held no model of its own: the user's screenshot showed a white polygon).
        let all = CharacterCatalogue(models: (0...16).map { String(format: "P0_%03d", $0) }, animations: [])
        for (weapon, model) in [(40, "P0_007"), (41, "P0_006"), (42, "P0_008"), (43, "P0_009"), (44, "P0_011"), (45, "P0_010"), (46, "P0_013"), (47, "P0_014"), (30, "P0_002"), (31, "P0_001"), (32, "P0_016"), (7, "P0_007")] {
            #expect(all.modelName(for: unit(type: 0, owner: .human(player: 1), weapon: weapon), rules: rules) == model, "weapon \(weapon)")
        }
    }

    @Test func humansUseTheirPlayersModelForTheirWeapon() {
        #expect(catalogue.modelName(for: unit(type: 0, owner: .human(player: 1), weapon: 1), rules: rules) == "P0_001")
        #expect(catalogue.modelName(for: unit(type: 0, owner: .human(player: 3), weapon: 1), rules: rules) == "P2_001")
        #expect(catalogue.modelName(for: unit(type: 0, owner: .human(player: 3), weapon: 9), rules: rules) == "P2_000", "no such weapon model: the plain one")
    }

    @Test func anAlienTakenOverByTheSquadKeepsItsOwnModel() {
        // The model is the type's (`0x42d070`): an alien (type 52) the Enhanced Laser Gun's second mode takes over is no soldier; it was a white box with the soldiers' table.
        let alien = catalogue.modelName(for: unit(type: 52, owner: .computer, weapon: 1), rules: rules)
        #expect(alien == "PC_002")
        #expect(catalogue.modelName(for: unit(type: 52, owner: .human(player: 1), weapon: 1), rules: rules) == alien)
    }

    @Test func sergeantBrattIsTheSilverSoldier() {
        #expect(catalogue.modelName(for: unit(type: GameState.heroTypeID, owner: .human(player: 1), weapon: 1), rules: rules) == "P1_001")
        #expect(catalogue.modelName(for: unit(type: GameState.heroTypeID, owner: .human(player: 1), weapon: 9), rules: rules) == "P1_000")
        #expect(catalogue.modelName(for: unit(type: 0, owner: .human(player: 1), weapon: 1), rules: rules) == "P0_001", "the other soldiers stay red")
    }

    /// A family with no walking or fighting animation of its own uses the soldiers' `P0_M0_000` / `P0_F0_000` (the name routines `0x42da46` and `0x42e220` fall through to them for type 21): Dr. Reich's figure walked as a still model.
    @Test func aModelWithoutWalkOrFightAnimationsUsesTheSoldiersDefaults() {
        let catalogue = CharacterCatalogue(models: ["P0_000", "P5_000"], animations: ["P0_M0_000", "P0_F0_000", "P0_S0_000", "P5_S0_000"])
        #expect(catalogue.animationNames(model: "P5_000", category: "M0") == ["P0_M0_000"])
        #expect(catalogue.animationNames(model: "P5_000", category: "F0") == ["P0_F0_000"])
        #expect(catalogue.animationNames(model: "P5_000", category: "S0").first == "P5_S0_000", "his own standing animation stays")
        #expect(catalogue.animationNames(model: "P0_000", category: "M0").first == "P0_M0_000")
    }

    /// `0x42d070`: some unit types have a model of their own whoever owns them: Dr. Reich (21) `P5_000`, Cpt. Rutherford `P4_000`, the ComBot `P0_020`, the Scout `PS_031`, Major Rutherford a `PR_` model by his weapon.
    @Test func someTypesHaveTheirOwnModel() {
        let own = CharacterCatalogue(models: ["P0_000", "P0_020", "P4_000", "P5_000", "PS_024", "PS_031", "PR_002"], animations: [])
        #expect(own.modelName(for: unit(type: 21, owner: .human(player: 1), weapon: 0), rules: rules) == "P5_000", "Dr. Reich has his own textures")
        #expect(own.modelName(for: unit(type: 22, owner: .human(player: 1)), rules: rules) == "P4_000")
        #expect(own.modelName(for: unit(type: 20, owner: .computer), rules: rules) == "P0_020")
        #expect(own.modelName(for: unit(type: 25, owner: .human(player: 1)), rules: rules) == "PS_031")
        #expect(own.modelName(for: unit(type: 26, owner: .human(player: 1), weapon: 30), rules: rules) == "PR_002", "weapon 30 is the table's PR_002")
        #expect(own.modelName(for: unit(type: 0, owner: .human(player: 1)), rules: rules) == "P0_000", "the soldiers are as before")
        #expect(own.scriptedModelName(forType: 21, rules: rules) == "P5_000", "loaded in advance for the unit the script inserts")
    }

    @Test func aliensUseTheirKeyLetter() {
        #expect(catalogue.modelName(for: unit(type: 50, owner: .computer), rules: rules) == "PC_000")
        #expect(catalogue.modelName(for: unit(type: 52, owner: .computer), rules: rules) == "PC_002", "C is the third letter")
        #expect(catalogue.modelName(for: unit(type: 30, owner: .equipment), rules: rules) == nil, "barrels are objects")
    }

    @Test func animationsFollowTheFamilyAndFallBack() {
        #expect(catalogue.animationName(model: "P0_001", category: "S0") == "P0_S0_000", "the executable's namer `0x42ddf0` gives weapon 1 the 000 stand, never the file `P0_S0_001`")
        #expect(catalogue.animationName(model: "P2_003", category: "S0") == "P0_S0_003", "every human player shares the P0 animations")
        #expect(catalogue.animationName(model: "P0_013", category: "S0") == "P0_S0_008", "13 stands as 8")
        #expect(CharacterCatalogue(models: ["P0_020"], animations: ["P0_S0_000", "P0_S0_020"]).animationName(model: "P0_020", category: "S0") == "P0_S0_020", "the ComBot stands in its own pose")
        #expect(CharacterCatalogue(models: ["P4_000"], animations: ["P4_S1_000"]).animationName(model: "P4_000", category: "S0") == "P4_S1_000", "Cpt. Rutherford has no S0 file")
        #expect(catalogue.animationName(model: "P0_001", category: "M0") == "P0_M0_000", "falls back to 000")
        #expect(catalogue.animationName(model: "PC_002", category: "S0") == "PC_S0_002")
        #expect(catalogue.animationName(model: "PC_002", category: "F0") == nil)
    }

    @Test func aFigureThatFliesUpLeansItsHeadBack() {
        let climbing = CharacterModel.placement(x: 0, z: 0, yaw: 0, pitch: 0.1)
        let head = climbing * SIMD4<Float>(0, 1, 0, 1)
        #expect(head.z < -0.09 && head.y < 1, "facing north, the head goes back")
    }

    /// The engine's matrix turns the figure about the vertical first and then about the world's x axis (`rendering.md`): a figure that faces east keeps its nose on that axis and banks sideways by the pitch.
    @Test func theJetPacksPitchIsAboutTheWorldsXAxisAfterTheYaw() {
        let east = CharacterModel.placement(x: 0, z: 0, yaw: .pi / 2, pitch: 0.1)
        let nose = east * SIMD4<Float>(0, 0, 1, 1), head = east * SIMD4<Float>(0, 1, 0, 1)
        #expect(abs(nose.x - 1) < 1e-5 && abs(nose.y) < 1e-5 && abs(nose.z) < 1e-5, "facing east, the nose stays on the axis of the turn")
        #expect(abs(head.x) < 1e-5 && abs(head.y - cos(0.1)) < 1e-5 && abs(head.z + sin(0.1)) < 1e-5, "the head leans sideways, to the south")
        let north = CharacterModel.placement(x: 0, z: 0, yaw: 0, pitch: 0.1) * SIMD4<Float>(0, 0, 1, 1)
        #expect(north.y > 0.09, "facing north, the nose goes up")
    }
}

@Suite struct AlienModelTests {
    /// `0x42d070`'s table: the model is chosen by the unit type's number, not by its key letter.
    @Test func theAliensModelsAreTheExecutablesNotTheKeyLetters() {
        #expect(CharacterCatalogue.alienModel(forType: 50) == "PC_000")
        #expect(CharacterCatalogue.alienModel(forType: 60) == "PC_010")
        #expect(CharacterCatalogue.alienModel(forType: 61) == "PC_011" && CharacterCatalogue.alienModel(forType: 62) == "PC_ArmL_011" && CharacterCatalogue.alienModel(forType: 63) == "PC_ArmR_011")
        #expect(CharacterCatalogue.alienModel(forType: 61) == "PC_011", "Norc'Yn")
        #expect(CharacterCatalogue.alienModel(forType: 64) == "PC_012", "Ray'Coo, the jumping one")
        #expect(CharacterCatalogue.alienModel(forType: 65) == "PC_020")
        #expect(CharacterCatalogue.alienModel(forType: 68) == "PC_023")
        #expect(CharacterCatalogue.alienModel(forType: 30) == nil)
    }
}
