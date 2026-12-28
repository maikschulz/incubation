import Foundation

/// A mission's script (`Missions/<id>.lcl`): the event handlers that run the mission.
///
/// The engine runs one handler per event, chosen by the environment variable `_A_Calltype`:
/// 1 next player, 2 move unit, 3 attack, 4 use, 5 next turn, 6 init map, 100+ dialogue. The file's
/// leading rules (before the first label) are that dispatcher: `>EnvVarCmpNum(_A_Calltype,5); Goto(NextTurn); <`.
///
/// Syntax, on top of `LCLScript`'s statements:
///
///     :NextTurn;                        a section (label ends in ";" or ":")
///     >EnvVarCmpNum (_B,1);             a rule starts with a ">" condition ...
///      &EnvVarLowerNum (_B,11);         ... "&" adds an AND-ed condition, "|" an OR-ed one
///     InsertUnit (255,50,"",2,0,19,29,7);   actions run when the conditions hold
///     # SetActPt (0,1,100);             "#" means "else": what follows runs when the conditions do not hold
///     <                                 "<" ends the rule
///     MoveCamera (1,2,3,4,5);           an action outside any rule always runs
///     [END]                             ends the section
///
/// A rule, its conditions and `<` may share a line. `*` starts a comment (at the start of a line or
/// after a statement). A `#` is not a comment: the executable's rule reader turns the rule's verdict round (`0x43f8a0`: the jump table of `0x43f76d` sends `#` there), and `<` sets it again. Conditions are kept in order with their connector; how they combine (left to
/// right is the natural reading) is for the interpreter to decide.
public struct MissionScript: Sendable, Equatable {
    public struct Command: Sendable, Equatable {
        public let name: String
        public let arguments: [LCLArgument]

        public func number(at index: Int) -> Int? {
            guard arguments.indices.contains(index), case .number(let value) = arguments[index] else { return nil }
            return value
        }

        public func text(at index: Int) -> String? {
            guard arguments.indices.contains(index) else { return nil }
            switch arguments[index] {
            case .text(let value): return value
            case .number(let value): return String(value)
            }
        }

        /// `Name(arg, arg)` with strings quoted.
        public var source: String {
            let list = arguments.map { argument -> String in
                switch argument {
                case .number(let value): String(value)
                case .text(let value): value.contains(where: { !($0.isLetter || $0.isNumber || $0 == "_") }) || value.isEmpty ? "\"\(value)\"" : value
                }
            }
            return "\(name)(\(list.joined(separator: ", ")))"
        }
    }

    public struct Condition: Sendable, Equatable {
        public enum Connector: Sendable, Equatable { case first, and, or }

        public let connector: Connector
        public let command: Command
    }

    public struct Rule: Sendable, Equatable {
        public var conditions: [Condition]
        public var actions: [Command]
        /// The actions after a `#`: they run when the conditions do not hold.
        public var elseActions: [Command] = []
    }

    public enum Item: Sendable, Equatable {
        case rule(Rule)
        /// An action outside any rule: it always runs.
        case command(Command)
    }

    public struct Section: Sendable, Equatable {
        /// "" for the leading dispatcher rules.
        public let name: String
        public var items: [Item]

        public var rules: [Rule] { items.compactMap { if case .rule(let rule) = $0 { rule } else { nil } } }
        public var commands: [Command] { items.compactMap { if case .command(let command) = $0 { command } else { nil } } }
        /// Every action in the section, inside rules or not, in file order.
        public var allActions: [Command] { items.flatMap { item -> [Command] in
            switch item {
            case .rule(let rule): rule.actions + rule.elseActions
            case .command(let command): [command]
            }
        } }
    }

    public private(set) var sections: [Section]
    /// Lines (or line remainders) the parser could not make sense of. Empty for every shipped script.
    public let unparsed: [String]

    public func section(named name: String) -> Section? {
        sections.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Every action in the script, in file order.
    public var allActions: [Command] { sections.flatMap(\.allActions) }
    public var allConditions: [Command] { sections.flatMap(\.rules).flatMap(\.conditions).map(\.command) }

    /// The cells the script opens by name (`OpenDoor`, `OpenFrontDoor`, `OpenTube`, `OpenPlantTube`, `CrushWall` with literal x, y).
    public var openTargets: Set<GridPoint> {
        Set(allActions.compactMap { command in
            guard ["OpenDoor", "OpenFrontDoor", "OpenTube", "OpenPlantTube", "CrushWall"].contains(command.name), let x = command.number(at: 0), let y = command.number(at: 1) else { return nil }
            return GridPoint(x, y)
        })
    }

    /// The centres the script's `Platform (x, y, direction, n)` commands name (literal numbers): the first ones are where the platform models stand at the start.
    public var platformCentres: Set<GridPoint> {
        Set(allActions.compactMap { command in
            guard command.name == "Platform", let x = command.number(at: 0), let y = command.number(at: 1) else { return nil }
            return GridPoint(x, y)
        })
    }

    /// The cells the script's `Elevator (x, y, state, steps)` commands name: the model on each moves.
    public var elevatorCells: Set<GridPoint> {
        Set(allActions.compactMap { command in
            guard command.name == "Elevator", let x = command.number(at: 0), let y = command.number(at: 1) else { return nil }
            return GridPoint(x, y)
        })
    }

    /// The centres the script's `FootBridge (x, y, frames, limit)` commands name: the bridge models that stand on them fall when the bridge collapses (`0x414a70`).
    public var footBridgeCentres: Set<GridPoint> {
        Set(allActions.compactMap { command in
            guard command.name == "FootBridge", let x = command.number(at: 0), let y = command.number(at: 1) else { return nil }
            return GridPoint(x, y)
        })
    }

    /// The models `FootBridge2 (code, frames, turn)` drops (`LevelMap.footBridge2Prop`).
    public func footBridge2Props(in map: LevelMap) -> [LevelMap.Prop] {
        var found: [LevelMap.Prop] = []
        for command in allActions where command.name == "FootBridge2" {
            if let code = command.number(at: 0), let prop = map.footBridge2Prop(code: code), !found.contains(prop) { found.append(prop) }
        }
        return found
    }

    /// The cells the script's `CrushWall` commands name, in the order they are written.
    public var crushWallCells: [GridPoint] {
        allActions.compactMap { command in
            guard command.name == "CrushWall", let x = command.number(at: 0), let y = command.number(at: 1) else { return nil }
            return GridPoint(x, y)
        }
    }

    /// The unit types the script puts on the map (`InsertUnit`, `InsertUnitWithGroup`, `GroundUnit`, `RoofUnit`, `Spores`...): the picture needs their models before the first one comes.
    public var createdUnitTypes: Set<Int> {
        Set(allActions.compactMap { command in
            switch command.name {
            case "InsertUnit", "InsertUnitWithGroup": command.number(at: 1)
            case "GroundUnit": command.number(at: 4)   // (x1, y1, x2, y2, type)
            case "RoofUnit": command.number(at: 3)   // 0x442030 (x, y, height, type)
            case "Spores": command.number(at: 2)
            default: nil
            }
        })
    }

    /// The mission that follows, from `EnterNameOfNextMap ("_C_118");` in `:InitMap;`.
    public var nextMission: String? {
        allActions.first { $0.name == "EnterNameOfNextMap" }?.text(at: 0)
    }

    /// The music, from `CDTrackProgram ("6.5.3");`: CD track numbers separated by dots.
    public var musicProgram: [Int] {
        guard let text = allActions.first(where: { $0.name == "CDTrackProgram" })?.text(at: 0) else { return [] }
        return text.split(separator: ".").compactMap { Int($0) }
    }

    public init(text: String) {
        var sections: [Section] = [Section(name: "", items: [])]
        var openRule: Rule?
        var inElse = false
        var unparsed: [String] = []

        func closeRule() {
            if let rule = openRule { sections[sections.count - 1].items.append(.rule(rule)) }
            openRule = nil
            inElse = false
        }

        for rawLine in text.split(whereSeparator: \.isNewline) {
            // Files begin with a \u{01} byte before "[LCL]"; skip control characters along with blanks.
            var rest = rawLine.drop { $0 == " " || $0 == "\t" || ($0.asciiValue ?? 0xFF) < 0x20 }
            // "*" starts a comment.
            if rest.isEmpty || rest.first == "*" { continue }
            if rest.hasPrefix("[") {
                let tag = rest.prefix { $0 != "]" }.dropFirst().lowercased()
                if tag == "end" { closeRule() }
                continue  // "[LCL]" and "[END]"
            }

            while true {
                rest = rest.drop { $0 == " " || $0 == "\t" || $0 == ";" }
                guard let first = rest.first, first != "*" else { break }

                if first == "<" {
                    closeRule()
                    rest = rest.dropFirst()
                } else if first == "#" {
                    // Outside a rule the verdict is "yes", so this switches off what follows until a new rule or "<".
                    if openRule == nil { openRule = Rule(conditions: [], actions: []) }
                    inElse.toggle()
                    rest = rest.dropFirst()
                } else if first == ":" {
                    let label = rest.dropFirst().prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                    closeRule()
                    sections.append(Section(name: String(label), items: []))
                    rest = rest.dropFirst(1 + label.count)
                    if rest.first == ";" || rest.first == ":" { rest = rest.dropFirst() }
                } else {
                    let connector: Condition.Connector? = switch first {
                    case ">": .first
                    case "&": .and
                    case "|": .or
                    default: nil
                    }
                    var body = connector == nil ? rest : rest.dropFirst().drop { $0 == " " || $0 == "\t" }
                    let name = body.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                    body = body.dropFirst(name.count).drop { $0 == " " || $0 == "\t" }
                    guard !name.isEmpty, body.first == "(", let (arguments, remainder) = LCLScript.parseArguments(body.dropFirst()) else {
                        unparsed.append(String(rest))
                        break
                    }
                    let command = Command(name: String(name), arguments: arguments)
                    if let connector {
                        if connector == .first { closeRule() }
                        var rule = openRule ?? Rule(conditions: [], actions: [])
                        rule.conditions.append(Condition(connector: connector, command: command))
                        openRule = rule
                    } else if openRule != nil {
                        if inElse { openRule?.elseActions.append(command) } else { openRule?.actions.append(command) }
                    } else {
                        sections[sections.count - 1].items.append(.command(command))
                    }
                    rest = remainder
                }
            }
        }
        closeRule()
        self.sections = sections.filter { !$0.name.isEmpty || !$0.items.isEmpty }
        self.unparsed = unparsed
    }

    /// The camera moves the project adds to a map's grate openings (`MoveCamera`: eye cell and height), by map and grate cell. Way to the Fort B (`_C_111`) opens its three grates with no camera command, so they open unseen;
    /// every other grate the campaign's scripts open has one before it. A decision, not the original's behaviour: the cells and heights are the project's, chosen from pictures.
    static let addedGrateViews: [String: [GridPoint: (eye: GridPoint, height: Int)]] = [
        "_C_111": [GridPoint(17, 11): (GridPoint(17, 15), 8), GridPoint(9, 7): (GridPoint(13, 9), 8), GridPoint(25, 15): (GridPoint(29, 13), 8)],
    ]

    /// The script with a `MoveCamera` before each `OpenTube` of the map's `addedGrateViews`.
    func addingGrateViews(map id: String) -> MissionScript {
        guard let views = Self.addedGrateViews[id.uppercased()] else { return self }
        func framed(_ command: Command) -> [Command] {
            guard command.name == "OpenTube", let x = command.number(at: 0), let y = command.number(at: 1), let view = views[GridPoint(x, y)] else { return [command] }
            return [Command(name: "MoveCamera", arguments: [view.eye.x, view.eye.y, x, y, view.height].map { .number($0) }), command]
        }
        var script = self
        script.sections = sections.map { section in
            var section = section
            section.items = section.items.flatMap { item -> [Item] in
                switch item {
                case .command(let command): framed(command).map { .command($0) }
                case .rule(let rule): [.rule(Rule(conditions: rule.conditions, actions: rule.actions.flatMap(framed), elseActions: rule.elseActions.flatMap(framed)))]
                }
            }
            return section
        }
        return script
    }

    /// The script as indented text, for reading.
    public func outline() -> String {
        var lines: [String] = []
        for section in sections {
            lines.append(section.name.isEmpty ? "(dispatcher)" : ":\(section.name)")
            for item in section.items {
                switch item {
                case .command(let command):
                    lines.append("  \(command.source)")
                case .rule(let rule):
                    for condition in rule.conditions {
                        let prefix = switch condition.connector { case .first: "if  "; case .and: "and "; case .or: "or  " }
                        lines.append("  \(prefix)\(condition.command.source)")
                    }
                    for action in rule.actions { lines.append("      \(action.source)") }
                    if !rule.elseActions.isEmpty {
                        lines.append("  else")
                        for action in rule.elseActions { lines.append("      \(action.source)") }
                    }
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}

extension GameData {
    /// The script of a mission map, e.g. `Missions/_C_117.lev` -> `Missions/_C_117.lcl`, with the project's camera moves (`MissionScript.addedGrateViews`).
    public func loadMissionScript(forMap mapPath: String) throws -> MissionScript {
        let scriptPath = (mapPath as NSString).deletingPathExtension + ".lcl"
        let id = ((mapPath as NSString).lastPathComponent as NSString).deletingPathExtension
        return MissionScript(text: LCLScript.decode(try data(for: scriptPath))).addingGrateViews(map: id)
    }

    /// The `CreateCameraPath (path, kind, x, y, z)` commands of a mission script, in order (the upgrade places set the camera behind their menus with them). *The meaning of the kind is read from the data: one point of kind 0, then
    /// the points of kind 1.*
    public func cameraPath(forMap scriptPath: String) throws -> [CameraPathPoint] {
        LCLScript.decode(try data(for: scriptPath)).split(whereSeparator: \.isNewline).compactMap { CameraPathPoint(command: String($0)) }
    }
}

public struct CameraPathPoint: Sendable, Equatable {
    public let path: Int, kind: Int
    public let x: Float, y: Float, z: Float

    public init(path: Int, kind: Int, x: Float, y: Float, z: Float) { self.path = path; self.kind = kind; self.x = x; self.y = y; self.z = z }

    /// The point a `CreateCameraPath (path, kind, x, y, z);` line gives; nil for any other line.
    init?(command line: String) {
        let trimmed = line.drop { $0 == " " || $0 == "\t" }
        guard trimmed.hasPrefix("CreateCameraPath"), let open = trimmed.firstIndex(of: "("), let close = trimmed.firstIndex(of: ")") else { return nil }
        let numbers = trimmed[trimmed.index(after: open)..<close].split(separator: ",").compactMap { Float($0.trimmingCharacters(in: .whitespaces)) }
        guard numbers.count == 5 else { return nil }
        self.init(path: Int(numbers[0]), kind: Int(numbers[1]), x: numbers[2], y: numbers[3], z: numbers[4])
    }
}
