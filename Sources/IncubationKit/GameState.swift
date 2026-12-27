import Foundation

/// A map cell as a column/row pair. Row 0 is the bottom of the top-down view (see `Battlefield`).
public typealias GridPoint = SIMD2<Int>

/// One of the eight directions a unit can face. `north` is towards larger rows (up the screen).
public enum Facing: Int, CaseIterable, Sendable, Codable {
    case north, northEast, east, southEast, south, southWest, west, northWest

    /// The executable's numbering of directions, the one of the neighbour function `0x4308c0` and of a unit's facing byte (+0x46, which the walk `0x46e75f` sets to the direction of its step): 0 north (y + 1), 1 west, 2 south, 3 east,
    /// 4 south-east, 5 north-west, 6 north-east, 7 south-west. The map's units start with such a code (+70).
    public static let engineOrder: [Facing] = [.north, .west, .south, .east, .southEast, .northWest, .northEast, .southWest]

    public init?(engineCode: Int) {
        guard Self.engineOrder.indices.contains(engineCode) else { return nil }
        self = Self.engineOrder[engineCode]
    }

    public var delta: GridPoint {
        switch self {
        case .north: GridPoint(0, 1)
        case .northEast: GridPoint(1, 1)
        case .east: GridPoint(1, 0)
        case .southEast: GridPoint(1, -1)
        case .south: GridPoint(0, -1)
        case .southWest: GridPoint(-1, -1)
        case .west: GridPoint(-1, 0)
        case .northWest: GridPoint(-1, 1)
        }
    }

    /// The facing for a single step, nil when `delta` is not one of the eight neighbours.
    public init?(delta: GridPoint) {
        guard let match = Self.allCases.first(where: { $0.delta == delta }) else { return nil }
        self = match
    }

    public func turned(by steps: Int) -> Facing {
        Facing(rawValue: ((rawValue + steps) % 8 + 8) % 8)!
    }
}

/// The rules of a mission, playable without drawing it: who stands where, deployment, orders and action points, combat, the mission's scripts and the computer's turn.
///
/// Movement is the executable's move map (`MoveMap`): a step forward or sideways costs one action point and a diagonal one two; the terrain's *delay* (`Info.lcl`: 0 for open ground, 1 for debris, 255 for the classes nothing
/// can enter) is added to the cost of entering a cell; units block each other's cells; a diagonal step needs its two corner cells free; turning costs nothing.
public struct GameState: Sendable {
    public enum Outcome: Sendable, Equatable, Codable { case won, lost }

    public enum Phase: Sendable, Equatable, Codable {
        /// The squad is being placed on the deployment cells.
        case deployment
        case playing
        /// The mission is over: the script's win or lose condition came true.
        case finished(Outcome)
    }

    public enum Side: Sendable, Equatable, Codable { case human, computer }

    /// What steers a computer unit: its order (0 hunts, 8 waits, ...), the order's argument, the order and argument it takes when it is seen or its count runs out, and the flag
    /// the move and attack steps set (`+0x39`) that makes the order end the unit's turn.
    public struct AIOrders: Sendable, Equatable, Codable {
        public var order = 0, arg = 0, alertOrder = 0, alertArg = 0
        public var acted = false
    }

    public struct Combatant: Sendable, Equatable, Identifiable, Codable {
        /// Position in `GameState.units`.
        public let id: Int
        public internal(set) var name: String
        public let typeID: Int
        public internal(set) var owner: LevelMap.Owner
        /// nil while a squad member has not been deployed.
        public var position: GridPoint?
        public var facing: Facing
        /// Action points a unit gets at the start of each turn (its movement points).
        public internal(set) var maxActionPoints: Int
        public var actionPoints: Int
        public var hitPoints: Int
        public internal(set) var maxHitPoints: Int
        /// An id of `GameRules.weapons`.
        public var weaponID: Int
        /// Rounds left; 255 for natural weapons (claws).
        public var ammunition: Int
        public var frontArmour: Int
        public var rearArmour: Int
        /// The unit record's "fire points" (fighting strength): units with 0 or 1 take extra damage.
        public var firePoints: Int
        /// Ids of `GameRules.equipment` carried.
        public var equipment: [Int]
        /// The AI group (record byte +78): scripts count and test units by it. 0 for none.
        public var group: Int = 0
        /// The cell the unit stood on when its own side's turn last began (bytes `+0x51`/`+0x52`, stored by `0x478230` for every living unit of the side, and by the unit creator): the Spore Cannon (weapon special 6) aims at it, not at where the unit stands now.
        public internal(set) var turnStart: GridPoint?
        /// The unit's voice (record byte +0x55, 1...12; `Speech`): nil when none was set, as in a save from before voices.
        public var voice: Int?
        /// The computer unit's AI order (record bytes +0x47...+0x4a, `ComputerTurn`); nil for a soldier (and in saves from before the orders were played).
        public internal(set) var ai: AIOrders?
        public var orders: AIOrders { get { ai ?? AIOrders() } set { ai = newValue } }
        /// False for an alien that waits to be seen (orders 5, 6 and 8): setting it true gives the unit the order its alert byte names (`0x47a810`), false makes it wait.
        public internal(set) var awake: Bool {
            get { !GameState.waitingOrders.contains(orders.order) }
            set {
                if newValue { if !awake { orders.order = orders.alertOrder; orders.arg = orders.alertArg } }
                else { orders.order = 8 }
            }
        }
        /// Skill levels, which the supply boxes raise (to at most 6).
        public internal(set) var skills = Skills()
        /// Enemies this soldier has put out of action in the mission, and the experience they carried (`SetUnitInfo`'s experience column).
        public internal(set) var kills = 0
        public internal(set) var experience = 0
        /// The soldier's experience score (record byte +0x17, "Exp" in the Unit Menu: 17 for Bratt, 12 for the others at the start of a campaign), which a kill raises by `GameState.experienceGain` up to 144 (`0x47b100`).
        public internal(set) var experienceTotal = 12
        /// The soldier's commendations (record byte +0x38), drawn as ribbons by the gauge.
        public internal(set) var commendations = 0
        /// The skill points the soldier brought into the mission, in the code's units (the byte at +0x18 of his record counts them: experience adds to it, and every 6 of it is a skill level for the message).
        public internal(set) var skillBase = 0
        /// A soldier the map placed (`_C_102`'s Casso) who joins the squad for good when the mission is won (`LevelMap.Unit.joinsSquad`).
        public internal(set) var joinsSquad = false
        /// Whether the soldier came from the map rather than the campaign's squad.
        public internal(set) var fromMap = false
        /// The unit's movement points before equipment and fighting strength change them; nil means
        /// `maxActionPoints` as created.
        public var movementBase: Int?
        /// Defense mode: the unit fires at opponents that come into range in front of it during the computer's turn.
        public var defending = false
        /// Paralysed (the state byte +0x41 = 5, set with the action points at 0 by `0x46cc80` when a paralysing strike lands on a unit without a damage absorber): the blue ring (`mp.LIB` 54) is drawn beside it. The state ends, with the points
        /// refreshed, when the unit's own side's next turn starts (`0x4781c0` -> `0x4759b0`), so a hit on the opponent's turn is wasted.
        public internal(set) var paralysed = false
        /// The place in the order the owner's defenders fire in (`0x478500` counts them up as they go into defence, the byte at +0x59; 0 for none): reaction fire (`0x46cca0`) takes the units in this order.
        public internal(set) var defenceOrder = 0
        /// Rested last turn: one more action point this turn.
        public var rested = false
        /// The unit's state byte +0x39 is not 0: it has moved, shot, defended, taken a stimulant, healed, rested, used something or jumped this turn (`0x472ec9`, `0x473220`, `0x473345`, `0x473357`, `0x4733f3`, `0x473483`,
        /// `0x47355f`, `0x47304a`; cleared when its turn starts, `0x4759bc`). Rest, the one action that asks, needs it to be 0.
        public internal(set) var acted = false
        /// The weapon's heat (unit record byte +0x3e): one more with every shot up to the weapon's heat limit (`SetWeaponInfo`, 255 for none), one or two fewer each turn.
        public internal(set) var heat = 0
        /// The status byte +0x40 (the weapon's trouble): 2 jammed, 5 damaged, set by the roll of a weapon fired at its heat limit (`0x46d1b0`); it counts down at the start of the owner's turns (5, 4, 3, 0; 2, 1, 0) and while it is not 0 the
        /// unit cannot fire (`0x46b635`) or go into defence (`0x4753e0`); the cell overlay shows sprite 50 (the red slashed circle).
        public internal(set) var weaponStatus = 0
        /// What a damage absorber has left (record byte +0x3a): each hit that would do damage is taken instead (`0x46bd8a`) and uses one up; found in a box with 4.
        public internal(set) var absorberPoints = 0

        public var isAlive: Bool { hitPoints > 0 }
        public var isHuman: Bool { if case .human = owner { true } else { false } }
        /// A soldier record of the map with 0 hit points that the squad from the pool leaves free (`GameState.init`): it keeps its place in the list but is no soldier.
        public internal(set) var freeRecord = false
        /// The unit record the executable would hold this unit in (its place in the unit list): the map's units have their own, a soldier from the pool takes one when he is put on the map. nil until then.
        public internal(set) var record: Int?
    }

    /// Sets a unit's weapon state directly (for headless pictures and tests).
    /// Gives the soldiers of the squad their commendations from the roster (in the order of the squad).
    public mutating func setCommendations(_ counts: [Int]) {
        for (slot, soldier) in rosterSquad.enumerated() where slot < counts.count { units[soldier.id].commendations = counts[slot] }
    }

    /// Gives the soldiers of the squad their experience scores from the roster (in the order of the squad).
    public mutating func setExperience(_ totals: [Int]) {
        for (slot, soldier) in rosterSquad.enumerated() where slot < totals.count {
            let was = maxFirePoints(of: soldier.id)
            units[soldier.id].experienceTotal = totals[slot]
            // His hit points are the type's plus a twelfth of the experience, 15 at most (`0x475240`; the refresh `0x4759e0` writes them when he goes back into the pool).
            if let type = rules.unitTypes[units[soldier.id].typeID] {
                let full = min(15, type.hitPoints + totals[slot] / Roster.pointsPerSkillLevel)
                if units[soldier.id].hitPoints == units[soldier.id].maxHitPoints { units[soldier.id].hitPoints = full }
                units[soldier.id].maxHitPoints = full
            }
            // A soldier at full fighting strength starts a mission at his (higher) maximum.
            if units[soldier.id].firePoints == was { units[soldier.id].firePoints = maxFirePoints(of: soldier.id) }
        }
    }

    public mutating func setWeaponState(of id: Int, heat: Int? = nil, ammunition: Int? = nil) {
        guard units.indices.contains(id) else { return }
        if let heat { units[id].heat = heat }
        if let ammunition { units[id].ammunition = ammunition }
    }

    public enum Failure: Error, Equatable, CustomStringConvertible {
        case inEnergyField
        case wrongPhase
        case unknownUnit(Int)
        case notDeploymentCell(GridPoint)
        case occupied(GridPoint)
        case notAllDeployed
        case unreachable(GridPoint)
        case notYourUnit(Int)
        case nothingToUse

        public var description: String {
            switch self {
            case .inEnergyField: "the unit is in an energy field and cannot move"
            case .wrongPhase: "not possible in this phase"
            case .unknownUnit(let id): "no unit \(id)"
            case .notDeploymentCell(let p): "(\(p.x), \(p.y)) is not a deployment cell"
            case .occupied(let p): "(\(p.x), \(p.y)) is occupied"
            case .notAllDeployed: "place the whole squad first"
            case .unreachable(let p): "(\(p.x), \(p.y)) cannot be reached with the action points left"
            case .notYourUnit(let id): "unit \(id) is not on the human side"
            case .nothingToUse: "nothing to use in front of the unit"
            }
        }
    }

    public let width: Int
    public let height: Int
    /// The highest the camera's eye may stand (`[0x4fd0f4]`, from the level file).
    public let cameraHeight: Float
    public let rules: GameRules
    public let missionID: String
    public let deploymentCells: [GridPoint]
    /// The terrain class of every cell, row-major. Scripts change it (opening doors and tubes).
    public internal(set) var terrain: [UInt8]
    /// Every cell's action points: the numbers scripts read and write for mission state, and that tell which
    /// cells can be used.
    public internal(set) var cellPoints: [UInt8]
    /// The cells that held a supply box when the mission began (action points 10...18, or 38...42 for an item): the box stays in the picture after it is opened, its cell then reading 0.
    public let supplyBoxCells: [GridPoint]
    /// The map's props (see `LevelMap.Prop`): the supply crates and ammunition boxes are drawn from these.
    public let props: [LevelMap.Prop]
    /// The height table of the map (`LevelMap.objectHeights`), empty when it has none.
    /// The height of the obstacle in each cell (the cell's object word; `SetHeight` changes it). Empty when the map has no table.
    var objectHeights: [Int]
    /// The action points the computer's units began its turn with (the progress bar's reference).
    var progressBaseline: [Int] = []
    /// The object word of a cell (diagnostics).
    /// The countdown of `0x478386`...`0x4783b4` at the start of the owner's turn: 1 -> 0, 2 -> 1, 3 -> 0, 4 -> 3, 5 -> 4.
    static func nextWeaponStatus(_ status: Int) -> Int { [0: 0, 1: 0, 2: 1, 3: 0, 4: 3, 5: 4][status] ?? 0 }
    public mutating func debugMove(_ unit: Int, to cell: GridPoint) { if units.indices.contains(unit) { units[unit].position = cell } }
    public func debugLine(_ soldier: Int, _ alien: Int) -> String {
        guard let from = units[soldier].position, let to = units[alien].position else { return "" }
        var text = "soldier top \(topHeight(of: units[soldier])) alien top \(topHeight(of: units[alien])) floors \(floorHeight(at: from)) \(floorHeight(at: to))\n"
        text += "canSee \(canSee(soldier, alien)) unseen \(unseenUnits.contains(alien)) cover \(shotCover(attacker: soldier, target: alien)) preview \(attackPreview(attacker: soldier, target: alien).map { "\($0.hitChance)%" } ?? "none")"
        for c in debugCellsBetween(from, to) { text += "\n  passes \(c.x) \(c.y) height \(obstacleHeight(at: c))" }
        return text
    }
    /// Headless pictures: a unit takes a weapon with plenty of ammunition and action points, cool.
    public mutating func debugArm(_ unit: Int, weapon: Int) { if units.indices.contains(unit) { units[unit].weaponID = weapon; units[unit].ammunition = 50; units[unit].actionPoints = 50; units[unit].heat = 0 } }
    public mutating func debugSetHitPoints(_ points: Int, of unit: Int) { if units.indices.contains(unit) { units[unit].hitPoints = points } }
    /// The height of a wall cell's object (the record's word +1), in world units; nil for a cell a unit can be on, whose floor is that height already, and for a word that is no height. An alien entry point's grate is a wall, and on the multi-level maps it
    /// stands on an upper deck (13,599 in `_C_115` "Under-city"), far above the floor the scenery has there.
    public func wallHeight(at cell: GridPoint) -> Float? {
        guard contains(cell), !isPassableTerrain(cell) else { return nil }
        let word = debugObjectWord(at: cell)
        return word != -1 && abs(word) <= 64000 ? Float(word) : nil
    }
    public func debugObjectWord(at cell: GridPoint) -> Int { objectHeights.indices.contains(cell.y * width + cell.x) ? objectHeights[cell.y * width + cell.x] : -1 }
    public internal(set) var units: [Combatant]
    public internal(set) var phase: Phase = .deployment
    public internal(set) var side: Side = .human
    public internal(set) var turn = 1
    /// The original's difficulty setting (0, 1 or 2) widens every damage roll's top by that much; the executable starts at 0 (`0x4601a8`),
    /// where the undo buttons show.
    public var difficulty = 0
    let script: MissionScript?
    /// The cell of the model each `FootBridge2` code drops (`LevelMap.footBridge2Prop`), found once from the map (the cells' action points change as the bridges fall).
    let footBridge2Models: [Int: GridPoint]
    /// The unit types the script will put on the map later.
    public var scriptedUnitTypes: Set<Int> { (script?.createdUnitTypes ?? []).union([Self.squeeTherTypeID, Self.spiderTypeID, Self.decTherTypeID]) }   // a Squee'Coo's hits make a Squee'Ther and a Tr'Yn brings forth Dec'Thers (`Specials.swift`), a weapon a Spider (`Placements.swift`)
    var runtime = ScriptRuntime()
    /// The mission's turn limit (`SetTurnControl`), for the counter at the top; nil without one.
    public var turnLimit: Int? { runtime.turnLimit }
    /// What happened, in order: moves of the computer, script messages. The interface reads from here.
    public internal(set) var eventLog: [String] = []
    /// The mines laid and the energy fields up (`Placements.swift`).
    /// A piece of land that `GrowingLand` has grown: the cell and the model (`L022EH00.3DI`) the play view stands on it.
    public struct Growth: Sendable, Equatable, Codable { public var cell: GridPoint; public var model: String }
    public internal(set) var growths: [Growth] = []
    /// The holes `GroundUnit` opened (the cell it came out of): the play view stands the model `L110EX00.3DI` there (`Battlefield.holeMesh`).
    public internal(set) var holes: [GridPoint] = []
    public internal(set) var mines: [Mine] = []
    /// The cells on fire (`Placements.swift`).
    public internal(set) var fires: [Fire] = []
    /// The warning lights the script made (`CreateBGB` type 2, `Blob_CreateWarningLight` `0x42a4c0`).
    public internal(set) var beacons: [Beacon] = []
    /// A rotating warning light: the model `A_FLIGHT.3DI` (a lamp with a flat beam 2,400 long) as an endless blob (type 0x29, `0x41e55a`) that turns its vertical angle by `512 / divisor` of 4096 each tick, the divisor being 5 or -5 by a coin
    /// (`0x42a4c0`): 102 or -102 a tick, a round in two seconds at 20 ticks a second. `position` is the script's numbers times 16 (x, height, y).
    public struct Beacon: Sendable, Equatable, Codable { public var position: SIMD3<Float>; public var step: Int }
    public internal(set) var fields: [EnergyField] = []
    /// The glows `SetGroundFire` scattered (`Glows.swift`).
    public internal(set) var glows: [Glow] = []
    /// Names of sound files (`Waves/<name>.wav`) the rules want heard, in order; the UI drains them. The names are the ones the
    /// executable loads for the matching sequences (`door.wav`, `tube.wav`, `platform.wav`, `lever.wav`...).
    public internal(set) var soundCues: [String] = []
    /// The cells whose model a script swung open (`OpenTube`, `OpenPlantTube`, `OpenFrontDoor`): drawn open although the cell stays a wall.
    public internal(set) var openedProps: Set<GridPoint> = []
    /// The first moving part's turn about x (the record word +0x26, 4096 to a turn) of each prop that starts with one: the drawbridge stands raised (960) until `Bridge` lowers it (0) and raises it again (`0x410da0`).
    public internal(set) var bridgeTurns: [GridPoint: Int] = [:]
    /// The first moving part's turn about the vertical (the record word +0x2a) of each prop that stores one or was given one: a laser tower's emitter head, 0 with its barrier on, 2048 (turned away) with it off (`Barrier`).
    public internal(set) var headTurns: [GridPoint: Int] = [:]
    /// What happened to the units, in order, for an interface to play back: it sees the state after the fact
    /// and from here learns the way there.
    public internal(set) var happenings: [Happening] = []

    /// A unit a laser barrier kills, and the cell it stands on.
    public struct BarrierVictim: Sendable, Equatable { public var unit: Int; public var cell: GridPoint }

    public enum DamageNumber: Sendable, Equatable {
        case missed, nothing, paralyzed
        case points(Int)
    }

    /// A falling bomb of `ParaBombs`: the cell it lands on and the ticks it waits before it starts (`rand(0, 200)`).
    public struct BombDrop: Sendable, Equatable { public var cell: GridPoint; public var delay: Int }

    public enum Happening: Sendable, Equatable {
        /// A unit walked along `path`: the cells it entered, in order, ending at its destination.
        case moved(unit: Int, path: [GridPoint])
        /// A unit flew from one cell to another with the jet pack (`GameState.jump`).
        case jumped(unit: Int, from: GridPoint, to: GridPoint)
        /// A shot (or a blow, when `melee`); `hit` and `killed` tell how it ended, `experience` the points its kill gave the soldier, `levels` the skill levels they raised (every 6 points of the soldier's skill points make one, `0x46c221`).
        case shot(attacker: Int, target: Int, hit: Bool, killed: Bool, melee: Bool, weapon: Int = 0, experience: Int = 0, levels: Int = 0)
        /// A unit's weapon ran out of ammunition (`hot` false) or reached its heat limit (`hot` true): the game stops to show it (text 7 "Out of ammo!", 6 "Weapon runs hot!").
        case weaponAlert(unit: Int, hot: Bool)
        /// A weapon fired at its heat limit failed (`0x46d1b0` -> the effect sequence `0x40f420`): kind 1 "Technical problems with weapon", 2 "Weapon jammed", 3 "Weapon damaged".
        case malfunction(unit: Int, kind: Int)
        /// The `shot` that follows is reaction fire (`0x46cca0`, called with the attack's flag 1): only those shots get the cinematic camera (`0x40bd70`'s fifth argument).
        case defenceFire(unit: Int)
        /// `OpenTube`, `OpenPlantTube` or `OpenFrontDoor` swung the model of a cell open (19 draws; a tube also plays `air_current.wav` at the tenth) without changing the cell.
        /// `sound` is the file the opening plays: `OpenTube` and `OpenFrontDoor` `tube.wav` (`0x410fe0`, `0x4113a3`), `OpenPlantTube` `planttube.wav` (`0x411215`).
        case opened(cell: GridPoint, tube: Bool, sound: String)
        /// `CrushWall` (`0x415c70`): the wall of the command at `cell` sinks away in a cloud over each of the `cells` it covered, `crushwall.wav`.
        case crushedWall(cell: GridPoint, cells: [GridPoint])
        /// `Bridge` (`0x410da0`) turned the drawbridge's parts for 80 draws, 12 words a draw (the second part the other way): the first part's word went from `from` to `to`.
        case bridgeMoved(cell: GridPoint, from: Int, to: Int)
        /// The door sequence `0x410a20` slid a door open or shut: 10 draws with the door sound.
        case doorMoved(cell: GridPoint, opening: Bool)
        /// The cells the shot just listed set burning (the Flame Throwers; those not burning before). The executable lights them when the flames have flown (`0x40d927`, `0x40d93d`, after the wait at `0x40d4aa`).
        case ignited(cells: [GridPoint], mines: [GridPoint] = [])
        /// A unit's hit points were raised by first aid (`0x40fd18`): by how many. The game shows the message and circles the camera round it.
        case healed(unit: Int, amount: Int)
        /// A soldier stood on a poison cell when the battle began (`ExecutePoision` `0x4706a0`, the effect `0x40f8f0`): the camera circles him in a ring of skulls and the message says his fighting power is reduced.
        case poisoned(unit: Int)
        /// The script's `MoveWorld` (`0x40f230`): the scenery slides by `step` (x, height, depth) a draw for `frames` draws while the units stand, the camera looking from `eye` at `target` (in the scenery's own places).
        case moveWorld(eye: SIMD3<Float>, target: SIMD3<Float>, frames: Int, step: SIMD3<Float>)
        /// A unit opened a box (`ExecuteUse` 0x46dc60): the window of `Events.txt` section `E<message>` ("Examine... Found ...") shows while the lid opens.
        case found(unit: Int, message: Int, cell: GridPoint)
        /// A unit pulled a lever (`ExecuteUse` cases 9 and 10, the lever animation `0x416ad0`): the camera glides to a view of the lever from the soldier's cell, the lever sounds, and the camera glides back before the script's handler plays.
        case levered(unit: Int, cell: GridPoint, down: Bool)
        /// A soldier planted an explosion pack on an alien entry point (`ExecuteUse` case 70, `0x46e0bf`): the cell becomes 71 "destroyed", `explosion2.wav` plays and a fire explosion fills the cell (`0x416cf0`).
        case planted(unit: Int, cell: GridPoint)
        /// A laser tower's head turns (`0x413653`, `0x413670`): the prop on `cell` shows its first part at `angle` from here on.
        case headTurned(cell: GridPoint, angle: Int)
        /// A laser tower fired (`0x413560`, the beam `0x428990`): the beam of flares and pieces along `length` cells from the tower in `direction`, and in the same frame the death of every unit it crosses (they have no `hurt` of their own).
        case barrierBeam(tower: GridPoint, direction: Int, length: Int, victims: [BarrierVictim])
        /// A platform slid (`Platform`, `0x412a00`): the model that stood on `origin` at the start now moves `distance` cells by `step` (it was on `centre` before), carrying the units `carried` and the ground objects (mines, shields, fires) that now stand on the cells `objects`, at 320 units a draw.
        case platform(origin: GridPoint, centre: GridPoint, step: GridPoint, distance: Int, carried: [Int], objects: [GridPoint])
        /// An elevator ran (`Elevator`, `0x4125d0`): the cell's height changed by `delta`, with its model, the unit and the ground object on it, 800 a draw.
        case elevator(cell: GridPoint, delta: Int)
        /// A footbridge fell (`FootBridge`, `0x414a70`): the bridge model on `centre` drops and tilts for `frames` draws and the `units` on its nine cells fall with it, the camera on the model (they are dead in the state; nothing burns).
        case bridgeFall(centre: GridPoint, frames: Int, units: [Int])
        /// The script's `ParaBombs` (`0x470790`: `0x415e90` the bomber's flight with the camera on it (`camera` is the script's sixth number: 0 or 1 the eye's height), `0x4160f0` places the bombs, `0x470803`... the mines): the bombs fall from the sky over the cells while the camera watches the first of them from the map's corner, each landing crushes and throws debris. `mines` are the cells the script's last loop (`0x470803`) lays mines on after the bombs: the picture shows them only when the sequence is over.
        case paraBombs(drops: [BombDrop], camera: Int, mines: [GridPoint])
        /// A ParaBomb's blast (weapon 36, `ExecuteBomb`): the shock wave and the fire explosion.
        case blast(cell: GridPoint)
        /// A barrel (special 12) blew up on `cell` (the kill dispatcher, `0x40db08`...`0x40dc50`: `0x429700` throws the barrel's own model `model` up, spinning, for 10 draws, `0x429a80` makes the fire explosion, and the explosion sound plays).
        case exploded(unit: Int, cell: GridPoint, model: String)
        /// The script put a unit on the map (`InsertUnit`, `0x479cf0`): the picture shows it when this point of the script's sequence is played (after the door and the tube that were opened before it), not when the state has it.
        case appeared(unit: Int, cell: GridPoint)
        /// `GroundUnit` (`0x411fb0`): the alien that `appeared` on `spot` comes up out of the hole on `hole`: it rises there for 8 draws, then arcs to its cell in 6, the camera on it (`FigureStage`); `body` is its type's body height; `screams`: the executable plays the scream first and waits 4 draws only for a unit whose figure slot is odd (bit 0 of record byte +0x4b), see `FigureStage`.
        case rose(unit: Int, hole: GridPoint, spot: GridPoint, body: Float, screams: Bool)
        /// `RoofUnit` (`0x411b00`): the alien that `appeared` on `cell` breaks through the roof at `height` (the script's number x 1,600) and falls to its cell, the camera on it; `screams` as for `rose`.
        case fell(unit: Int, cell: GridPoint, height: Float, screams: Bool)
        /// A computer unit the squad could not see stood on `cell` before the move that follows: if the move ends in sight (an alien that walks into a soldier's defence fire) the picture needs to know where the unit came from, as it has no figure for a unit it never drew.
        case stood(unit: Int, cell: GridPoint)
        /// A computer unit ends its turn facing the nearest soldier (`0x40b380`).
        case turned(unit: Int, facing: Facing)
        /// The Use button pushed a barrel, a case or a block (`0x46d530`): `unit` rolls from `from` over the cells of `path` (a cell a time, four draws each, `bomber.wav` looping, dust behind it), the soldier `pusher` watching it from his cell; with `fell` the last cell is a hole and it falls out of sight.
        case pushed(unit: Int, pusher: Int, from: GridPoint, path: [GridPoint], fell: Bool)
        /// A mine was taken up with *Use* (`PlayDestroyMineSequence`, `0x416de0`): the puffs of `0x429d40`.
        case defused(cell: GridPoint)
        /// The cells of the units an area weapon draws its shot at one by one, hit or missed: the Plasma Gun's bolts and blasts (`0x40cf65`, `0x40d590`) and the Rapid Fire burst's rounds (`0x40d269`), in the order of the map. Follows the `shot` it belongs to.
        case volley(cells: [GridPoint])
        /// A unit beside the aim was hit by an area weapon's blast (the shot itself is the `shot` before it).
        case hurt(unit: Int, killed: Bool, weapon: Int)
        /// The word the game floats up from a cell after a shot (`0x40c549`...: every cell the attack marked with a result 0x5a...0x5d shows one): "Missed", the damage, a "0" for a hit that did nothing,
        /// "Paralyzed"; a kill shows none. Follows the `shot` it belongs to.
        case damageNumber(cell: GridPoint, kind: DamageNumber)
        /// A script moved the camera (`MoveCamera`, `MovePosition`, `MoveTarget`: `0x40eee0`): the eye and the point looked at in world units (x, up, z), either nil to keep what the camera has.
        case camera(eye: SIMD3<Float>?, target: SIMD3<Float>?)
        /// `RotatingCamera` (`0x40ff30`): the camera glides to 3,200 beside `center` and `height` above it, circles it for 40 draws, and glides back to where it was.
        case cameraCircle(center: SIMD3<Float>, height: Float)
        /// The Plasma Gun's second mode put a shield on a cell (`0x42fb90`) and the sparks fly (`0x4294e0`).
        case shielded(cell: GridPoint)
        /// The computer's progress bar (`0x47da00`, called back by `AISystemControl` `0x409940`): `done` of the player's `total` living units have used some of their points (`0x477fb0`: the points differ from the allowance). Made at the start of the
        /// computer's turn, each time a unit's points run out in a sweep and for each unit the closing loop ends; the bar shows 1 + 21 * done / total of its 22 cells.
        case progress(done: Int, total: Int)
        /// A glow burst (`0x4157b0`, at a turn start): the sparks and `gfire.wav` on `cell`, the camera to it (to the first of the `victims`, units caught in the burst, unless `first`), then each victim's death (the `hurt` that follows).
        case glowBurst(cell: GridPoint, victims: [Int], first: Bool, offset: SIMD2<Float>)
        /// A Squee'Coo hit down to 5 hit points or fewer was taken off the map (`0x46f210`, kind 4): the unit that follows (`appeared`) stands on its cell as a Squee'Ther.
        case transformed(unit: Int, cell: GridPoint)
    }

    /// The unit type of the squad leader, Sergeant Bratt, whose death fails the mission (`HeroKilled`).
    public static let heroTypeID = 23

    /// The default squad: the first human unit types, one per deployment cell (at most four). The real
    /// game takes the squad from the campaign roster, which is not in the data.
    public static func defaultSquad(for map: LevelMap, rules: GameRules) -> [Int] {
        // Missions that place their own humans need no squad; otherwise Bratt leads, followed by soldiers.
        // A map whose own soldiers stand on its deployment cells (the squad of that mission, e.g. `_C_118`) needs none; a map whose own human stands elsewhere (`_C_101`: one soldier by himself, three cells to deploy on) still takes the squad (the user's report of the real game).
        let ownSquad = map.units.contains { unit in
            guard case .human = unit.owner else { return false }
            return map.deploymentCells.contains { $0.x == unit.x && $0.y == unit.y }
        }
        guard !ownSquad else { return [] }
        let soldiers = rules.unitTypes.values.filter { $0.player <= 3 && $0.name.hasPrefix("Human Soldier") }.map(\.id).sorted()
        let leader = rules.unitTypes[heroTypeID] != nil ? [heroTypeID] : []
        return Array((leader + soldiers).prefix(min(map.deploymentCells.count, 4)))
    }

    /// Starts a mission: the map's own units (aliens, scenery) in place and `squad` (unit type ids) waiting
    /// to be deployed.
    public init(map: LevelMap, rules: GameRules, squad: [Int]? = nil, loadouts: [Loadout]? = nil, names: [String]? = nil, skills: [Skills]? = nil, skillPoints: [Int]? = nil, script: MissionScript? = nil) {
        self.width = map.width
        self.height = map.height
        self.cameraHeight = Float(map.cameraHeight)
        self.rules = rules
        self.missionID = map.id
        self.deploymentCells = map.deploymentCells
        self.terrain = map.cells.map(\.terrainClass)
        self.cellPoints = map.cells.map(\.actionPoints)
        self.props = map.props
        self.bridgeTurns = Dictionary(map.props.filter { $0.partTurns[0] != 0 }.map { ($0.cell, $0.partTurns[0]) }, uniquingKeysWith: { first, _ in first })
        self.headTurns = Dictionary(map.props.filter { $0.partYaw != 0 }.map { ($0.cell, $0.partYaw) }, uniquingKeysWith: { first, _ in first })
        self.supplyBoxCells = map.cells.enumerated().filter { (10...18).contains(Int($0.element.actionPoints)) || (38...42).contains(Int($0.element.actionPoints)) }
            .map { GridPoint($0.offset % map.width, $0.offset / map.width) }
        self.objectHeights = map.objectHeights
        self.script = script
        self.footBridge2Models = Dictionary(uniqueKeysWithValues: Set((script?.allActions ?? []).filter { $0.name == "FootBridge2" }.compactMap { $0.number(at: 0) }).compactMap { code in map.footBridge2Prop(code: code).map { (code, $0.cell) } })

        var units: [Combatant] = []
        for unit in map.units {
            let type = rules.unitTypes[unit.typeID]
            let hitPoints = unit.hitPoints > 0 ? unit.hitPoints : (type?.hitPoints ?? 1)
            // A computer unit whose record says 0 hit points is dead already: a screenshot of the first mission's overview shows 9 of its 13 aliens, the missing ones being the three with 0 (and the one the view cuts off).
            // It keeps its place in the list (the cells and the scripts name units by index) but is not on the field.
            // A soldier record with 0 hit points that stands off the deployment cells is a leftover of the map (`_C_101`: one "Human Soldier (1)" at (4, 12) beside three red cells): the real game has no fourth soldier there (user's report), so he is left out (he is the map's last record, so no unit's index moves). The ones on the red cells are the squad's places.
            var placeholder = false
            if case .human = unit.owner, unit.hitPoints == 0, !map.deploymentCells.contains(where: { $0.x == unit.x && $0.y == unit.y }) { placeholder = true }
            if placeholder { continue }
            // A record of 0 hit points is a free one in the executable (the unit creator takes the first, `0x477830`): when a squad is given (a campaign's pool, empty or not) a soldier of the map standing on a red cell with 0 is not on the
            // field either (`_C_104`, the Portal: six of them, the squad deploys by hand). It keeps its record (the scripts count by index) like a computer unit that is dead at the start. Without a squad they stand in for one.
            // The scenery is no different (owner 252: barrels, cases, concrete blocks): of the 166 such records in the campaign maps 144 have hit points and a cell that names them, the other 21 have 0 and no cell (one, `_C_123`'s barrel at (19, 18),
            // lies under a live Ee'Ther whose cell names the Ee'Ther), and the user's real game has no barrel on the door of `_C_120` (17, 12), where one of them is recorded.
            var leftover = (unit.owner == .computer || unit.owner == .equipment) && unit.hitPoints == 0
            if case .human = unit.owner, unit.hitPoints == 0, squad != nil { leftover = true }
            let deadAtStart = leftover
            units.append(Combatant(id: units.count, name: unit.name, typeID: unit.typeID, owner: unit.owner, position: deadAtStart ? nil : GridPoint(unit.x, unit.y),
                                   facing: Facing(engineCode: unit.facingCode) ?? .north, maxActionPoints: unit.movementPoints, actionPoints: unit.movementPoints,
                                   hitPoints: deadAtStart ? 0 : hitPoints, maxHitPoints: hitPoints, weaponID: unit.weapon, ammunition: unit.ammunition,
                                   frontArmour: unit.frontArmour, rearArmour: unit.rearArmour, firePoints: unit.firePoints,
                                   equipment: unit.equipment, group: unit.group))
            units[units.count - 1].skills = unit.skills
            units[units.count - 1].record = units.count - 1
            if case .human = unit.owner {
                units[units.count - 1].fromMap = true
                units[units.count - 1].joinsSquad = unit.joinsSquad
                units[units.count - 1].experienceTotal = unit.experienceScore
                units[units.count - 1].skillBase = unit.skillPointBytes
            }
            units[units.count - 1].voice = unit.voice
            if case .human = unit.owner, leftover { units[units.count - 1].freeRecord = true }
            if unit.owner == .computer {
                units[units.count - 1].ai = AIOrders(order: unit.order, arg: unit.orderArgument, alertOrder: unit.alertOrder, alertArg: unit.alertArgument)
            }
        }
        for (slot, typeID) in (squad ?? Self.defaultSquad(for: map, rules: rules)).enumerated() {
            guard let type = rules.unitTypes[typeID] else { continue }
            let loadout = loadouts.flatMap { slot < $0.count ? $0[slot] : nil } ?? (squad == nil ? Loadout.standard(forSlot: slot) : Loadout())
            let weaponID = loadout.weapon ?? type.defaultWeapon
            let weapon = rules.weapons[weaponID]
            // The type's armour 255 means "none" for soldiers: their armour comes from equipment.
            let worn = Self.armour(for: loadout.equipment)
            let ammunition = (weapon?.ammunition ?? 0) == 255 ? 255 : (weapon?.ammunition ?? 0) * (loadout.equipment.contains(Loadout.Item.ammoPack) ? 2 : 1)
            var combatant = Combatant(id: units.count, name: type.name, typeID: typeID, owner: .human(player: 1), position: nil,
                                      facing: .north, maxActionPoints: type.movementPoints, actionPoints: type.movementPoints,
                                      hitPoints: type.hitPoints, maxHitPoints: type.hitPoints, weaponID: weaponID,
                                      ammunition: ammunition, frontArmour: type.frontArmour == 255 ? worn.front : type.frontArmour,
                                      rearArmour: type.rearArmour == 255 ? worn.rear : type.rearArmour, firePoints: 3, equipment: loadout.equipment)
            combatant.movementBase = type.movementPoints
            if let names, slot < names.count, !names[slot].isEmpty { combatant.name = Roster.shownName(names[slot]) }
            combatant.voice = Speech.squadVoice(typeID: typeID, name: names.flatMap { slot < $0.count ? Roster.shownName($0[slot]) : nil } ?? "", slot: slot)
            if let skills, slot < skills.count { combatant.skills = skills[slot] }
            if let skillPoints, slot < skillPoints.count { combatant.skillBase = skillPoints[slot] * Roster.pointsPerSkillLevel }
            units.append(combatant)
        }
        self.units = units
        countedDeaths = Set(units.indices.filter { units[$0].hitPoints <= 0 })   // the map's own leftovers at 0 hit points are not deaths of the mission
        for index in self.units.indices where self.units[index].isHuman {
            refreshLimits(of: index)
            self.units[index].actionPoints = self.units[index].maxActionPoints
        }
        fire(.initMap)
    }

    /// `ExecutePoision` (`0x4706a0(player)`, called once at the end of the battle's start-up, `0x41a6d1`): every living unit of that human player on a cell of terrain type 6 (poison) loses 2 fire points (down to 0) and gets its
    /// movement allowance as action points (`0x475160`), and the effect `0x40f8f0` follows (a `.poisoned` happening). The cells are taken in the order of the executable's cell array (row by row). The computer's units are not touched.
    public mutating func executePoison(player: Int = 1) {
        for y in 0..<height {
            for x in 0..<width {
                guard rules.terrainClasses[Int(terrain[y * width + x])]?.type == 6, let index = units.firstIndex(where: { $0.isAlive && $0.position == GridPoint(x, y) }),
                      units[index].owner == .human(player: player) else { continue }
                units[index].firePoints = units[index].firePoints > 2 ? units[index].firePoints - 2 : 0
                units[index].actionPoints = movementAllowance(of: index)
                happenings.append(.poisoned(unit: index))
            }
        }
    }

    /// Sets a unit's fire points (for headless pictures).
    public mutating func setFirePoints(_ points: Int, of unit: Int) { if units.indices.contains(unit) { units[unit].firePoints = points } }

    /// The AI orders that wait to be seen (`0x4794b0` wakes the group of a computer unit with order 8, 5 or 6 when it comes into sight).
    static let waitingOrders: Set<Int> = [5, 6, 8]

    /// The equipment points the supply boxes have added to the player's pool (spent in the upgrade screens, which are not here).
    public internal(set) var equipmentPoints = 0
    /// The mission's counters the report shows (`Statistics.swift`).
    public internal(set) var statistics = MissionStatistics()
    /// The units whose death the counters have taken in.
    var countedDeaths: Set<Int> = []
    /// Fallen squad soldiers whose record the unit creator reused (`store`), by record number: the report still lists them (as fallen) in their place.
    var overwrittenSoldiers: [Int: Combatant] = [:]


    /// The cells each `CrushWall` command's wall covers, by the command's cell (`Battlefield.crushWalls`: it takes the models to know); a command with no entry frees its own cell.
    public var crushFootprints: [GridPoint: [GridPoint]] = [:]
    /// The commands whose walls have come down.
    public internal(set) var crushedWalls: Set<GridPoint> = []

    /// What changes while a mission is played, for a save taken during the battle: the units, the phase, the turn, the cells' terrain and action points and heights, the script's variables and flags. The map, the rules and the
    /// script come from the mission's files again when the game is loaded.
    public struct Snapshot: Sendable, Equatable, Codable {
        var missionID: String
        var terrain: [UInt8], cellPoints: [UInt8], objectHeights: [Int]
        var units: [Combatant]
        var phase: Phase
        var side: Side
        var turn: Int
        var difficulty: Int
        var runtime: ScriptRuntime
        var equipmentPoints: Int
        var mines: [Mine]? = nil
        var fields: [EnergyField]? = nil
        var fires: [Fire]? = nil
        var glows: [Glow]? = nil
        var statistics: MissionStatistics? = nil
        var countedDeaths: [Int]? = nil
        var platformShifts: [GridPoint: GridPoint]? = nil
        var elevatorShifts: [GridPoint: Int]? = nil
        var crushedWalls: [GridPoint]? = nil
        var headTurns: [GridPoint: Int]? = nil
        var bridgeTurns: [GridPoint: Int]? = nil
        var openedProps: [GridPoint]? = nil
        var growths: [Growth]? = nil
        var holes: [GridPoint]? = nil
        var beacons: [Beacon]? = nil
        var overwrittenSoldiers: [Int: Combatant]? = nil
    }

    /// Where each platform model has got to: the cell it stood on at the start (a `Platform` centre of the script) to the cells it has moved.
    public internal(set) var platformShifts: [GridPoint: GridPoint] = [:]
    /// How far the elevator model on a cell has moved up from where the map put it (`Elevator`).
    public internal(set) var elevatorShifts: [GridPoint: Int] = [:]

    public var snapshot: Snapshot {
        var made = Snapshot(missionID: missionID, terrain: terrain, cellPoints: cellPoints, objectHeights: objectHeights, units: units, phase: phase, side: side, turn: turn, difficulty: difficulty,
                 runtime: runtime, equipmentPoints: equipmentPoints, mines: mines, fields: fields, fires: fires, glows: glows, statistics: statistics, countedDeaths: countedDeaths.sorted())
        made.platformShifts = platformShifts.isEmpty ? nil : platformShifts
        made.elevatorShifts = elevatorShifts.isEmpty ? nil : elevatorShifts
        made.headTurns = headTurns.isEmpty ? nil : headTurns
        made.bridgeTurns = bridgeTurns.isEmpty ? nil : bridgeTurns
        made.openedProps = openedProps.isEmpty ? nil : openedProps.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        made.growths = growths.isEmpty ? nil : growths
        made.holes = holes.isEmpty ? nil : holes
        made.beacons = beacons.isEmpty ? nil : beacons
        made.overwrittenSoldiers = overwrittenSoldiers.isEmpty ? nil : overwrittenSoldiers
        made.crushedWalls = crushedWalls.isEmpty ? nil : crushedWalls.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        return made
    }

    /// Puts a saved battle back on a state made from the same mission's files; false (and nothing changed) if the snapshot is of another mission or map.
    @discardableResult
    public mutating func restore(_ snapshot: Snapshot) -> Bool {
        guard snapshot.missionID == missionID, snapshot.terrain.count == terrain.count, snapshot.cellPoints.count == cellPoints.count, snapshot.objectHeights.count == objectHeights.count else { return false }
        terrain = snapshot.terrain; cellPoints = snapshot.cellPoints; objectHeights = snapshot.objectHeights
        units = snapshot.units; phase = snapshot.phase; side = snapshot.side; turn = snapshot.turn; difficulty = snapshot.difficulty
        runtime = snapshot.runtime; equipmentPoints = snapshot.equipmentPoints
        mines = snapshot.mines ?? []; fields = snapshot.fields ?? []; fires = snapshot.fires ?? []; glows = snapshot.glows ?? []
        platformShifts = snapshot.platformShifts ?? [:]
        elevatorShifts = snapshot.elevatorShifts ?? [:]
        crushedWalls = Set(snapshot.crushedWalls ?? [])
        headTurns = snapshot.headTurns ?? headTurns   // a save without them keeps the map's own, and the same below for what a mission's start makes
        bridgeTurns = snapshot.bridgeTurns ?? bridgeTurns
        beacons = snapshot.beacons ?? beacons
        openedProps = Set(snapshot.openedProps ?? [])
        growths = snapshot.growths ?? []
        holes = snapshot.holes ?? []
        overwrittenSoldiers = snapshot.overwrittenSoldiers ?? [:]
        statistics = snapshot.statistics ?? MissionStatistics(); countedDeaths = Set(snapshot.countedDeaths ?? [])
        happenings = []; soundCues = []
        return true
    }

    public var squad: [Combatant] { units.filter { $0.isHuman && !$0.freeRecord } }
    /// The squad in the order of the unit records, the order the executable goes through its soldiers (the next soldier, the lower of two equally near, the one a turn begins with): for soldiers from the pool, the order they were put on the map.
    public var squadInRecordOrder: [Combatant] { squad.sorted { ($0.record ?? $0.id, $0.id) < ($1.record ?? $1.id, $1.id) } }
    /// The soldier a turn begins with (`0x477ce0`): the first of the squad on the field with action points, or the first living one when none has any.
    public var firstToMove: Int? {
        let living = squadInRecordOrder.filter { $0.isAlive && $0.position != nil }
        return (living.first { $0.actionPoints > 0 } ?? living.first)?.id
    }
    /// The soldiers of the campaign's squad (not the map's own, like Casso), in the order the roster lists them.
    public var rosterSquad: [Combatant] { units.filter { $0.isHuman && !$0.fromMap } }

    public func contains(_ point: GridPoint) -> Bool {
        (0..<width).contains(point.x) && (0..<height).contains(point.y)
    }

    /// The living unit on a cell: the occupant word of the cell's record (+7). A large unit's number stands in all nine cells it covers (`0x47a240`), so it is found on any of them: pointing, selecting, the magnifier, first aid and the
    /// free-cell tests all read this word.
    public func unit(at point: GridPoint) -> Combatant? {
        unit(centredOn: point) ?? units.first { unit in
            guard unit.isAlive, isLarge(unit), let at = unit.position else { return false }
            return abs(at.x - point.x) <= 1 && abs(at.y - point.y) <= 1
        }
    }

    /// The living unit whose own cell (the middle one of a large unit) this is.
    public func unit(centredOn point: GridPoint) -> Combatant? {
        units.first { $0.isAlive && $0.position == point }
    }

    /// Size 1 of the unit type (the Commando-Bot, the Al'Coo, the Tr'Yn...): the unit covers three cells by three.
    public func isLarge(_ unit: Combatant) -> Bool { rules.unitTypes[unit.typeID]?.size == 1 }

    /// Terrain delay of a cell: 0 open, 1 debris, 255 impassable.
    public func delay(at point: GridPoint) -> Int {
        contains(point) ? rules.terrainClasses[Int(terrain[point.y * width + point.x])]?.delay ?? 0 : 255
    }

    public func isPassableTerrain(_ point: GridPoint) -> Bool { delay(at: point) < 255 }

    // MARK: Deployment

    /// Puts a squad member on a deployment cell (moving it if it was already placed).
    public mutating func place(_ id: Int, at point: GridPoint) throws {
        guard phase == .deployment else { throw Failure.wrongPhase }
        guard units.indices.contains(id) else { throw Failure.unknownUnit(id) }
        guard units[id].isHuman else { throw Failure.notYourUnit(id) }
        guard deploymentCells.contains(point) else { throw Failure.notDeploymentCell(point) }
        if let occupant = unit(at: point), occupant.id != id { throw Failure.occupied(point) }
        units[id].position = point
        if units[id].record == nil { units[id].record = lowestFreeRecord() }   // `0x478d10` -> `0x477830`
        units[id].facing = Self.deploymentFacing(at: point, width: width, height: height)
    }

    /// The way a soldier faces when the player puts him on a cell (the deployment click handler `0x4633a0`, read; it calls `0x478d10(player, pool unit, x, y, direction)`): towards the middle of the map along a diagonal, by the quadrant of the cell.
    /// The code compares **x with half the map's rows and y with half its columns** (`0x419a50` is the height, `0x419a60` the width, `0x42eb70`; the same for a square map): x below it, y at or above it: direction 4 (south-east), y below: 6 (north-east);
    /// x at or above it, y at or above: 7 (south-west), y below: 5 (north-west). A soldier taken back and put on again gets the direction anew. (The turn buttons still work on the map afterwards.)
    static func deploymentFacing(at cell: GridPoint, width: Int, height: Int) -> Facing {
        let upper = cell.y >= width / 2
        let code = cell.x < height / 2 ? (upper ? 4 : 6) : (upper ? 7 : 5)
        return Facing(engineCode: code) ?? .north
    }

    /// Takes a squad member back off the map.
    public mutating func unplace(_ id: Int) throws {
        guard phase == .deployment else { throw Failure.wrongPhase }
        guard units.indices.contains(id), units[id].isHuman else { throw Failure.unknownUnit(id) }
        units[id].position = nil
        if !units[id].fromMap { units[id].record = nil }   // taken back, he frees his record (`0x4779c0`)
    }

    /// The record a new unit takes (`0x477830`): the first, from 0, that no living unit holds.
    func lowestFreeRecord() -> Int {
        let taken = Set(units.filter(\.isAlive).compactMap(\.record))
        var record = 0
        while taken.contains(record) { record += 1 }
        return record
    }

    public var isSquadDeployed: Bool { squad.allSatisfy { $0.position != nil } }

    public mutating func startMission() throws {
        guard phase == .deployment else { throw Failure.wrongPhase }
        guard isSquadDeployed else { throw Failure.notAllDeployed }
        phase = .playing
        for index in units.indices { units[index].turnStart = units[index].position }   // the squad's first turn and, for the others, the cell the creator `0x4778f2` stamped
        for index in units.indices where units[index].isHuman && units[index].isAlive { units[index].actionPoints = movementAllowance(of: index) }   // the banner's point needs the places
        wakeSeenAliens()
        // The deployment's end is a turn change after the computer's side, which does nothing at the counter 0: `0x47d600 (0)` raises the counter to 1 and raises the script's `NextTurn` and then (`0x47d76c` -> `0x47d78c`) its
        // `NextPlayer` for the computer, before the player's first move.
        fire(.nextTurn)
        fire(.nextPlayer(player: 255))
        if script != nil { resolveOutcome() }   // the flags are tested once, after both (`0x47d98b`), and only a script sets them
    }

    // MARK: Movement

    /// Every cell the unit can reach this turn with the points it takes, from the executable's move map (`MoveMap`). The unit's own cell is not included.
    public func reachableCells(for id: Int, budget limit: Int? = nil) -> [GridPoint: Int] {
        guard let map = moveMap(for: id, budget: limit) else { return [:] }
        var cost: [GridPoint: Int] = [:]
        for y in 0..<height {
            for x in 0..<width where map.reached[y * width + x] {
                let p = GridPoint(x, y)
                if p != map.origin { cost[p] = map.points - map.left[y * width + x] }
            }
        }
        return cost
    }

    /// The cells walked to reach `target`, start excluded, nil when it is out of reach (the path of `MoveMap.trace`, cut where the unit's points end).
    public func path(for id: Int, to target: GridPoint) -> [GridPoint]? {
        guard let map = moveMap(for: id), map.isReached(target), target != map.origin, let traced = map.trace(to: target), traced.blocked == 0 else { return nil }
        return traced.path
    }

    /// Moves a unit along the move map's path, paying 1 (2 for a diagonal step) plus the delay of each cell entered. It ends facing `facing`, or the way of its last step. The chosen facing is given when the walk
    /// and the reaction fire on it are over (`0x471c63`, after `0x472d40` has returned), so that fire meets the unit facing the way of its last step.
    public mutating func move(_ id: Int, to target: GridPoint, facing: Facing? = nil) throws {
        guard phase == .playing else { throw Failure.wrongPhase }
        guard units.indices.contains(id) else { throw Failure.unknownUnit(id) }
        guard units[id].isHuman, side == .human else { throw Failure.notYourUnit(id) }
        guard !inField(id) else { throw Failure.inEnergyField }
        guard let map = moveMap(for: id), let start = units[id].position, map.isReached(target), target != start, let traced = map.trace(to: target), traced.blocked == 0 else {
            throw Failure.unreachable(target)
        }
        let walked = map.walk(traced.path, points: units[id].actionPoints)
        guard let end = walked.cells.last else { throw Failure.unreachable(target) }
        let last = walked.cells.count > 1 ? walked.cells[walked.cells.count - 2] : start
        units[id].position = end
        units[id].acted = true
        units[id].actionPoints = max(0, units[id].actionPoints - walked.price)
        units[id].facing = Facing(delta: end &- last) ?? units[id].facing
        happenings.append(.moved(unit: id, path: walked.cells))
        wakeSeenAliens()
        var generator = SystemRandomNumberGenerator()
        triggerMines(of: id, along: walked.cells, using: &generator)
        reactionFire(against: id, using: &generator)
        fire(.moveUnit(x: end.x, y: end.y, actionPoints: units[id].actionPoints, unit: id))
        if let facing { units[id].facing = facing }
    }

    /// Turns a unit on the spot (also while deploying: the squad's facing is the player's choice).
    public mutating func turn(_ id: Int, to facing: Facing) throws {
        guard units.indices.contains(id), units[id].isHuman else { throw Failure.notYourUnit(id) }
        units[id].facing = facing
    }

    // MARK: Turns

    /// Ends the human turn: the script's "next player" handler runs (win and lose conditions), then the
    /// computer's units act (`ComputerTurn`), its "next player" handler runs, and the next turn begins with
    /// every unit's action points restored and the script's "next turn" handler.
    public mutating func endTurn() throws {
        var generator = SystemRandomNumberGenerator()
        try endTurn(using: &generator)
    }

    public mutating func endTurn<G: RandomNumberGenerator>(using generator: inout G) throws {
        guard phase == .playing else { throw Failure.wrongPhase }
        // `0x47d600 (0)` ends a side's turn: the script's `NextPlayer` (`0x47d7a2`, `_B` the turn, `_C` the side), then the win and loss flags (`0x47d98b`: set, the game ends), and only then the next side's turn begins (`0x47d996`
        // -> `0x47d63a`): so a win the script flags after the human's moves is reached before the computer plays.
        fire(.nextPlayer(player: 0))
        resolveOutcome()
        guard phase == .playing else { return }

        side = .computer
        for index in units.indices where units[index].isAlive && units[index].owner == .computer { units[index].turnStart = units[index].position }   // `0x478230` for the computer's turn: its own units only
        // `0x4759b0` -> `0x46f210 (unit, 0, 5)` at the start of a unit's turn: a unit of special 2 (the Ee'Ther, "regenerates" in `Info.lcl`) has the type's full hit points again (`0x475240`: `0x51c022`).
        // Record by record (`0x4781c0`): the points (`0x4759b0`), so a unit the script made on the soldiers' turn acts now, and one brought forth into a later record gets them in the same pass.
        var record = 0
        while record < units.count {
            let index = record
            record += 1
            guard units[index].isAlive, units[index].owner == .computer else { continue }
            units[index].actionPoints = movementAllowance(of: index)
            if let type = rules.unitTypes[units[index].typeID], type.special == 2 { units[index].hitPoints = type.hitPoints }
            bringForth(from: index)   // the same call for a unit of special 6, the Tr'Yn
        }
        runComputerTurn(using: &generator)
        side = .human
        // The turn change `0x47d600 (0)` after the last side's turn: the counter, the glows, the script's `NextTurn`, and only then (`0x47d78c`, reached from the end of the `NextTurn` call at `0x47d762`) the script's `NextPlayer`
        // for the side that has just finished, with the new turn number. A glow the script makes there is therefore still dim (kind 2) through the new round's first side.
        turn += 1
        advanceGround(using: &generator)   // `0x470ab0`, `0x42ed60`: the glows burst, the fires and the shields wear off
        record = 0
        while record < units.count {
            let index = record
            record += 1
            guard units[index].isAlive else { continue }
            if units[index].isHuman { units[index].turnStart = units[index].position }   // `0x4782ea`: the cell each of the side's units starts its turn on (the computer's were stamped as its own turn began)
            units[index].paralysed = false   // `0x47830d`: the state byte goes back to 0 when the side's turn starts
            if units[index].isHuman { units[index].weaponStatus = Self.nextWeaponStatus(units[index].weaponStatus) }
            recoverFightingStrength(of: index)
            units[index].actionPoints = movementAllowance(of: index) + (units[index].rested && units[index].firePoints >= 2 ? 1 : 0)   // `0x475160`: the rest bonus only past fighting strength 1
            units[index].rested = false
            units[index].acted = false
            // The same `0x46f210 (unit, 0, 5)` runs for the player's units, so an Ee'Ther or a Tr'Yn taken over by the Enhanced Laser Gun still regenerates or spawns. A unit of the player's heals to its type's hit points
            // plus a twelfth of its experience byte, 15 at most (`0x475240`).
            if units[index].isHuman, let type = rules.unitTypes[units[index].typeID] {
                if type.special == 2 {
                    units[index].maxHitPoints = min(15, type.hitPoints + units[index].experienceTotal / Roster.pointsPerSkillLevel)
                    units[index].hitPoints = units[index].maxHitPoints
                }
                bringForth(from: index)
            }
            if units[index].isHuman { units[index].defending = false; units[index].defenceOrder = 0 }   // the aliens' defence lasts through this turn (it ends when their next turn starts)
            // The weapons cool (0x478320): Double Fire, Rapid Fire and its second mode by two, the others by one.
            if units[index].heat > 0 { units[index].heat = max(0, units[index].heat - ([4, 6, 41].contains(units[index].weaponID) ? 2 : 1)) }
            // A second mode lasts one turn (0x478320): a weapon of 20 or more whose toggle is another weapon goes back to it.
            if units[index].weaponID >= 20, let first = rules.weaponToggles[units[index].weaponID], first != units[index].weaponID { units[index].weaponID = first }
        }
        let scripted = happenings.count
        fire(.nextTurn)
        resolveOutcome()
        guard phase == .playing else { return }
        fire(.nextPlayer(player: 255))
        resolveOutcome()
        // The soldiers' turn starts after both handlers (`0x47d996`), so a unit of theirs one of them has just made (Dr. Reich) has its points (`0x4759b0`).
        for case .appeared(let unit, _) in happenings.dropFirst(scripted) where units[unit].isHuman { units[unit].actionPoints = movementAllowance(of: unit) }
    }
}
