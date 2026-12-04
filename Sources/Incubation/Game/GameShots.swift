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
        case "loading": painter.loading(on: canvas, progress: 0.6)
        case "prepare": painter.prepare(on: canvas, mission: "_C_100")
        case "end": painter.missionEnd(on: canvas, won: !name.hasSuffix("lost"))
        case "battle":
            let parts = name.split(separator: ":").map(String.init)
            let mission = parts.count > 1 ? parts[1] : "_C_100"
            let renderer = try PaletteRenderer()
            let scene = try SceneRenderer(device: renderer.device, colorFormat: PaletteRenderer.pixelFormat)
            let screen = try BattleScreen(mapPath: "Missions/\(mission).lev", assets: assets, renderer: scene)
            // Deploy the squad and start, as a player would.
            for spot in screen.session.state.deploymentCells { screen.session.click(cell: spot) }
            screen.session.confirm()
            screen.draw(on: canvas, now: 0)
        default: throw UsageError(description: "unknown screen \(name): title, menu, briefing:<mission>[:short|tips], battle:<mission>")
        }
        try Snapshot.writePNG(bgra: canvas.pixels, width: Canvas.width, height: Canvas.height, to: URL(fileURLWithPath: output))
        print("\(name) -> \(output)")
    }
}
