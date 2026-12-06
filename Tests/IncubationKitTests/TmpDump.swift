import Testing
import Foundation
@testable import IncubationKit
@Suite struct TmpDump {
    @Test func dump() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var out = ""
        for w in ["A00","B00","C00","D00","E00","F00","X00"] {
            guard let objects = try? data.loadObjectLibrary(worldSet: w) else { continue }
            for name in objects.names where name.hasPrefix("L0") || name.hasPrefix("L1") {
                if let p = try? objects.prototype(named: name), let part = p.part {
                    out += "\(w) \(name) part first \(part.firstVertex) offset \(part.offset) verts \(p.vertices.count) closed \(p.closedVertices != nil)\n"
                }
            }
        }
        try out.write(toFile: "/tmp/dump/parts.txt", atomically: true, encoding: .utf8)
    }
}
