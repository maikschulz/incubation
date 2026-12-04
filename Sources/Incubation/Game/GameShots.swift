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
        case "control":
            let mission = name.split(separator: ":").dropFirst().first.map(String.init) ?? "_C_100"
            let map = try data.loadLevelMap("Missions/\(mission).lev")
            painter.missionControl(on: canvas, mission: mission, placeFields: map.deploymentCells.count, squad: min(map.deploymentCells.count, 4), equipmentPoints: 0)
        case "upgrade":
            let mission = name.split(separator: ":").dropFirst().first.map(String.init) ?? "_C_100"
            let rules = try data.loadRules()
            let map = try data.loadLevelMap("Missions/\(mission).lev")
            let screen = UpgradeScreen(roster: Roster(squad: GameState.defaultSquad(for: map, rules: rules)), rules: rules, assets: assets)
            // upgrade:<mission>:equipment shows the equipment list
            if name.hasSuffix("equipment") { _ = screen.click(x: 240, y: 416) }
            screen.draw(on: canvas, now: 0.2, painter: painter)
        case "campaign": CampaignScreen(assets: assets).draw(on: canvas, now: 0)
        case "arena": ArenaScreen(assets: assets).draw(on: canvas, now: 0)
        case "leveloptions":
            let map = name.split(separator: ":").dropFirst().first.map(String.init) ?? "_O_002"
            LevelOptionsScreen(assets: assets, options: InstantAction(map: map)).draw(on: canvas, now: 0)
        case "credits": CreditsScreen(assets: assets, now: 0).draw(on: canvas, now: 6)
        case "slideshow": SlideShowScreen(assets: assets).draw(on: canvas, now: 0)
        case "map":
            let mission = name.split(separator: ":").dropFirst().first.map(String.init) ?? "_C_101"
            MapScreen(assets: assets, map: try data.loadLevelMap("Missions/\(mission).lev")).draw(on: canvas, now: 0)
        case "recruit":
            let rules = try data.loadRules()
            RecruitScreen(assets: assets, roster: Roster.campaignStart(rules: rules, names: ["Bratt", "West", "Maxon"], places: 3), rules: rules, places: 4).draw(on: canvas, now: 0)
        case "itemlist":
            ItemListScreen(assets: assets, rules: try data.loadRules(), points: 150).draw(on: canvas, now: 0.3)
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
        case "seq":
            // seq:<folder>:<shot>:<frame>, e.g. seq:Seq_1:1:0
            let parts = name.split(separator: ":").map(String.init)
            let scene = try data.loadCutScene(parts.count > 1 ? parts[1] : "Seq_1")
            let shotNumber = parts.count > 2 ? Int(parts[2]) ?? 1 : 1
            let frame = parts.count > 3 ? Float(parts[3]) ?? 0 : 0
            let renderer = try PaletteRenderer()
            let player = SequencePlayer(scene: scene, renderer: try SceneRenderer(device: renderer.device, colorFormat: PaletteRenderer.pixelFormat))
            guard scene.shots.indices.contains(shotNumber - 1),
                  let bytes = player.render(shot: scene.shots[shotNumber - 1], frame: frame, width: Canvas.width, height: Canvas.height)
            else { throw UsageError(description: "nothing to draw in \(name)") }
            canvas.draw(bgra: bytes, width: Canvas.width, height: Canvas.height, x: 0, y: 0)
        default: throw UsageError(description: "unknown screen \(name): title, menu, briefing:<mission>[:short|tips], battle:<mission>")
        }
        try Snapshot.writePNG(bgra: canvas.pixels, width: Canvas.width, height: Canvas.height, to: URL(fileURLWithPath: output))
        print("\(name) -> \(output)")
    }
}
