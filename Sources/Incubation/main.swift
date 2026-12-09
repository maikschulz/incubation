import AppKit
import Foundation
import IncubationKit

func fail(_ error: Error) -> Never {
    FileHandle.standardError.write(Data("incubation: \(error)\n".utf8))
    exit(2)
}

do {
    let options = try Options.parse(CommandLine.arguments, environment: ProcessInfo.processInfo.environment)
    // Started like an app (no folder named): the remembered folder, the default, or a panel; the headless modes only ever use the folder they were given.
    let startsAsApp: Bool
    switch options.mode {
    case .game, .viewer: startsAsApp = !options.dataRootGiven
    default: startsAsApp = false
    }
    let data = startsAsApp ? MainActor.assumeIsolated { GameFolder.open(default: options.dataRoot) } : try GameData(root: options.dataRoot)

    switch options.mode {
    case .snapshot(let image, let output):
        try Snapshot.write(imageAt: image, to: output, data: data)
    case .units(let map):
        print(try data.loadLevelMap(map).unitReport(rules: try data.loadRules()))
    case .script(let map):
        let script = try data.loadMissionScript(forMap: map)
        print(script.outline())
        for line in script.unparsed { FileHandle.standardError.write(Data("unparsed: \(line)\n".utf8)) }
        if !script.unparsed.isEmpty { exit(1) }
    case .battlefield(let map, let output):
        try Snapshot.writeBattlefield(map: map, to: output, data: data)
    case .screen(let name, let output):
        try MainActor.assumeIsolated { try GameShots.write(screen: name, to: output, data: data) }
    case .character(let model, let animation, let frame, let output):
        try Snapshot.writeCharacter(model: model, animation: animation == "-" ? nil : animation, frame: frame, to: output, data: data)
    case .play(let map, let output):
        try Snapshot.writePlay(map: map, to: output, data: data)
    case .checkAudio:
        exit(try AudioCheck.run(data: data) ? 0 : 1)
    case .gameScript(let script):
        try MainActor.assumeIsolated {
            let flow = try GameFlow(data: data, sound: false)
            flow.onQuit = {}
            for step in script.split(separator: ";").map({ $0.trimmingCharacters(in: .whitespaces) }) { flow.run(step: step); flow.tick() }
        }
    case .game:
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = GameAppDelegate(data: data)
        app.delegate = delegate
        app.run()
    case .viewer:
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = AppDelegate(data: data)
        app.delegate = delegate
        app.run()
    }
} catch {
    fail(error)
}
