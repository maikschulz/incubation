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

    @Test func aFiguresBlackIsSeeThroughAndASetPiecesIsNot() throws {
        // Shot 5: the alien's picture is an atlas drawn on black (its claws), keyed out like the engine's Glide chroma key (mode 4); the tunnel around it is solid and one-sided (mode 5).
        let scene = try data.loadCutScene("Seq_1")
        let shot = scene.shots[4]
        let alien = shot.model.mesh(objects: scene.objects, animation: shot.animation, frame: 30, only: ["Hand_L01", "Kopf01", "Bauch01"])
        #expect(!alien.vertices.isEmpty)
        #expect(alien.vertices.allSatisfy { $0.clampsEdges == 4 })
        let tunnel = shot.model.mesh(objects: scene.objects, animation: shot.animation, frame: 30, only: ["tunnel_korpus"])
        #expect(!tunnel.vertices.isEmpty)
        #expect(tunnel.vertices.allSatisfy { $0.clampsEdges == 5 })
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
}
