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
        case "briefing":
            let parts = name.split(separator: ":").map(String.init)
            let page: ScreenPainter.BriefingPage = parts.count > 2 ? (parts[2] == "tips" ? .tips : .short) : .full
            painter.briefing(on: canvas, mission: parts.count > 1 ? parts[1] : "_C_100", page: page)
        default: throw UsageError(description: "unknown screen \(name): title, menu, briefing:<mission>[:short|tips]")
        }
        try Snapshot.writePNG(bgra: canvas.pixels, width: Canvas.width, height: Canvas.height, to: URL(fileURLWithPath: output))
        print("\(name) -> \(output)")
    }
}
