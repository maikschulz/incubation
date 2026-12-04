import Foundation
import Testing
@testable import IncubationKit

@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct TmpDump {
    @Test func dump() throws {
        let data = try GameData(root: GameData.defaultRoot)
        for name in ["buttons", "map", "ui", "uicons"] {
            let lib = try SpriteLibrary(data: try data.data(for: "Libs/\(name).LIB"))
            print("TMP", name, lib.sprites.count, lib.sprites.enumerated().map { "\($0.offset):\($0.element.width)x\($0.element.height)" }.joined(separator: " "))
        }
    }
}
