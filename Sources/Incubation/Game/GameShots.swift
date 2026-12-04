import Foundation
import IncubationKit

/// Headless pictures of the game's screens (`--screen`), for checking them without a window.
@MainActor
enum GameShots {
    static func write(screen name: String, to output: String, data: GameData) throws {
        let assets = GameAssets(data: data), painter = ScreenPainter(assets: assets), canvas = Canvas()
        switch name.split(separator: ":").first.map(String.init) ?? name {
        case "title": painter.title(on: canvas)
        case "menu": painter.mainMenu(on: canvas)
        default: throw UsageError(description: "unknown screen \(name): title, menu")
        }
        try Snapshot.writePNG(bgra: canvas.pixels, width: Canvas.width, height: Canvas.height, to: URL(fileURLWithPath: output))
        print("\(name) -> \(output)")
    }
}
