import Foundation
import Testing
@testable import IncubationKit

private let rules = GameRules(script: """
    SetCtrlMapInfo (0, 0, 0, 0, "Undefined");
    SetCtrlMapInfo (1, 1, 0, 0, "Free Place");
    SetWeaponInfo (20, "Claws", 1,1, 100,2, 0, 0,0,0,0, 1, 0, 0, 255, 255,0, 0, 0);
    SetUnitInfo (0, "Short", "A.3DI", 255, 6, 2, 255, 0, 0, 20, 0, 1, 1, 0, 10, "A");
    SetUnitInfo (1, "Normal", "A.3DI", 255, 6, 2, 255, 0, 0, 20, 0, 1, 1, 0, 18, "A");
    SetUnitInfo (2, "Tall", "A.3DI", 255, 6, 2, 255, 0, 0, 20, 0, 1, 1, 0, 24, "A");
    SetUnitInfo (3, "Taller", "A.3DI", 255, 6, 2, 255, 0, 0, 20, 0, 1, 1, 0, 30, "A");
    """)

private struct RayCase: Decodable {
    let heights: [Int]
    let units: [[Int]]
    let a: [Int], b: [Int]
    let z1: Int, z2: Int
    let single: Bool
    let cover: Int
}

@Suite struct LineOfSightTests {
    /// 400 random scenes run through the executable's own `0x46c460` in an emulator (`tools/reverse/ray_emulator.py`): its cover (0, 254 or 255) for two ends, the heights and the units in between.
    @Test func theRayAgreesWithTheExecutablesOnRandomScenes() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("rayCases.json")
        let cases = try JSONDecoder().decode([RayCase].self, from: Data(contentsOf: url))
        var wrong: [String] = []
        for (number, scene) in cases.enumerated() {
            let units = scene.units.enumerated().map { index, unit in
                LevelMap.Unit(name: "U\(index)", index: index, typeID: unit[2], owner: .computer, x: unit[0], y: unit[1], movementPoints: 6, hitPoints: 2, firePoints: 255,
                              frontArmour: 0, rearArmour: 0, weapon: 20, ammunition: 255, skills: Skills(), equipment: [], record: [])
            }
            let cells = (0..<256).map { _ in LevelMap.Cell(terrainClass: 0, unitIndex: nil, objectWord: 0, actionPoints: 0) }
            let level = LevelMap(id: "_T_001", levelName: "Level01a", worldSet: "A00", width: 16, height: 16, cells: cells, units: units, objectHeights: scene.heights)
            let game = GameState(map: level, rules: rules, squad: nil, loadouts: nil, names: nil, skills: nil, skillPoints: nil, script: nil)
            let cover = game.lineCover(from: GridPoint(scene.a[0], scene.a[1]), z1: scene.z1, to: GridPoint(scene.b[0], scene.b[1]), z2: scene.z2, single: scene.single)
            if cover != scene.cover { wrong.append("#\(number) \(scene.a)->\(scene.b) single \(scene.single): \(cover), executable \(scene.cover)") }
        }
        #expect(wrong.isEmpty, "\(wrong.count) of \(cases.count) differ: \(wrong.prefix(5))")
    }
}
