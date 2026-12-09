import Foundation
import IncubationKit

struct UsageError: Error, CustomStringConvertible {
    let description: String
}

struct Options {
    enum Mode: Equatable {
        /// Open the asset viewer window.
        case viewer
        /// Play the game: the title, the menu, the briefings and the battles.
        case game
        /// Play the game from a script of steps (`click x,y; key e; tick 5; shot out.png`) without a window, for checking the flow.
        case gameScript(String)
        /// Render one bitmap off-screen to a PNG, 1:1. Used to verify the renderer without a display.
        case snapshot(image: String, output: String)
        /// Decode every shipped sound and music file and report problems.
        case checkAudio
        /// Print the units of one mission map as a table.
        case units(map: String)
        /// Print the script of one mission map as an outline.
        case script(map: String)
        /// Render the schematic 3D battlefield of one mission map to a PNG.
        case battlefield(map: String, output: String)
        /// Render one of the game's screens (`title`, `menu`, `briefing:<mission>`, ...) to a PNG.
        case screen(name: String, output: String)
        /// Deploy the default squad on a mission, start it, move the first soldier as far as it can go, and
        /// render the result to a PNG. Also checks that clicking any cell on screen picks that cell.
        case play(map: String, output: String)
        /// Render a character model (`P0_000`) in an animation (`P0_M0_000`, or `-` for the bind pose) at a
        /// frame to a PNG, textured from the world set (default A00).
        case character(model: String, animation: String, frame: Float, output: String)
    }

    var dataRoot: URL
    /// The folder was named (`--data` or `INCUBATION_DATA`), so it is the only one tried; otherwise the app may use the remembered one or ask.
    var dataRootGiven = false
    var mode: Mode

    static let usage = """
    usage: incubation [--data <game folder>] [--game | --viewer] [--screen <name> <out.png>] [--snapshot <image> <out.png> | --check-audio | --units <map.lev> | --script <map.lev> | --battlefield <map.lev> <out.png> | --play <map.lev> <out.png> | --character <model> <animation|-> <frame> <out.png>]

    The game folder defaults to $INCUBATION_DATA, then \(GameData.defaultRoot.path).
    """

    static func parse(_ arguments: [String], environment: [String: String]) throws -> Options {
        var dataRoot: URL?
        var mode = Mode.game
        var remaining = arguments.dropFirst()

        func next(_ flag: String) throws -> String {
            guard let value = remaining.popFirst() else { throw UsageError(description: "\(flag) needs a value\n\n\(usage)") }
            return value
        }

        while let argument = remaining.popFirst() {
            switch argument {
            case "--data": dataRoot = URL(fileURLWithPath: try next(argument), isDirectory: true)
            case "--snapshot": mode = .snapshot(image: try next(argument), output: try next(argument))
            case "--check-audio": mode = .checkAudio
            case "--units": mode = .units(map: try next(argument))
            case "--script": mode = .script(map: try next(argument))
            case "--character":
                let model = try next(argument), animation = try next(argument), frame = Float(try next(argument)) ?? 0
                mode = .character(model: model, animation: animation, frame: frame, output: try next(argument))
            case "--play": mode = .play(map: try next(argument), output: try next(argument))
            case "--battlefield": mode = .battlefield(map: try next(argument), output: try next(argument))
            case "--screen": mode = .screen(name: try next(argument), output: try next(argument))
            case "--viewer": mode = .viewer
            case "--game": mode = .game
            case "--game-script": mode = .gameScript(try next(argument))
            case _ where argument.hasPrefix("-psn_"): break   // the process serial number older systems add when Finder starts an app
            case "-h", "--help": throw UsageError(description: usage)
            default: throw UsageError(description: "unknown argument \(argument)\n\n\(usage)")
            }
        }

        let given = dataRoot ?? environment["INCUBATION_DATA"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        return Options(dataRoot: given ?? GameData.defaultRoot, dataRootGiven: given != nil, mode: mode)
    }
}
