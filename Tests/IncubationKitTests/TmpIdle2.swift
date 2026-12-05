import Foundation
import Testing
@testable import IncubationKit

@Suite struct TmpIdle2 {
    @Test func dump() throws {
        let data = try GameData(root: URL(fileURLWithPath: NSHomeDirectory() + "/Games/incubation-original/app"))
        let cat = try data.loadCharacterCatalogue()
        let rules = try data.loadRules()
        var out = ""
        let map = try data.loadLevelMap("Missions/_C_100.lev")
        let state = GameState(map: map, rules: rules, squad: nil, loadouts: nil, names: nil, skills: nil, skillPoints: nil, script: nil)
        func describe(_ label: String, _ name: String) throws {
            let model = try data.loadCharacterModel(name)
            for n in cat.animationNames(model: name, category: "S0", exact: false) {
                if let a = try? data.loadCharacterAnimation(n), a.fits(model) { out += "\(label): model \(name) animation \(n) duration \(a.duration)\n"; return }
            }
            out += "\(label): model \(name) no S0\n"
        }
        for u in state.units where u.isAlive { if let name = cat.modelName(for: u, rules: rules) { try describe("unit \(u.id) type \(u.typeID) owner \(u.owner) at \(String(describing: u.position))", name) } }
        for name in ["P1_000", "P0_000", "P0_001", "P0_002", "P0_003"] { try? describe("soldier", name) }
        try out.write(toFile: "/private/tmp/claude-501/-Users-maikschulz-projects-apm/4da091bf-0ca1-4573-aea4-142b29c86eac/scratchpad/idle2.txt", atomically: true, encoding: .utf8)
    }
}
