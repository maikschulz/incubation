import AppKit
import IncubationKit

/// Where the app finds the user's own copy of the game when it is started the way an app is (from Finder: no `--data`, no environment). The order is the folder remembered from an earlier choice, then the default
/// (`GameData.defaultRoot`), then a panel asking for it. A folder is accepted when `GameData` accepts it, or its `app` folder does (the layout `innoextract` makes: `incubation-original/app`).
@MainActor
enum GameFolder {
    private static let key = "GameFolder"

    private static var remembered: URL? { UserDefaults.standard.string(forKey: key).map { URL(fileURLWithPath: $0, isDirectory: true) } }

    private static func accept(_ folder: URL) -> GameData? {
        (try? GameData(root: folder)) ?? (try? GameData(root: folder.appendingPathComponent("app", isDirectory: true)))
    }

    /// The game data to start with; asks (until a folder fits or the panel is cancelled, which ends the program quietly) when neither the remembered folder nor the default holds the game.
    static func open(default fallback: URL) -> GameData {
        for folder in [remembered, fallback].compactMap({ $0 }) {
            if let data = accept(folder) { return data }
        }
        NSApplication.shared.setActivationPolicy(.regular)
        NSApp.activate()
        var message = "Incubation needs your own copy of Battle Isle: Incubation. Choose the folder that holds Incubation.exe and Missions (the GOG installer unpacked with innoextract; the README tells how)."
        while let folder = ask(message: message) {
            if let data = accept(folder) {
                UserDefaults.standard.set(data.root.path, forKey: key)
                return data
            }
            message = "That folder does not hold the game (DATA/Version.gcl is missing). Choose the folder with Incubation.exe in it."
        }
        exit(0)
    }

    /// The Settings window's "Choose...": asks for a folder and, when it holds the game, remembers it for the next start and returns it.
    static func choose() -> URL? {
        guard let folder = ask(message: "Choose the folder that holds Incubation.exe and Missions."), let data = accept(folder) else { return nil }
        UserDefaults.standard.set(data.root.path, forKey: key)
        return data.root
    }

    /// The folder the next start will use: the remembered one, else the default.
    static func next(default fallback: URL) -> URL { remembered ?? fallback }

    private static func ask(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Choose the game folder"
        panel.message = message
        panel.prompt = "Choose"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = GameData.defaultRoot.deletingLastPathComponent()
        return panel.runModal() == .OK ? panel.url : nil
    }
}
