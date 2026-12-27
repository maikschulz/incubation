import Foundation

/// The script engine's registers: 15 variables `A`...`O` that scripts keep between events (the rest of a
/// name such as `_A_p0` or `_E_com` is only a comment, so `_E_com` and `_E_computer` are the same variable),
/// 15 environment variables the engine sets for each event, and the game-control flags that decide the
/// mission's outcome.
struct ScriptRuntime: Sendable, Equatable, Codable {
    var variables = [Int](repeating: 0, count: 26)
    var environment = [Int](repeating: 0, count: 26)
    /// `SetGameControl(index, value)`: index 0 means "player 0 has won", 4 "the computer has won"; other
    /// indexes (11, ...) are mission-specific flags.
    var gameControl: [Int: Int] = [:]
    var nextMission: String?
    var turnLimit: Int?
    /// Script commands the interpreter does not know (empty for every shipped script).
    var unknownCommands: Set<String> = []
    /// Commands that only animate or move the camera, counted for the log of what was skipped.
    var skipped: [String: Int] = [:]
}

/// The events the engine raises (`_A_Calltype`), with the environment variables each sets.
enum ScriptEvent {
    case initMap
    /// B = turn, C = player that moved.
    case nextPlayer(player: Int)
    /// B = x, C = y of the new position, D = height, E = action points left, F = unit.
    case moveUnit(x: Int, y: Int, actionPoints: Int, unit: Int)
    /// B = x, C = y of the attacked cell.
    case attack(x: Int, y: Int)
    /// B = x, C = y of the used cell, D = its action points.
    case use(x: Int, y: Int, cellPoints: Int)
    /// B = turn.
    case nextTurn
}

extension GameState {
    /// The mission script's variables as a name-free list, for tests and the interface.
    public var scriptVariables: [Int] { Array(runtime.variables.prefix(15)) }
    public var scriptGameControl: [Int: Int] { runtime.gameControl }
    /// The map the script says comes next (`EnterNameOfNextMap`).
    public var nextMission: String? { runtime.nextMission ?? script?.nextMission }
    public var unknownScriptCommands: Set<String> { runtime.unknownCommands }

    // MARK: Running events

    /// Headless pictures: the script's move handler as if `unit` had just arrived on `cell`.
    public mutating func debugFireMove(unit: Int, at cell: GridPoint) { fire(.moveUnit(x: cell.x, y: cell.y, actionPoints: 0, unit: unit)) }

    mutating func fire(_ event: ScriptEvent) {
        guard let script, let dispatcher = script.section(named: "") else { return }
        runtime.environment = [Int](repeating: 0, count: 26)
        switch event {
        case .initMap: runtime.environment[0] = 6
        case .nextPlayer(let player): runtime.environment[0] = 1; runtime.environment[1] = turn; runtime.environment[2] = player
        case .moveUnit(let x, let y, let points, let unit):
            runtime.environment[0] = 2; runtime.environment[1] = x; runtime.environment[2] = y
            runtime.environment[4] = points; runtime.environment[5] = unit
        case .attack(let x, let y): runtime.environment[0] = 3; runtime.environment[1] = x; runtime.environment[2] = y
        case .use(let x, let y, let points): runtime.environment[0] = 4; runtime.environment[1] = x; runtime.environment[2] = y; runtime.environment[3] = points
        case .nextTurn: runtime.environment[0] = 5; runtime.environment[1] = turn
        }
        _ = run(dispatcher, script: script, depth: 0)
    }

    /// Runs a section's items; true when a `Goto` ended the handler.
    private mutating func run(_ section: MissionScript.Section, script: MissionScript, depth: Int) -> Bool {
        for item in section.items {
            switch item {
            case .command(let command):
                if perform(command, script: script, depth: depth) { return true }
            case .rule(let rule):
                let actions = holds(rule.conditions) ? rule.actions : rule.elseActions
                for action in actions where perform(action, script: script, depth: depth) { return true }
            }
        }
        return false
    }

    /// Conditions combine left to right with their connectors, as the executable's line loop does (`0x43f872`: `>` sets
    /// its one verdict, `&` ands into it, `|` ors into it; every condition is run).
    private mutating func holds(_ conditions: [MissionScript.Condition]) -> Bool {
        var result = true
        for (index, condition) in conditions.enumerated() {
            let value = evaluate(condition.command)
            if index == 0 { result = value } else if condition.connector == .or { result = result || value } else { result = result && value }
        }
        return result
    }

    // MARK: Arguments

    private func registerIndex(_ argument: LCLArgument?) -> Int? {
        guard case .text(let name)? = argument, name.count >= 2, name.first == "_",
              let letter = name.dropFirst().first?.uppercased().unicodeScalars.first, letter.value >= 65, letter.value <= 90 else { return nil }
        return Int(letter.value) - 65
    }

    private func number(_ command: MissionScript.Command, _ index: Int) -> Int { command.number(at: index) ?? 0 }

    private func owner(ofPlayer player: Int) -> LevelMap.Owner {
        LevelMap.Owner(rawValue: UInt8(truncatingIfNeeded: player))
    }

    // MARK: Conditions

    private mutating func evaluate(_ command: MissionScript.Command) -> Bool {
        func compare(_ register: [Int], _ comparison: (Int, Int) -> Bool) -> Bool {
            guard let index = registerIndex(command.arguments.first) else { return false }
            return comparison(register[index], number(command, 1))
        }
        switch command.name {
        case "EnvVarCmpNum": return compare(runtime.environment, ==)
        case "EnvVarGreaterNum": return compare(runtime.environment, >)
        case "EnvVarLowerNum": return compare(runtime.environment, <)
        case "VarCmpNum": return compare(runtime.variables, ==)
        case "VarGreaterNum": return compare(runtime.variables, >)
        case "VarLowerNum": return compare(runtime.variables, <)
        case "VarCmpVar":
            guard let a = registerIndex(command.arguments.first), let b = registerIndex(command.arguments.dropFirst().first) else { return false }
            return runtime.variables[a] == runtime.variables[b]
        case "UnitOnField":
            let owner = owner(ofPlayer: number(command, 0))
            return units.contains { $0.isAlive && $0.owner == owner && $0.position == GridPoint(number(command, 1), number(command, 2)) }
        case "NoUnitOnField":
            return unit(at: GridPoint(number(command, 0), number(command, 1))) == nil
        case "GroupOnField":
            return units.contains { $0.isAlive && $0.group == number(command, 0) && $0.position == GridPoint(number(command, 1), number(command, 2)) }
        case "HeroKilled":
            let owner = owner(ofPlayer: number(command, 0))
            let heroes = units.filter { $0.typeID == Self.heroTypeID && $0.owner == owner }
            return !heroes.isEmpty && heroes.allSatisfy { !$0.isAlive }
        case "CheckCurrentTurn":
            return turn >= number(command, 0) && turn <= number(command, 1)
        default:
            runtime.unknownCommands.insert(command.name)
            return false
        }
    }

    // MARK: Actions

    /// Performs one action; true when it was a `Goto` (the handler ends there).
    private mutating func perform(_ command: MissionScript.Command, script: MissionScript, depth: Int) -> Bool {
        func set(_ register: Int?, _ value: Int) { if let register { runtime.variables[register] = value } }
        let target = registerIndex(command.arguments.first)

        switch command.name {
        case "Goto":
            if depth < 8, let label = command.text(at: 0), let section = script.section(named: label) {
                _ = run(section, script: script, depth: depth + 1)
            }
            return true

        case "SetGameControl": runtime.gameControl[number(command, 0)] = number(command, 1)
        case "SetTurnControl": runtime.turnLimit = number(command, 0)
        case "EnterNameOfNextMap": runtime.nextMission = command.text(at: 0)

        case "SetVarNum": set(target, number(command, 1))
        case "VarAddNum": if let target { set(target, runtime.variables[target] + number(command, 1)) }
        case "VarSubNum": if let target { set(target, runtime.variables[target] - number(command, 1)) }
        case "SetVarVar", "VarAddVar", "VarSubVar":
            if let target, let source = registerIndex(command.arguments.dropFirst().first) {
                let value = runtime.variables[source]
                switch command.name {
                case "SetVarVar": set(target, value)
                case "VarAddVar": set(target, runtime.variables[target] + value)
                default: set(target, runtime.variables[target] - value)
                }
            }
        case "SetVarRandom": set(target, EngineRandom.value(0, max(0, number(command, 1))))   // `0x4407d0`: `rand (0, n)`, 0...n-1 (`SetVarRandom (_I, 100)` is a percentage)

        case "GetUnits":
            let owner = owner(ofPlayer: number(command, 1))
            set(target, units.filter { $0.isAlive && $0.owner == owner }.count)
        case "GetUnitsInGroup":
            set(target, units.filter { $0.isAlive && $0.group == number(command, 1) }.count)
        case "GetUnitsInArea":
            let owner = owner(ofPlayer: number(command, 1))
            let (x0, x1) = (min(number(command, 2), number(command, 4)), max(number(command, 2), number(command, 4)))
            let (y0, y1) = (min(number(command, 3), number(command, 5)), max(number(command, 3), number(command, 5)))
            set(target, units.filter { unit in
                guard unit.isAlive, unit.owner == owner, let p = unit.position else { return false }
                return (x0...x1).contains(p.x) && (y0...y1).contains(p.y)
            }.count)
        case "GetActPt":
            let point = GridPoint(number(command, 1), number(command, 2))
            set(target, contains(point) ? Int(cellPoints[point.y * width + point.x]) : 0)
        case "SetActPt":
            let point = GridPoint(number(command, 0), number(command, 1))
            if contains(point) { cellPoints[point.y * width + point.x] = UInt8(truncatingIfNeeded: number(command, 2)) }
        case "GetCtrlMapType":
            let point = GridPoint(number(command, 1), number(command, 2))
            set(target, contains(point) ? Int(terrain[point.y * width + point.x]) : 0)
        case "SetCtrlMapType":
            setTerrain(at: GridPoint(number(command, 0), number(command, 1)), to: UInt8(truncatingIfNeeded: number(command, 2)))

        case "OpenTube", "OpenPlantTube", "OpenFrontDoor":
            // These three only swing the cell's model open (`0x410f10`, `0x411150`, `0x4112e0`): 19 draws turning its parts by 51 units a draw, `tube.wav` at the start (and `air_current.wav` at the tenth draw of a tube); they change **nothing** in the
            // cell (its type, height and action points stay), so a tube cell stays a wall, and the front door in the border wall too: the aliens the script inserts come out of them (`_C_102`: `InsertUnit` on the tube cell and in front of the door).
            let point = GridPoint(number(command, 0), number(command, 1))
            guard contains(point) else { break }
            openedProps.insert(point)
            happenings.append(.opened(cell: point, tube: command.name != "OpenFrontDoor", sound: command.name == "OpenPlantTube" ? "planttube" : "tube"))
        case "OpenDoor":
            // The door sequence itself (`0x442122` calls `0x410a20(x, y, -1, -1)`): it toggles by the lowest bit of the cell's action points, whatever the code is; the scripts set the code (31 to open, 30 to shut) and then the cell's type and height themselves.
            let point = GridPoint(number(command, 0), number(command, 1))
            if contains(point) { doorSequence(at: point) }
        case "CrushWall":
            crushWall(at: GridPoint(number(command, 0), number(command, 1)))

        case "SetHeight":
            // SetHeight(x, y, h) stores h * 160 in the cell (0x4428b0).
            let point = GridPoint(number(command, 0), number(command, 1))
            if contains(point), objectHeights.indices.contains(point.y * width + point.x) { objectHeights[point.y * width + point.x] = number(command, 2) * 160 }
        case "GetHeight":
            let point = GridPoint(number(command, 1), number(command, 2))
            set(target, contains(point) && objectHeights.indices.contains(point.y * width + point.x) ? objectHeights[point.y * width + point.x] / 160 : 0)
        case "Platform":
            // No cue here: `0x412a00` plays `platform.wav` looped for the slide and `platform2.wav` once at its end, and nothing else (the stage does both).
            movePlatform(centre: GridPoint(number(command, 0), number(command, 1)), direction: number(command, 2), distance: number(command, 3))

        case "ParaBombs":
            // `ParaBombs (x, y, w, h, frames, camera, ...)` (`0x442270` -> `0x470790`): sixty tries at a random cell of the w x h area from (x, y), a mine on each free one (the camera's look at the middle and its twenty draws are not played).
            var generator = SystemRandomNumberGenerator()
            // `0x4160f0`: first the bombs fall (`number(command, 4)` of them: up to five tries each for a cell free of units, mines, fires and shields, `rand (x, w)`, `rand (y, h)`, and a delay `rand (0, 200)`), the camera watching, then the mines are laid.
            var drops: [BombDrop] = []
            for _ in 0..<max(0, number(command, 4)) {
                for _ in 0..<5 {
                    let cell = GridPoint(EngineRandom.value(number(command, 0), number(command, 2), using: &generator), EngineRandom.value(number(command, 1), number(command, 3), using: &generator))
                    guard contains(cell), unit(at: cell) == nil, !mines.contains(where: { $0.cell == cell }), !fields.contains(where: { $0.cell == cell }) else { continue }
                    drops.append(BombDrop(cell: cell, delay: EngineRandom.value(0, 200, using: &generator)))
                    break
                }
            }
            let minesBefore = mines.count
            dropMines(x: number(command, 0), y: number(command, 1), w: number(command, 2), h: number(command, 3), using: &generator)
            happenings.append(.paraBombs(drops: drops, camera: number(command, 5), mines: mines[minesBefore...].map(\.cell)))   // the bomber's flight (`0x415e90`) is made whatever the bombs

        case "LinkChrWithGroup":
            // `LinkChrWithGroup (group, voice)` (`0x440cc0`): byte +0x55 of every living unit of the group (the voice of `Speech`).
            for index in units.indices where units[index].isAlive && units[index].group == number(command, 0) { units[index].voice = number(command, 1) }

        case "InsertUnitWithGroup":
            insertUnit(player: number(command, 0), typeID: number(command, 1), name: command.text(at: 2) ?? "",
                       at: GridPoint(number(command, 5), number(command, 6)), facing: .north, group: number(command, 7), level: number(command, 3))

        case "InsertUnit":
            // `0x4418c0`: the last number is **not a facing** but the most units that come: 0 is exactly one; otherwise the difficulty (`0x460450`) picks `rand() % (n - 1)` (difficulty 0 with n over 2), `rand() % n` (difficulty 0
            // with n of 1 or 2, and 1), or `rand() % n + 1` (difficulty 2); each is made by the unit creator `0x479cf0` (`insertUnit`, the same cell asked for each time). A cell whose action points are 71 (an entry point an
            // explosion pack destroyed) gets none (`0x4418f5`: `cmp byte [cell + 0xb], 0x47`). The unit's facing is the creator's own (the call passes 0).
            let cell = GridPoint(number(command, 5), number(command, 6))
            if contains(cell), Int(cellPoints[cell.y * width + cell.x]) == Self.destroyedEntryPoint { break }
            // The statement parser fills every numeric argument slot with -1 before it reads the statement (`0x43fc12`...`0x43fc33`), so a call that gives no count (`_C_116`'s `InsertUnit (255, 53, "", 0, 0, 15, 32)`) has
            // `most` = -1 (`[0x50bf10]`): `rand () % -1` is 0, so no unit comes on difficulty 0 and 1, and one on difficulty 2 (`rand () % n + 1`).
            let most = command.number(at: 7) ?? -1
            var count = 1
            if most < 0 {
                count = difficulty >= 2 ? 1 : 0
            } else if most != 0 {
                switch difficulty {
                case 0: count = most > 2 ? Int.random(in: 0..<(most - 1)) : Int.random(in: 0..<most)
                case 1: count = Int.random(in: 0..<most)
                default: count = Int.random(in: 0..<most) + 1
                }
            }
            for _ in 0..<max(count, 0) {
                insertUnit(player: number(command, 0), typeID: number(command, 1), name: command.text(at: 2) ?? "", at: cell, facing: .north, group: 0, level: number(command, 3))
            }

        case "NewCommands":
            // `0x4410e0` -> `0x47a850 (group, order, _, alert order, argument)`: every living unit of the group gets the order (+0x47), the argument (+0x48 and the alert's +0x4a, both the fifth number) and the alert order
            // (+0x49, the fourth); the third number is not used.
            let group = number(command, 0)
            for id in units.indices where units[id].isAlive && units[id].group == group {
                units[id].orders = AIOrders(order: number(command, 1), arg: number(command, 4), alertOrder: number(command, 3), alertArg: number(command, 4))
            }
        case "FireCircle":
            // `0x4424f0 (x, y)` -> `0x4131c0`: every unit on one of the eight cells around (x, y) whose height is within 6,400 of the centre's dies in the flames (loss counted, taken off its cell).
            soundCues.append("firecircle")
            let centre = GridPoint(number(command, 0), number(command, 1))
            if contains(centre) {
                let base = objectHeights.indices.contains(centre.y * width + centre.x) ? objectHeights[centre.y * width + centre.x] : 0
                for dy in -1...1 { for dx in -1...1 where dx != 0 || dy != 0 {
                    let cell = GridPoint(centre.x + dx, centre.y + dy)
                    guard contains(cell), let victim = units.firstIndex(where: { $0.isAlive && $0.position == cell }) else { continue }
                    let height = objectHeights.indices.contains(cell.y * width + cell.x) ? objectHeights[cell.y * width + cell.x] : 0
                    guard abs(height - base) <= 0x1900 else { continue }
                    units[victim].hitPoints = 0
                    eventLog.append("\(units[victim].name) burns in the fire circle")
                    happenings.append(.hurt(unit: victim, killed: true, weapon: -1))
                } }
            }
        case "FixedStatue":
            // `0x442370 (x, y, direction)` -> `0x414000` (read): a statue on the cell topples in the direction (0 +y, 1 -x, 2 -y, 3 +x: the barrier's table); the first unit on the cells in that direction within ten cells of it,
            // stopping at a wall, is crushed (`0x42b1d0`, `0x43b8d0` counts a loss, `0x4779c0` takes it off its cell). The routine changes no cell: the prop only slides 5 steps of 640 (an animation). (The
            // cell-turning-to-wall code at `0x414703` belongs to another routine, `0x414550`, which drops a new statue on a free cell.)
            soundCues.append("crush")
            let origin = GridPoint(number(command, 0), number(command, 1))
            let steps = [GridPoint(0, 1), GridPoint(-1, 0), GridPoint(0, -1), GridPoint(1, 0)]
            if contains(origin), steps.indices.contains(number(command, 2)) {
                var cell = origin
                for _ in 0..<10 {
                    cell = cell &+ steps[number(command, 2)]
                    guard contains(cell), terrain[cell.y * width + cell.x] != 2 else { break }
                    if let victim = units.firstIndex(where: { $0.isAlive && $0.position == cell }) {
                        units[victim].hitPoints = 0
                        eventLog.append("\(units[victim].name) is crushed by a statue")
                        happenings.append(.hurt(unit: victim, killed: true, weapon: -1))
                        break
                    }
                }
            }
        case "Statue2":
            soundCues.append("crush")
            swingStatues(low: number(command, 0), high: number(command, 1))
        case "MoveCamera":
            // `0x441aa0 (eye x, eye y, target x, target y, height)`: the eye over the first cell at `height` x 1,600, looking at the second cell's floor (z 0), by the glide `0x40eee0`.
            let size = Battlefield.cellSize
            happenings.append(.camera(eye: SIMD3(Float(number(command, 0)) * size, Float(number(command, 4)) * 1600, Float(number(command, 1)) * size),
                                      target: SIMD3(Float(number(command, 2)) * size, 0, Float(number(command, 3)) * size)))
        case "MovePosition":
            // `0x441d00 (x, y, height)`: the eye goes over the cell at `height` x 3,200 and the camera keeps looking at what it looked at.
            movePosition(x: number(command, 0), y: number(command, 1), height: number(command, 2))
        case "MoveWorld":
            // `0x441e50 (x1, y1, z1, x2, y2, z2, frames, dx, dy, dz)` -> `0x40f230`: all ten numbers x 16. The camera looks from the first point at the second while, each of `frames` draws, every scene object (not the units) moves
            // by (dx, dy, dz) and the eye by the same step; the numbers are the engine's x, depth, height.
            func point(_ i: Int) -> SIMD3<Float> { SIMD3(Float(number(command, i)) * 16, Float(number(command, i + 2)) * 16, Float(number(command, i + 1)) * 16) }
            happenings.append(.moveWorld(eye: point(0), target: point(3), frames: number(command, 6), step: point(7)))
        case "RotatingCamera":
            // `0x440fc0 (x, y, n)` -> `0x40ff30`: the camera glides to the eye 3,200 beside the cell and n x 160 above it, circles it for 40 draws (100 units of 4,096 each) and glides back to where it was.
            let size = Battlefield.cellSize
            happenings.append(.cameraCircle(center: SIMD3(Float(number(command, 0)) * size, 0, Float(number(command, 1)) * size), height: Float(number(command, 2)) * 160))
        case "MoveTarget":
            // `0x441c40 (x, y)`: the camera keeps its eye and looks at the cell's floor.
            let size = Battlefield.cellSize
            happenings.append(.camera(eye: nil, target: SIMD3(Float(number(command, 0)) * size, 0, Float(number(command, 1)) * size)))
        case "Spores":
            var generator = SystemRandomNumberGenerator()
            releaseSpores(low: number(command, 0), high: number(command, 1), type: number(command, 2), using: &generator)
        case "FallingSpores":
            var generator = SystemRandomNumberGenerator()
            dropSpores(from: GridPoint(number(command, 0), number(command, 1)), size: GridPoint(number(command, 2), number(command, 3)), count: number(command, 4), points: number(command, 5),
                       model: command.text(at: 6) ?? "", using: &generator)
        case "GrowingLand":
            // `GrowingLand (code, model)` (`0x442010` -> `0x46ff20`, read): every cell whose action points are `code` (a seed) tries up to eight times to grow into a random neighbour on one of its four sides: a cell
            // whose terrain delay is not 255 (`0x42f6b0`) with no unit, no action points and no ground object takes the seed's code and the height 1,600, gets the model (`L022EH00.3DI`, a 3,200 square slab, drawn by the
            // play view) and becomes a wall (terrain class 2) at the end of the call (the executable marks the new cells with 0xff while it runs so that they do not seed in the same call).
            var generator = SystemRandomNumberGenerator()
            growLand(code: number(command, 0), model: command.text(at: 1) ?? "", using: &generator)
        case "GetTurn":
            set(target, turn)   // `0x442830`: the variable becomes the turn counter `0x43b280` (the same one `CheckCurrentTurn` tests)
        case "SetAmmoForUnit":
            // `0x441710`: the unit on the cell has its ammunition (byte +0x3d) set to 0.
            if let id = units.firstIndex(where: { $0.isAlive && $0.position == GridPoint(number(command, 0), number(command, 1)) }) { units[id].ammunition = 0 }
        case "GroundUnit":
            // `0x442150 (x1, y1, x2, y2, type)`: if both cells are free and not a wall (`0x479c60`), an alien of the type comes up at (x2, y2) (`0x479cf0`, the same creator as `InsertUnit`) and the cell (x1, y1) it came out of
            // becomes a deep hole (terrain class 4, the byte at +0xd). The rise itself (`0x411fb0`) is an animation.
            groundUnit(hole: GridPoint(number(command, 0), number(command, 1)), spot: GridPoint(number(command, 2), number(command, 3)), type: number(command, 4))
        case "RoofUnit":
            // `0x442030 (x, y, height, type)`: the same, on one free cell; the unit falls from `height` x 1,600 (`0x411b00`, an animation).
            roofUnit(spot: GridPoint(number(command, 0), number(command, 1)), height: number(command, 2), type: number(command, 3))
        case "Elevator":
            moveElevator(at: GridPoint(number(command, 0), number(command, 1)), state: number(command, 2), steps: number(command, 3))
        case "FootBridge":
            // `0x442650 (x, y, frames, limit)`: when more than `limit` units stand on the 3 x 3 cells around (x, y) (`0x46fba0` counts them) the bridge collapses (`0x414a70`).
            let centre = GridPoint(number(command, 0), number(command, 1))
            let crowd = units.filter { u in u.isAlive && u.position.map { abs($0.x - centre.x) <= 1 && abs($0.y - centre.y) <= 1 } == true }.count
            if crowd > number(command, 3) {
                // `bridge2.wav` plays with the fall (the stage starts it).
                collapse(cells: (-1...1).flatMap { dy in (-1...1).map { dx in GridPoint(centre.x + dx, centre.y + dy) } }.filter(contains), fall: (centre, number(command, 2)))
            }
        case "FootBridge2":
            // `0x4426d0 (code, frames, turn)`: on that turn (the counter `0x43b280`) every cell whose action points are `code` collapses (`0x415110`) and its action points go to 0.
            if turn == number(command, 2) {
                let code = UInt8(truncatingIfNeeded: number(command, 0))
                let cells = (0..<width * height).filter { cellPoints[$0] == code }.map { GridPoint($0 % width, $0 / width) }
                // `0x415110` runs the same fall as `FootBridge` (the units sink and spin, the camera dives) on the one model it finds near the first cell's object (`LevelMap.footBridge2Prop`), whose cell keys the fall; with no model near (code 139 in `_C_163`) the executable skips the camera and the fall (`0x415375` jumps to the loss of the units).
                collapse(cells: cells, clearPoints: true, fall: footBridge2Models[Int(code)].map { ($0, number(command, 1)) })
            }
        case "Barrier":
            fireBarrier(at: GridPoint(number(command, 0), number(command, 1)), direction: number(command, 2), on: number(command, 3), off: number(command, 4), initial: number(command, 5))

        // Animation, camera, sound, heights and similar: no effect on the rules this slice plays.
        case "CreateBGB":
            // `CreateBGB (id, type, x, y, z, live, random, gamma)` (`0x41df10`, the positions shifted left by 4): type 2 is the warning light (`0x42a4c0`: `A_FLIGHT.3DI`, turning one way or the other); the other
            // types (3 a computer light, 4 fire, 5 the spotlight `A_SPOTL`, 6 `L049`, 7 the main map's fire) are not drawn here.
            if number(command, 1) == 2 {
                // Each light rolls its own coin (`0x42a4c0`: `rand(0, 100) >= 50` makes the divisor 5, else -5, so +102 or -102 a tick) and starts at angle 0, so two lights turn in step when their coins agree and against
                // each other when they do not: the real game's random state is not known, so the coin is a fair one each.
                let step = Bool.random() ? 102 : -102
                beacons.append(Beacon(position: SIMD3(Float(number(command, 2)) * 16, Float(number(command, 4)) * 16, Float(number(command, 3)) * 16), step: step))
            } else {
                runtime.skipped[command.name, default: 0] += 1
            }
        case "SetGroundFire":
            // `SetGroundFire (x, y, z, w, h, count)` (`0x442730`): `count` tries at a random cell of the w x h area from (x, y), a glow of kind 2 on each free one at the height z x 160 (`Glows.swift`).
            var generator = SystemRandomNumberGenerator()
            setGroundFire(x: number(command, 0), y: number(command, 1), z: number(command, 2), w: number(command, 3), h: number(command, 4), count: number(command, 5), using: &generator)
        case "Bridge":
            // `Bridge (x, y)` (`0x441f00` -> `0x410da0`): the prop `0x406f20` finds nearest to the cell's object (within 5,000 on each axis) turns its first part by `-12` a draw while the part's x word (+0x26) is not 0, else `+12`, and its
            // second part the other way, for 80 draws: a raised bridge (960) goes down to 0, a lowered one up to 960. `drawbridge.wav` loops through the draws (the stage plays it). The cells' types are the script's own business.
            let (x, y) = (number(command, 0) * 3200, number(command, 1) * 3200)
            var best: (distance: Int, prop: LevelMap.Prop)?
            for prop in props {
                let (dx, dy, dz) = (abs(prop.x - x), abs(prop.y - y), abs(prop.z))
                guard dx < 5000, dy < 5000, dz < 5000, best == nil || dx + dy + dz < best!.distance else { continue }
                best = (dx + dy + dz, prop)
            }
            if let prop = best?.prop {
                let from = bridgeTurns[prop.cell] ?? 0, to = from != 0 ? 0 : 80 * 12
                bridgeTurns[prop.cell] = to
                happenings.append(.bridgeMoved(cell: prop.cell, from: from, to: to))
            }
        case "CreateCameraPath", "CDTrackProgram",
             "BuildVisibleMap":
            runtime.skipped[command.name, default: 0] += 1
        default:
            runtime.unknownCommands.insert(command.name)
        }
        return false
    }

    /// `Barrier (x, y, direction, 90, 91, initial)` (the command `0x4423d0`, the routine `0x413560`, read in the original): a laser tower toggles. The tower's cell holds its state in its action points: a cell
    /// with none gets `initial` first; a tower that is **on** (the fourth argument, 90) goes **off** (the fifth, 91), its head turns half way round (`turnHead`) and nothing else happens; any other state goes
    /// **on**, the head turns back and the beam runs from the cell beside the tower in `direction` (0 south, +y; 1 west, -x; 2 north, -y; 3 east, +x) until it leaves the map or meets a cell of terrain class 2,
    /// and **every living unit in its path dies** (the routine counts each as a loss, `0x43b8d0`, and removes it from its cell, `0x4779c0`). The beam does not block anything afterwards: nothing tests the
    /// tower's state (the codes 90 to 93 at `0x40c54b` are the floating words' and another byte of the cell). The picture and the camera are the figure stage's (`Happening.barrierBeam`).
    mutating func fireBarrier(at tower: GridPoint, direction: Int, on: Int, off: Int, initial: Int) {
        guard contains(tower) else { return }
        let slot = tower.y * width + tower.x
        if cellPoints[slot] == 0 { cellPoints[slot] = UInt8(truncatingIfNeeded: initial) }
        if Int(cellPoints[slot]) == on {
            cellPoints[slot] = UInt8(truncatingIfNeeded: off)
            turnHead(at: tower, to: 2048)
            return
        }
        cellPoints[slot] = UInt8(truncatingIfNeeded: on)
        turnHead(at: tower, to: 0)
        let steps = [GridPoint(0, 1), GridPoint(-1, 0), GridPoint(0, -1), GridPoint(1, 0)]
        guard steps.indices.contains(direction) else { return }
        var cell = tower
        var length = 0
        var victims: [BarrierVictim] = []
        while true {
            let next = cell &+ steps[direction]
            guard contains(next), terrain[next.y * width + next.x] != 2 else { break }
            cell = next; length += 1
            guard let victim = units.firstIndex(where: { $0.isAlive && $0.position == cell }) else { continue }
            units[victim].hitPoints = 0
            eventLog.append("\(units[victim].name) is killed by a laser barrier")
            victims.append(BarrierVictim(unit: victim, cell: cell))
        }
        happenings.append(.barrierBeam(tower: tower, direction: direction, length: length, victims: victims))
    }

    /// The word +0x2a of the prop `0x406f20` finds nearest to the tower cell's object (within 10,000 on each axis): the tower model's head.
    private mutating func turnHead(at tower: GridPoint, to angle: Int) {
        let (x, y, z) = (tower.x * 3200, tower.y * 3200, objectHeights.indices.contains(tower.y * width + tower.x) ? objectHeights[tower.y * width + tower.x] : 0)
        var best: (distance: Int, prop: LevelMap.Prop)?
        for prop in props {
            let (dx, dy, dz) = (abs(prop.x - x), abs(prop.y - y), abs(prop.z - z))
            guard dx < 10_000, dy < 10_000, dz < 10_000, best == nil || dx + dy + dz < best!.distance else { continue }
            best = (dx + dy + dz, prop)
        }
        guard let cell = best?.prop.cell else { return }
        let before = headTurns[cell] ?? 0
        headTurns[cell] = angle
        if before != angle { happenings.append(.headTurned(cell: cell, angle: angle)) }
    }

    /// `Statue2 (low, high)` (`0x4424b0` -> `0x413500` -> `0x413a40`, read): for each cell whose action points lie in the range, in the order of the map: the action points' lowest bit is flipped, and a set bit gives the line along +x and -x, a clear one
    /// the line along +y and -y; the statue swings across it and **the first unit within six cells on each side dies** (the walk stops at a wall or the map's edge; the loss is counted and the unit taken off its cell).
    mutating func swingStatues(low: Int, high: Int) {
        for slot in 0..<width * height where Int(cellPoints[slot]) >= low && Int(cellPoints[slot]) <= high {
            cellPoints[slot] ^= 1
            let along = cellPoints[slot] & 1 == 1 ? GridPoint(1, 0) : GridPoint(0, 1)
            let centre = GridPoint(slot % width, slot / width)
            for sign in [1, -1] {
                var cell = centre
                for _ in 0..<6 {
                    cell = GridPoint(cell.x + sign * along.x, cell.y + sign * along.y)
                    guard contains(cell), terrain[cell.y * width + cell.x] != 2 else { break }
                    if let victim = units.firstIndex(where: { $0.isAlive && $0.position == cell }) {
                        units[victim].hitPoints = 0
                        eventLog.append("\(units[victim].name) is struck by a statue")
                        happenings.append(.hurt(unit: victim, killed: true, weapon: -1))
                        break
                    }
                }
            }
        }
    }

    /// `Spores (low, high, type)` (`0x441ff0` -> `0x46fc30` -> `0x4147d0`, read): every cell whose action points lie in the range is a spore pod; each call it bursts with a chance of 3 in 15 (a draw of 0...14 that is at most 2): the
    /// pod's cell loses its action points and its height, and an alien of `type` (player 255, the creator `InsertUnit` uses) comes out of it.
    mutating func releaseSpores<G: RandomNumberGenerator>(low: Int, high: Int, type: Int, using generator: inout G) {
        for slot in 0..<width * height where Int(cellPoints[slot]) >= low && Int(cellPoints[slot]) <= high {
            guard Int.random(in: 0..<15, using: &generator) <= 2 else { continue }
            cellPoints[slot] = 0
            if objectHeights.indices.contains(slot) { objectHeights[slot] = 0 }
            _ = insertUnit(player: 255, typeID: type, name: "", at: GridPoint(slot % width, slot / width), facing: .north, group: 0)
        }
    }

    /// `MovePosition` (`0x441d00`): the camera glides to the eye over the cell at `height` x 3,200 and keeps looking at what it looked at.
    public mutating func movePosition(x: Int, y: Int, height: Int) {
        happenings.append(.camera(eye: SIMD3(Float(x) * Battlefield.cellSize, Float(height) * 3200, Float(y) * Battlefield.cellSize), target: nil))
    }

    /// `CrushWall` (`0x415c70`): every cell the wall's model covers becomes a free place with no obstacle height (`0x42f410(prop, 1, 0, 1)`), then the model sinks away and leaves the map. The script's own `SetCtrlMapType` and `SetHeight`
    /// lines may repeat this.
    public mutating func crushWall(at point: GridPoint) {
        guard contains(point), !crushedWalls.contains(point) else { return }
        let cells = (crushFootprints[point] ?? [point]).filter(contains)
        for cell in cells {
            setTerrain(at: cell, to: 1)
            if objectHeights.indices.contains(cell.y * width + cell.x) { objectHeights[cell.y * width + cell.x] = 0 }
        }
        crushedWalls.insert(point)
        happenings.append(.crushedWall(cell: point, cells: cells))
    }

    /// `RoofUnit` on a cell (also for headless pictures): the alien comes down through the roof from `height` x 1,600.
    public mutating func roofUnit(spot: GridPoint, height: Int, type: Int) {
        guard isFreeNonWall(spot) else { return }
        if let id = insertUnit(player: 255, typeID: type, name: "", at: spot, facing: .north, group: 0), let landed = units[id].position {
            happenings.append(.fell(unit: id, cell: landed, height: Float(height * 1600), screams: screams(newUnit: id)))
        }
    }

    /// `GroundUnit` on two cells (also for headless pictures): the alien comes up at `spot`, the cell it came out of becomes a deep hole with the model `L110EX00.3DI` on it.
    public mutating func groundUnit(hole: GridPoint, spot: GridPoint, type: Int) {
        guard isFreeNonWall(hole), isFreeNonWall(spot) else { return }
        let id = insertUnit(player: 255, typeID: type, name: "", at: spot, facing: .north, group: 0)
        setTerrain(at: hole, to: 4)
        if let id, let landed = units[id].position { happenings.append(.rose(unit: id, hole: hole, spot: landed, body: Float((rules.unitTypes[type]?.height ?? 10) * 160), screams: screams(newUnit: id))) }
        if !holes.contains(hole) { holes.append(hole) }
    }

    /// `FallingSpores (x, y, w, h, count, points, model, rise)` (`0x441f60`, then `0x414550` for each try, read; the draws are `rand (x, w)` and `rand (y, h)`: `x + r x w`, an area of w x h cells from (x, y), `EngineRandom`): `count` times a random cell of the area; one that is free of units and not a wall (`0x479c60`) is hit by the falling
    /// model (a prop of 3,700 high, `L016EH00.3DI`): it becomes a wall (terrain class 2) with `points` as its action points, and a cloud of landing dust goes up (`0x4227c0`, not played). The routine gives up when the game already
    /// holds 140 props (`0x407410`).
    mutating func dropSpores<G: RandomNumberGenerator>(from: GridPoint, size: GridPoint, count: Int, points: Int, model: String, using generator: inout G) {
        guard count > 0 else { return }
        for _ in 0..<count {
            let cell = GridPoint(EngineRandom.value(from.x, size.x, using: &generator), EngineRandom.value(from.y, size.y, using: &generator))
            guard isFreeNonWall(cell), props.count + growths.count < 140 else { continue }
            let slot = cell.y * width + cell.x
            terrain[slot] = 2
            cellPoints[slot] = UInt8(truncatingIfNeeded: points)
            growths.append(Growth(cell: cell, model: model))
        }
    }

    mutating func growLand<G: RandomNumberGenerator>(code: Int, model: String = "", using generator: inout G) {
        let seeds = (0..<width * height).filter { cellPoints[$0] == UInt8(truncatingIfNeeded: code) && terrain[$0] != 0xff }
        let steps = [GridPoint(0, 1), GridPoint(0, -1), GridPoint(-1, 0), GridPoint(1, 0)]
        var grown: [Int] = []
        for seed in seeds where !grown.contains(seed) {
            let origin = GridPoint(seed % width, seed / width)
            for _ in 0..<8 {
                let near = origin &+ steps[Int.random(in: 0..<4, using: &generator)]
                guard contains(near) else { continue }
                let slot = near.y * width + near.x
                guard unit(at: near) == nil, cellPoints[slot] == 0, delay(at: near) < 255, !mines.contains(where: { $0.cell == near }), !fires.contains(where: { $0.cell == near }), !grown.contains(slot) else { continue }
                cellPoints[slot] = UInt8(truncatingIfNeeded: code)
                if objectHeights.indices.contains(slot) { objectHeights[slot] = 0x640 }
                grown.append(slot)
                growths.append(Growth(cell: near, model: model))
                break
            }
        }
        for slot in grown { terrain[slot] = 2 }
    }

    /// `0x479c60`: a cell in the map with no unit on it, not a wall (a delay of 255) and with neither a fire nor a mine on it (the ground state 1 and 2; a shield, 3, does not count).
    private func isFreeNonWall(_ point: GridPoint) -> Bool {
        contains(point) && unit(at: point) == nil && delay(at: point) < 255 && !fires.contains { $0.cell == point } && !mines.contains { $0.cell == point }
    }

    /// `Elevator (x, y, state, steps)` (`0x4125d0`, read): the platform on the cell moves 800 units a step, up for state 0 and down for state 1 (anything else stays), for `steps` steps. The cell's height (its record's word +1) changes with
    /// it, so the move map and the line of sight see the new height, and the model, the unit and the ground object on the cell move along. The sight is refreshed at the end (`0x4128f7` -> `0x4798c0`). The executable does nothing
    /// without a model within 5,000 of the cell; every call in the shipped scripts has one, so that is not tested.
    mutating func moveElevator(at cell: GridPoint, state: Int, steps: Int) {
        guard contains(cell), objectHeights.indices.contains(cell.y * width + cell.x), steps > 0 else { return }
        let delta = (state == 0 ? 1 : (state == 1 ? -1 : 0)) * 800 * steps
        guard delta != 0 else { return }
        objectHeights[cell.y * width + cell.x] += delta
        elevatorShifts[cell, default: 0] += delta
        happenings.append(.elevator(cell: cell, delta: delta))
        wakeSeenAliens()
    }

    /// A footbridge falls (`0x414a70`, `0x415110`): each cell becomes a deep hole (terrain class 4), loses the ground object on it (a fire or a mine, state 0xff) and, for `FootBridge2`, its action points; every unit on it
    /// dies (the routines count the loss, `0x43b8d0`, and take the unit off its cell, `0x4779c0`).
    mutating func collapse(cells: [GridPoint], clearPoints: Bool = false, fall: (centre: GridPoint, frames: Int)? = nil) {
        var fallen: [Int] = []
        for cell in cells where contains(cell) {
            terrain[cell.y * width + cell.x] = 4
            if clearPoints { cellPoints[cell.y * width + cell.x] = 0 }
            mines.removeAll { $0.cell == cell }
            fires.removeAll { $0.cell == cell }
            if let victim = units.firstIndex(where: { $0.isAlive && $0.position == cell }) {
                units[victim].hitPoints = 0
                eventLog.append("\(units[victim].name) falls with the bridge")
                if fall == nil { happenings.append(.hurt(unit: victim, killed: true, weapon: -1)) } else { fallen.append(victim) }
            }
        }
        // `FootBridge` (`0x414a70`) shows the bridge model fall with the units on it, no blast and no death animation.
        if let fall { happenings.append(.bridgeFall(centre: fall.centre, frames: fall.frames, units: fallen)) }
    }

    private mutating func setTerrain(at point: GridPoint, to type: UInt8) {
        guard contains(point) else { return }
        terrain[point.y * width + point.x] = type
    }

    // MARK: Platforms

    /// `Platform(x, y, direction, n)` (`PlayPlatformSequence` 0x412a00, read in the original): the 3 x 3 block of cells around
    /// (x, y) slides `n` cells in `direction` (0 north, -y; 1 west, -x; 2 south, +y; 3 east, +x). Each cell hands its terrain
    /// class to the cell it lands on and becomes a deep hole itself; units standing on the block are carried along. (The
    /// original copies a cell's other bytes too, not its action points.)
    mutating func movePlatform(centre: GridPoint, direction: Int, distance: Int) {
        let step: GridPoint
        switch direction {
        case 0: step = GridPoint(0, -1)
        case 1: step = GridPoint(-1, 0)
        case 2: step = GridPoint(0, 1)
        case 3: step = GridPoint(1, 0)
        default: return
        }
        let shift = GridPoint(step.x * distance, step.y * distance)
        // The model that stands on this centre (the one the script's first command for it named) moves with it (`0x406f20` finds the prop within 5,000 of the centre's cell object, `0x412bf7`).
        let origin = platformShifts.first { $0.key &+ $0.value == centre }?.key ?? centre
        platformShifts[origin] = (platformShifts[origin] ?? .zero) &+ shift
        var carried: [Int] = []
        let sources = (-1...1).flatMap { dy in (-1...1).map { dx in centre &+ GridPoint(dx, dy) } }.filter(contains)
        let classes = sources.map { terrain[$0.y * width + $0.x] }
        for source in sources { terrain[source.y * width + source.x] = 4 }
        for (source, terrainClass) in zip(sources, classes) {
            let landing = source &+ shift
            guard contains(landing) else { continue }
            terrain[landing.y * width + landing.x] = terrainClass
        }
        for index in units.indices where units[index].isAlive {
            guard let position = units[index].position, sources.contains(position) else { continue }
            let landing = position &+ shift
            if contains(landing) { units[index].position = landing; carried.append(index) }
        }
        // The cell's ground object goes with it: after the slide `0x412ec1`...`0x413087` copies each cell's bytes +0xd (class), +0xe (phase), +0xf (the object's slot) and +0x10 (state: 1 fire, 2 mine, 3 shield) to the cell it lands on and
        // clears the source (class 4, state 0xff), and the loop at `0x412d8e`, which `0x404c00` serves, moves the objects' models with the platform. *Not moved:* the glows (cell bytes +0x12/+0x13, not copied) and a destroyed entry point's fire (it is the cell's code).
        var objects: [GridPoint] = []
        func moved(_ cell: GridPoint) -> GridPoint {
            guard sources.contains(cell) else { return cell }
            let landing = cell &+ shift
            guard contains(landing) else { return cell }
            objects.append(landing)
            return landing
        }
        for index in mines.indices { mines[index].cell = moved(mines[index].cell) }
        for index in fields.indices { fields[index].cell = moved(fields[index].cell) }
        for index in fires.indices { fires[index].cell = moved(fires[index].cell) }
        happenings.append(.platform(origin: origin, centre: centre, step: step, distance: distance, carried: carried, objects: objects))
    }

    // MARK: Units appearing

    /// The cell itself and its eight neighbours, in the order the unit creator tries them (`0x479cf0`: the directions 0...7 of `0x4308c0`, emulated).
    private static let creatorCells = [(0, 0), (0, 1), (-1, 0), (0, -1), (1, 0), (1, -1), (-1, 1), (1, 1), (-1, -1)].map { GridPoint($0.0, $0.1) }

    /// The unit creator (`0x479cf0`): a new unit on `point` or, when that cell is not free (`isFreeNonWall`), on the first free one of its eight neighbours; with none, no unit comes and the result is nil. So fires round an entry point
    /// narrow or shut it. `forced` (the call's eighth argument, 1 only for the Squee'Ther that takes a Squee'Coo's place, `0x46f33f`) puts it on the cell whatever is there. `level` (the fourth argument, only the
    /// `InsertUnit` commands give one) is the new unit's starting experience: the creator stores it times 12 (`0x479e80`...`0x479e98`).
    @discardableResult
    mutating func insertUnit(player: Int, typeID: Int, name: String, at point: GridPoint, facing: Facing, group: Int, level: Int = 0, forced: Bool = false) -> Int? {
        guard let type = rules.unitTypes[typeID] else { return nil }
        guard let spot = forced ? point : Self.creatorCells.lazy.map({ point &+ $0 }).first(where: { isFreeNonWall($0) }) else { return nil }
        let weapon = rules.weapons[type.defaultWeapon]
        let armour = { (value: Int) in value == 255 ? 0 : value }
        guard let slot = freeRecord() else { return nil }
        var combatant = Combatant(id: slot, name: name.isEmpty ? type.name : name, typeID: typeID, owner: owner(ofPlayer: player),
                                  position: spot, facing: facing, maxActionPoints: type.movementPoints, actionPoints: type.movementPoints,
                                  hitPoints: type.hitPoints, maxHitPoints: type.hitPoints, weaponID: type.defaultWeapon,
                                  ammunition: weapon?.ammunition ?? 0, frontArmour: armour(type.frontArmour), rearArmour: armour(type.rearArmour),
                                  firePoints: type.firePoints == 255 ? 255 : 3, equipment: [])
        combatant.group = group
        combatant.turnStart = spot
        combatant.experienceTotal = max(0, level) * Roster.pointsPerSkillLevel & 0xff
        store(combatant)
        happenings.append(.appeared(unit: combatant.id, cell: spot))
        return combatant.id
    }

    /// The record the unit creator fills (`0x477830`, called by `0x479cf0` with the slot -1): **the lowest of the 200 records whose hit points are 0** (stride 0x5b, `[record + 0x16]`), a map's dead leftovers and the units killed or taken off the map
    /// during the mission alike, a fallen soldier's too: the executable keeps nothing of him (the report's "Losses" is a counter, its "Best Units" list `0x47b1e0` skips every record without hit points, and the survivors are put back in the pool at the
    /// mission's end by `0x478e50`). The scan stops at the first free one; record 199 is never handed out (`cmp ebx, 0xc7`: the creator fails with -1 there).
    func freeRecord() -> Int? {
        let free = units.indices.first { !units[$0].isAlive } ?? units.count
        return free < Self.recordCount - 1 ? free : nil
    }

    /// Whether a unit just made screams as it comes (`GroundUnit`, `RoofUnit`): bit 0 of its figure slot (record byte +0x4b). The creator `0x477830` rebuilds every figure in the order of the records (`0x407aa0`, `0x406500`: the lowest
    /// free slot), and a new unit has the lowest free record, so its slot is its record's number.
    func screams(newUnit id: Int) -> Bool { (units[id].record ?? id) & 1 == 1 }

    /// The most records the executable has (`0x5229c4`, 200 of 91 bytes).
    static let recordCount = 200

    /// Puts a freshly made unit on its record: over a free one (the old unit no longer counts as a death of the mission, `countedDeaths`), or after the last.
    /// *Project bookkeeping:* a fallen squad soldier's record is kept in `overwrittenSoldiers`, because `Roster.finish` matches the report's soldiers with the roster's slots by order; the executable has no such list (its pool is separate).
    mutating func store(_ combatant: Combatant) {
        var combatant = combatant
        if combatant.record == nil { combatant.record = lowestFreeRecord() }
        if units.indices.contains(combatant.id) {
            if units[combatant.id].isHuman { overwrittenSoldiers[combatant.id] = units[combatant.id] }
            units[combatant.id] = combatant
            countedDeaths.remove(combatant.id)
        } else {
            units.append(combatant)
        }
        // `0x4759e0` fills the record: the fighting strength (`0x475120`: a twelfth of that byte, 3 at least) and, for a unit of the player's, a twelfth of it on top of the type's hit points, 15 at most (`0x475240`).
        let id = combatant.id
        if units[id].firePoints != 255 { units[id].firePoints = maxFirePoints(of: id) }
        if units[id].isHuman, let type = rules.unitTypes[units[id].typeID] {
            units[id].maxHitPoints = min(15, type.hitPoints + units[id].experienceTotal / Roster.pointsPerSkillLevel)
            units[id].hitPoints = units[id].maxHitPoints
        }
        // A new unit has no points until its side's next turn starts (`0x479f31`).
        units[id].actionPoints = 0
        // Placed, it turns to the nearest enemy in sight, else to the nearest one anywhere (`0x479fa7`, `0x479fc2`).
        autoTurn(id, to: nearestEnemyDirection(for: id, visibleOnly: true) ?? nearestEnemyDirection(for: id, visibleOnly: false))
    }

    // MARK: Using objects

    /// The cell a unit would use: the one in front of it, if nobody stands on it and its action points are a usable code. The rule is the executable's (`0x47a530`, which the hand cursor and the use button ask): a cell whose
    /// action points are 10...49 (the supply boxes, levers, doors and hatches the `Use` handlers test), except 32, which is never usable, and 33, a jammed door, which only a soldier with a Hydraulic Crowbar (equipment 17) can use.
    public func usableCell(for id: Int) -> GridPoint? {
        guard units.indices.contains(id), units[id].isAlive, let position = units[id].position else { return nil }
        let front = position &+ units[id].facing.delta
        guard contains(front), unit(at: front) == nil else { return nil }
        let points = Int(cellPoints[front.y * width + front.x])
        if points == Self.entryPoint { return units[id].equipment.contains(Loadout.Item.explosionPack) ? front : nil }   // the hand cursor's second rule (`0x47b410`): a cell of 70 and a soldier with the pack
        guard (10...49).contains(points), points != 32 else { return nil }
        if points == 33, !units[id].equipment.contains(Loadout.Item.crowbar) { return nil }
        return front
    }

    /// Stands a unit on a cell facing a way (headless pictures and tests).
    public mutating func place(_ id: Int, at cell: GridPoint, facing: Facing) { units[id].position = cell; units[id].facing = facing }

    /// Sets a cell's action points (headless pictures and tests; the game changes them through scripts and use).
    public mutating func setCellPoints(_ cell: GridPoint, to points: Int) { cellPoints[cell.y * width + cell.x] = UInt8(points) }

    /// The action points of an alien entry point (the tubes `OpenTube` opens) and what an explosion pack makes of it. The scripts of the "destroy the entry points" missions read 71 with `GetActPt`.
    public static let entryPoint = 70, destroyedEntryPoint = 71

    /// Uses the object in front of the unit for one action point; the script's `Use` handler does the rest.
    public mutating func use(_ id: Int) throws {
        guard phase == .playing else { throw Failure.wrongPhase }
        guard units.indices.contains(id), units[id].isHuman, side == .human else { throw Failure.notYourUnit(id) }
        // `ExecuteUse` looks at the cell in front in this order: a unit on it (a barrel, a case or a block is pushed, `0x46d530`), a mine (`0x46db80`), then the cell's own action points.
        // A machine (species 3) is not offered Use (`0x472570`); every other unit is, for a mine too.
        guard let position = units[id].position, rules.unitTypes[units[id].typeID]?.species != 3 else { throw Failure.nothingToUse }
        let front = position &+ units[id].facing.delta
        let pushes = canPush(from: front, facing: units[id].facing)
        let mined = mines.contains { $0.cell == front }
        let usable = usableCell(for: id)
        guard pushes || mined || usable != nil else { throw Failure.nothingToUse }
        guard units[id].actionPoints >= 1 else { throw AttackFailure.notEnoughActionPoints }
        units[id].actionPoints -= 1
        units[id].acted = true
        var generator = SystemRandomNumberGenerator()
        if pushes { pushThing(by: id, using: &generator) }
        if mined {
            mines.removeAll { $0.cell == front }
            eventLog.append("\(units[id].name) takes away a mine")
            happenings.append(.defused(cell: front))
        }
        guard let cell = usable else {
            fire(.use(x: front.x, y: front.y, cellPoints: Int(cellPoints[front.y * width + front.x])))
            resolveOutcome()
            return
        }
        if Int(cellPoints[cell.y * width + cell.x]) == Self.entryPoint {
            // `ExecuteUse` case 16 (`0x46e0bf`): the cell becomes 71, a fire object (`A_FIRE1`, drawn by `Battlefield.overlay`) stands on it, `explosion2.wav` and a fire explosion; the pack is not used up.
            cellPoints[cell.y * width + cell.x] = UInt8(Self.destroyedEntryPoint)
            happenings.append(.planted(unit: id, cell: cell))
            eventLog.append("\(units[id].name) blows up the entry point")
            soundCues.append("explosion2")
        }
        toggleDoor(at: cell)
        toggleLever(at: cell, by: id)
        openSupplyBox(at: cell, by: id, using: &generator)
        if (34...35).contains(Int(cellPoints[cell.y * width + cell.x])) { soundCues.append("lever") }
        fire(.use(x: cell.x, y: cell.y, cellPoints: Int(cellPoints[cell.y * width + cell.x])))
        resolveOutcome()
    }

    /// Using a door (cells 30...33; `ExecuteUse` sends all four to one case, which calls the door sequence `0x410a20` before the script's `Use` handler runs): an odd code (31 closed, 33 jammed closed) goes one down, the cell
    /// becomes terrain class 1 and its height 0 (the door is open); an even one goes one up, the cell becomes class 2 and its height rises by 3,200 (`0xc80`): the door is shut. The door's slide (the prop moves 100 a draw
    /// with the door sound `0x43`) is the figure stage's, drawn by `Battlefield.propDoorMesh`.
    mutating func toggleDoor(at cell: GridPoint) {
        let index = cell.y * width + cell.x
        guard (30...33).contains(Int(cellPoints[index])) else { return }
        doorSequence(at: cell)
    }

    /// `0x410a20`: the cell's action points are toggled by their lowest bit: odd (closed) goes down one, the type becomes 1 and the height 0, and the door slides open; even goes up one, the type becomes 2 and the height rises by 3,200, and the door slides shut.
    /// The slide is 10 draws (`0x410d01`: the two leaves 100 a draw) with the door sound `0x43`.
    mutating func doorSequence(at cell: GridPoint) {
        let index = cell.y * width + cell.x
        let code = cellPoints[index]
        let opening = code & 1 == 1
        if opening {
            cellPoints[index] = code &- 1
            setTerrain(at: cell, to: 1)
            if objectHeights.indices.contains(index) { objectHeights[index] = 0 }
        } else {
            cellPoints[index] = code &+ 1
            setTerrain(at: cell, to: 2)
            if objectHeights.indices.contains(index) { objectHeights[index] += 3200 }
        }
        happenings.append(.doorMoved(cell: cell, opening: opening))
    }

    /// Using a lever (36 up, 37 down; `ExecuteUse` cases 9 and 10, `0x46e046` and `0x46e084`) turns it the other way before the script's `Use` handler is asked, which then sees the new code (`_C_107`, `_C_115`, `_C_154`
    /// test both).
    /// The lever animation `0x416ad0` follows (a close-up from the soldier's cell, `FigureStage`'s `.lever` step), as a happening ahead of whatever the script's handler then does.
    mutating func toggleLever(at cell: GridPoint, by id: Int) {
        let index = cell.y * width + cell.x
        let down: Bool
        switch cellPoints[index] {
        case 36: cellPoints[index] = 37; down = true     // `0x46e046`: the handle turns -80 a draw
        case 37: cellPoints[index] = 36; down = false    // `0x46e084`: +80 a draw
        default: return
        }
        happenings.append(.levered(unit: id, cell: cell, down: down))
    }

    /// A supply box is a cell whose action points are 10...18 (`ExecuteUse` 0x46dc60, with the editor's list of codes): 10 is a random
    /// one of 11...13 (`rand(11, 3)`), 11 holds nothing, 12 refills the weapon's ammunition, 13 gives 50 equipment points, 14
    /// raises light and heavy weapon skill by one, 15 condition, 16 technical skill, 17 gives 20 points and 18 gives 10 (skills
    /// stop at 6); 38...42 hold items (absorber, crowbar, cooler, batteries, explosion pack: messages `E8`...`EC`). The messages are the sections `E0`...`E7` of `Events.txt` for 11...18 and `E8`...`EC` for 38...42 (the switch index is the code less 11).
    /// The box is used up: the cell's action points become 0.
    mutating func openSupplyBox<G: RandomNumberGenerator>(at cell: GridPoint, by id: Int, using generator: inout G) {
        let index = cell.y * width + cell.x
        var code = Int(cellPoints[index])
        guard (10...18).contains(code) || (38...42).contains(code) else { return }
        if code == 10 { code = Int.random(in: 11...13, using: &generator) }
        func raise(_ value: inout Int) { value = min(value + 1, 6) }
        let name = units[id].name
        switch code {
        case 12:
            let weapon = rules.weapons[units[id].weaponID]
            if units[id].ammunition != 255, let ammunition = weapon?.ammunition {
                units[id].ammunition = ammunition * (units[id].equipment.contains(Loadout.Item.ammoPack) ? 2 : 1)
            }
            eventLog.append("\(name) finds ammunition")
        case 13: equipmentPoints += 50; eventLog.append("\(name) finds 50 equipment points")
        case 14: raise(&units[id].skills.lightWeapon); raise(&units[id].skills.heavyWeapon); eventLog.append("\(name) trains with weapons")
        case 15: raise(&units[id].skills.condition); eventLog.append("\(name) gains condition")
        case 16: raise(&units[id].skills.technical); eventLog.append("\(name) gains technical skill")
        case 17: equipmentPoints += 20; eventLog.append("\(name) finds 20 equipment points")
        case 18: equipmentPoints += 10; eventLog.append("\(name) finds 10 equipment points")
        case 38: giveItem(Loadout.Item.absorber, to: id); units[id].absorberPoints = 4; eventLog.append("\(name) finds absorber armour")          // record +0x33 = 1, +0x3a = 4
        case 39: giveItem(Loadout.Item.crowbar, to: id); eventLog.append("\(name) finds a crowbar")                                             // +0x32
        case 40: giveItem(Loadout.Item.cooler, to: id); eventLog.append("\(name) finds a cooler")                                               // +0x34
        case 41: eventLog.append("\(name) finds batteries")                                                                                      // the executable only clears the box
        case 42: giveItem(Loadout.Item.explosionPack, to: id); eventLog.append("\(name) finds an explosion pack")                               // +0x2a
        default: eventLog.append("\(name) opens an empty box")
        }
        happenings.append(.found(unit: id, message: code <= 18 ? code - 11 : code - 30, cell: cell))
        cellPoints[index] = 0
    }

    private mutating func giveItem(_ item: Int, to id: Int) {
        if !units[id].equipment.contains(item) { units[id].equipment.append(item) }
    }

    // MARK: Outcome

    /// After a script's "next player" handler the game-control flags say who has won. Without a script the
    /// plain rules apply: lost when no human is left, won when no computer unit is.
    mutating func resolveOutcome() {
        guard phase == .playing else { return }
        if script != nil {
            if runtime.gameControl[4] == 1 { phase = .finished(.lost) } else if runtime.gameControl[0] == 1 { phase = .finished(.won) }
        } else {
            let humans = units.contains { $0.isAlive && $0.isHuman }
            let computer = units.contains { $0.isAlive && $0.owner == .computer }
            if !humans { phase = .finished(.lost) } else if !computer { phase = .finished(.won) }
        }
    }
}
