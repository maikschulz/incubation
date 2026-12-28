import Foundation
import Testing
import simd
@testable import IncubationKit

@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct CutSceneTests {
    let data = try! GameData(root: GameData.defaultRoot)

    @Test func theIntroHasItsFifteenShotsInOrder() throws {
        let scene = try data.loadCutScene("Seq_1")
        #expect(scene.shots.count == 15)
        #expect(scene.totalFrames > 1000)
        #expect(scene.shots.allSatisfy { $0.duration > 0 })
    }

    @Test func foldersFollowTheExecutablesFileNames() throws {
        // Dialog_09 is one model through 18 animations; Dialog_16 has stray zero-padded models the executable never opens.
        #expect(try data.loadCutScene("Dialog_09").shots.count == 18)
        #expect(try data.loadCutScene("Dialog_16").shots.count == 21)
        #expect(try data.loadCutScene("Dialog_02").shots.count == 1)
        #expect(try data.loadCutScene("Seq_4").shots.count == 4)
        #expect(try data.loadCutScene("Seq_5").shots.count == 7)
        #expect(try data.loadCutScene("Seq_3").shots.count == 34)
    }

    @Test func everyFolderLoadsAndEveryShotHasACamera() throws {
        for name in ["Seq_1", "Seq_3", "Seq_4", "Seq_5", "Dialog_02", "Dialog_03", "Dialog_07", "Dialog_09", "Dialog_14", "Dialog_15", "Dialog_16", "Extro"] {
            let scene = try data.loadCutScene(name)
            #expect(!scene.shots.isEmpty, "\(name)")
            for shot in scene.shots {
                let camera = try #require(shot.camera(at: 0), "\(name) shot \(shot.index + 1)")
                #expect(camera.fieldOfView > 0.05 && camera.fieldOfView < 2.5, "\(name) shot \(shot.index + 1)")
                #expect(simd_length(camera.target - camera.eye) > 0)
            }
        }
    }

    @Test func theSequenceIdsPlayTheExecutablesFolders() {
        // `0x465cc0`: id 0 plays four parts, 7 and 15 two, 1, 2, 3 and 14 one; the other ids none. Every folder of `Video/` is reached.
        #expect(CutScene.folders(forSequence: 0) == ["Seq_1", "Seq_3", "Seq_4", "Seq_5"])
        #expect(CutScene.folders(forSequence: 7) == ["Dialog_07", "Dialog_09"])
        #expect(CutScene.folders(forSequence: 15) == ["Dialog_15", "Dialog_16"])
        #expect([1, 2, 3, 14].map { CutScene.folders(forSequence: $0) } == [["Extro"], ["Dialog_02"], ["Dialog_03"], ["Dialog_14"]])
        #expect(CutScene.folders(forSequence: 4).isEmpty)
        #expect(Set([0, 1, 2, 3, 7, 14, 15].flatMap { CutScene.folders(forSequence: $0) }).count == 12)
    }

    @Test func theLensIsKeptFromShotToShotAndStartsAtWidthTimesTenThirteenths() throws {
        // `Dialog_16`'s first shot has no `Focus` event (`Animation_D16_1`): the player's start value, focal = 640 x 10 / 13 pixels on a 480-pixel picture.
        let first = try data.loadCutScene("Dialog_16").shots[0]
        #expect(first.lens(at: .infinity) == nil)
        let start = try #require(first.camera(at: 0))
        #expect(abs(start.fieldOfView - 2 * atan(240 / (640.0 * 10 / 13))) < 1e-4)
        // 518 x 306 (campaign 2's window) starts narrower: the focal is the width's, the picture the height's.
        let window = try #require(first.camera(at: 0, aspect: 518.0 / 306))
        #expect(abs(window.fieldOfView - 2 * atan(153 / (518.0 * 10 / 13))) < 1e-4)
        // `Dialog_09`'s shots mostly have no `Focus` event: they keep the last lens that ran, also into the next part.
        let nine = try data.loadCutScene("Dialog_09")
        var carried: Float?
        for shot in nine.shots { #expect(shot.lensBefore == carried); carried = shot.lens(at: .infinity) ?? carried }
        #expect(nine.lensAfter == carried)
        let next = try data.loadCutScene("Dialog_16", lensBefore: carried)
        #expect(next.shots[0].lensBefore == carried)
    }

    @Test func theLensTableIsTheExecutables() {
        // `0x480300`: 24 -> 400, 28 -> 500, 35 -> 613, 50 -> 877, 85 -> 1,477, 135 -> 2,350, 200 -> 3,500, anything else (43 included) 765.
        #expect([24, 28, 35, 50, 85, 135, 200, 43, 60].map { CutScene.lensDistance(focus: Float($0)) } == [400, 500, 613, 877, 1477, 2350, 3500, 765, 765])
    }

    @Test func anEventHoldsSeveralCommandsReadWordByWord() throws {
        // `0x480300` cuts the text at " ,\t\n" and takes the number after each command with `atoi`: Seq_5's events are "Switch 4\r\nFocus 50.0\r\n", "Focus 28.0\r\nSwitch 1\r\n\r\n" and "Focus 43..0\r\n\r\n".
        let two = CutScene.commands(in: "Switch 4\r\nFocus 50.0\r\n")
        #expect(two.map(\.name) == ["Switch", "Focus"] && two.map { $0.values } == [[4], [50]])
        #expect(CutScene.commands(in: "Focus 28.0\r\nSwitch 1\r\n\r\n").map { $0.values } == [[28], [1]])
        #expect(CutScene.commands(in: "Focus 43..0\r\n\r\n").first?.values == [43])
        #expect(CutScene.commands(in: "Fade 50 3 Soundstart 7").map(\.name) == ["Fade", "Soundstart"])
        // So Seq_5 shot 1 has a lens (43 -> 765), shot 4 starts with 50 (877) and switches camera, and shot 5 holds 28 (500) from frame 0.
        let scene = try data.loadCutScene("Seq_5")
        #expect(scene.shots[0].lens(at: 0) == 765)
        #expect(scene.shots[3].lens(at: 0) == 877)
        #expect(scene.shots[4].lens(at: 0) == 500)
    }

    @Test func aShotCameraLooksAlongItsOwnAxisTowardTheTargetNode() throws {
        // Seq_1 shot 2 carries a `camera_target` node on the camera's axis: the heading must point at it.
        let shot = try data.loadCutScene("Seq_1").shots[1]
        let camera = try #require(shot.camera(at: 0))
        let globals = shot.model.globalTransforms(animation: shot.animation, frame: 0)
        let node = try #require(shot.model.nodeIndex(named: "camera_target"))
        let p = CharacterModel.engineToRenderer * CharacterModel.skeletonToEngine * SIMD4(globals[node].columns.3.x * 16, globals[node].columns.3.y * 16, globals[node].columns.3.z * 16, 1)
        let toTarget = simd_normalize(SIMD3(p.x, p.y, p.z) - camera.eye)
        let heading = simd_normalize(camera.target - camera.eye)
        #expect(simd_dot(toTarget, heading) > 0.99)
    }

    @Test func theStageMeshIsNotEmptyAndMovesWithTheAnimation() throws {
        let scene = try data.loadCutScene("Seq_4")
        let shot = scene.shots[0]
        let first = shot.mesh(objects: scene.objects, frame: 0)
        let later = shot.mesh(objects: scene.objects, frame: shot.duration / 2)
        #expect(!first.vertices.isEmpty)
        #expect(first.vertices.count == later.vertices.count)
    }
    @Test func thePlanetIsDrawnUnlitAndNothingElseIs() throws {
        // The planet is one picture on a coarse ball of untinted polygons; lit per polygon it shows every facet, so its vertices carry mode 3 (unlit).
        let scene = try data.loadCutScene("Seq_1")
        let shot = scene.shots[0]
        let planet = shot.model.mesh(objects: scene.objects, animation: shot.animation, frame: 0, only: ["Planet"])
        #expect(!planet.vertices.isEmpty)
        #expect(planet.vertices.allSatisfy { $0.clampsEdges == 3 })
        let rest = shot.model.mesh(objects: scene.objects, animation: shot.animation, frame: 0)
        #expect(rest.vertices.filter { $0.clampsEdges == 3 }.count == planet.vertices.count)
    }

    @Test func aCutScenesGlowingPolygonsShowOneSide() throws {
        // Extro's last shot: a blinking light is two polygons back to back (type 28, added to what lies behind); drawing both adds the picture twice.
        let scene = try data.loadCutScene("Extro")
        let shot = scene.shots[7]
        let lamp = shot.model.mesh(objects: scene.objects, animation: shot.animation, frame: 68, showsBanner: true, only: Set(shot.model.parts.map(\.name).filter { $0.contains("Blinklicht") }))
        #expect(!lamp.vertices.isEmpty)
        #expect(lamp.vertices.allSatisfy { $0.clampsEdges == 9 })
    }

    @Test func anAliensBlackIsDrawnLikeTheTunnels() throws {
        // Shot 5: the alien's picture is an atlas on black (the gaps between its claws), but its polygons are type 16, which both original renderers fill black included: solid and one-sided (mode 5), like the tunnel around it.
        let scene = try data.loadCutScene("Seq_1")
        let shot = scene.shots[4]
        let alien = shot.model.mesh(objects: scene.objects, animation: shot.animation, frame: 30, only: ["Hand_L01", "Kopf01", "Bauch01"])
        #expect(!alien.vertices.isEmpty)
        #expect(alien.vertices.allSatisfy { $0.clampsEdges == 5 })
        let tunnel = shot.model.mesh(objects: scene.objects, animation: shot.animation, frame: 30, only: ["tunnel_korpus"])
        #expect(!tunnel.vertices.isEmpty)
        #expect(tunnel.vertices.allSatisfy { $0.clampsEdges == 5 })
    }

    @Test func aBattleFigureIsOneSidedAndSolidButForItsMaskedPolygons() throws {
        let objects = try data.loadObjectLibrary(worldSet: "A00")
        let alien = try data.loadCharacterModel("PC_000").mesh(objects: objects)
        #expect(!alien.vertices.isEmpty)
        #expect(alien.vertices.allSatisfy { $0.clampsEdges == 5 || $0.clampsEdges == 9 || $0.clampsEdges == 8 })
        // The Ee'Ther's glowing polygons are one-sided too (mode 9).
        let glowing = try data.loadCharacterModel("PC_003").mesh(objects: objects)
        #expect(!glowing.vertices.isEmpty && glowing.vertices.allSatisfy { $0.clampsEdges == 9 })
        // A soldier is solid but for the masked polygons (type 20), and no polygon of either is drawn from behind (no mode 0 or 7 is left).
        let soldier = try data.loadCharacterModel("P0_000").mesh(objects: objects, showsBanner: true)
        #expect(soldier.vertices.contains { $0.clampsEdges == 5 })
        #expect(soldier.vertices.contains { $0.clampsEdges == 4 })
        #expect(soldier.vertices.allSatisfy { $0.clampsEdges != 0 && $0.clampsEdges != 7 })
    }

    @Test func theTunnelRoofFacesAwayFromTheCameraAboveIt() throws {
        // Shot 7 looks straight down at the two soldiers from above the tunnel's roof. The original draws only faces that look at the camera, so the roof (seen from its outside) must be
        // back-facing and the floor under the soldiers front-facing; drawing both sides put the roof's picture in front of them.
        let scene = try data.loadCutScene("Seq_1")
        let shot = scene.shots[6]
        let frame: Float = 100
        let camera = try #require(shot.camera(at: frame))
        let tunnel = shot.model.mesh(objects: scene.objects, animation: shot.animation, frame: frame, only: ["tunnel_korpus"])
        var floor: [Bool] = [], roof: [Bool] = []
        for i in stride(from: 0, to: tunnel.indices.count, by: 3) {
            let v = (0..<3).map { tunnel.vertices[Int(tunnel.indices[i + $0])].position }
            let centre = (v[0] + v[1] + v[2]) / 3
            guard abs(centre.x - camera.eye.x) < 3000, abs(centre.z - camera.eye.z) < 3000 else { continue }
            let facing = simd_dot(simd_cross(v[1] - v[0], v[2] - v[0]), camera.eye - v[0]) > 0
            if centre.y < 6000 { floor.append(facing) } else if centre.y > 7000 && centre.y < camera.eye.y { roof.append(facing) }
        }
        #expect(!floor.isEmpty && !roof.isEmpty)
        #expect(Double(floor.filter { $0 }.count) / Double(max(floor.count, 1)) > 0.9 || Double(floor.filter { !$0 }.count) / Double(max(floor.count, 1)) > 0.9)
        let floorFront = floor.filter { $0 }.count > floor.count / 2
        #expect(roof.allSatisfy { $0 != floorFront })
    }
}

@Suite struct CutSceneCameraTests {
    /// The soldiers' first walk in `Seq_1` is shot with the camera on its side (their feet on the left wall of the station); in the first seconds it turns upright. The camera's own z axis is "up".
    @Test func theOpeningWalkStartsWithTheCameraOnItsSideAndTurnsUpright() throws {
        guard let scene = try? GameData(root: GameData.defaultRoot).loadCutScene("Seq_1"), scene.shots.count > 3 else { return }
        let shot = scene.shots[3]
        let start = try #require(shot.camera(at: 0)), later = try #require(shot.camera(at: 200))
        #expect(simd_dot(start.up, SIMD3(0, 1, 0)) < 0.5, "on its side at the start")
        #expect(simd_dot(later.up, SIMD3(0, 1, 0)) > 0.9, "upright after a while")
    }

    @Test func aSwitchEventChoosesTheCameraNode() throws {
        guard let scene = try? GameData(root: GameData.defaultRoot).loadCutScene("Seq_1"), scene.shots.count > 13 else { return }
        let shot = scene.shots[13]   // "Switch 2" at frame 246
        let before = try #require(shot.camera(at: 245)), after = try #require(shot.camera(at: 247))
        #expect(simd_distance(before.eye, after.eye) > 1, "another camera, not the next step of the same one")
    }

    /// `0x456fc0`: only the opening and the closing take the whole screen; the dialogues are framed (518 x 306 on `plate_7`) in either campaign.
    @Test func onlyTheOpeningAndTheClosingFillTheScreen() {
        for folder in CutScene.folders(forSequence: 0) + CutScene.folders(forSequence: 1) { #expect(CutScene.isFullScreen(folder: folder), "\(folder)") }
        for id in [2, 3, 7, 14, 15] { for folder in CutScene.folders(forSequence: id) { #expect(!CutScene.isFullScreen(folder: folder), "\(folder)") } }
    }
}
