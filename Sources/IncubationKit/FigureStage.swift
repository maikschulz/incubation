import Foundation
import simd

/// The units of a mission as figures on the battlefield, and the animation that takes them from where the
/// last picture left them to where the rules have already put them.
///
/// `GameState` changes at once; this plays it back. The state's `happenings` (walks, shots) are queued and
/// shown one after the other: a walk moves the figure cell by cell with the move animation (`M0`), a shot
/// turns the shooter and plays the fight animation (`F0`, or `F1` for blows) with the hit landing on the
/// animation's `BREAK` event, and a killed unit is gone as its blood starts. When the queue is empty the figures stand where
/// the state says they do.
public final class FigureStage {
    /// A character and the animations the stage plays on it.
    public struct Actor {
        public let model: CharacterModel
        public let standing: CharacterAnimation?
        public let walking: CharacterAnimation?
        public let fighting: CharacterAnimation?
        public let striking: CharacterAnimation?

        public init(model: CharacterModel, standing: CharacterAnimation?, walking: CharacterAnimation?,
                    fighting: CharacterAnimation?, striking: CharacterAnimation?) {
            self.model = model
            self.standing = standing
            self.walking = walking
            self.fighting = fighting
            self.striking = striking
        }
    }

    public struct Figure {
        public var modelName: String
        public var banner: Bool
        /// Renderer space: x east, z north.
        public var x: Float
        public var z: Float
        /// Radians clockwise seen from above, 0 facing north.
        public var yaw: Float
        public var clip: Clip?
        /// How far above the floor the figure is (the jet pack's flight).
        public var lift: Float = 0
        /// The tilt about the depth axis, radians (a soldier falling with a footbridge: the engine's word +0x22, 12 units a draw).
        public var roll: Float = 0
        /// The jet pack's tilt, radians: the elevation of the line from take-off to landing (`0x403aa0`: the pitch word is the line's elevation turned negative, the engine's turn about x, which lifts the nose of a figure facing north); applied about the world's x after the yaw (`CharacterModel.placement`); 0 on the ground.
        public var pitch: Float = 0
    }

    public struct Clip {
        public let animation: CharacterAnimation
        public let started: Double
        public let loops: Bool
        /// Key frames a second: the walk's 2 a draw (40), or the fight clip's 6 a draw (120).
        public var rate: Double = FigureStage.walkFramesPerSecond
        public func frame(at now: Double) -> Float { Float((now - started) * rate) }
    }

    /// Draws a second of the battle's frame function (`0x40b6f0`, which presents every frame of the effects and camera sequences): it waits with `0x47f2e0 (10, 20)`, at least 1000 / 20 = 50 ms from the last (and not at all once a frame
    /// is 100 ms late), so **20 a second** (the main map's loop asks for 25, the idle interface loop `0x41a980` for 30). The sequences count these draws (the box's 5 + 20 + 15, the cameras' 40, the blob ticks inside the render `0x4032c0`).
    public static let drawsPerSecond: Double = 20
    /// The walk animation (`M0`): the move sets it as kind 0 (`0x46e581`), which the setter `0x4055e0` plays at speed 2.0, frames to a draw, with 100,000 repeats (`0x405938`...); the walk draws 20 times a second.
    public static let walkFramesPerSecond: Double = 2 * drawsPerSecond
    /// The constant at `0x4b116c`: draws a fight clip lasts per key frame (its speed is 6.0 frames a draw).
    static let drawsPerClipFrame: Float = 0.1666666716
    /// Draws a second of a waiting battle: the interface loop `0x41a980` waits with `0x47f2e0 (10, 30)`.
    public static let interfaceDrawsPerSecond: Double = 30

    /// Whether some figure can play a stand animation (so the battle's draws go on while it waits).
    public var hasIdleFigures: Bool {
        figures.values.contains { figure in figure.clip == nil && (actors[figure.modelName]?.standing?.duration ?? 0) > 0 }
    }

    /// The jet pack's flight (`0x411460`): the unit moves the larger of its distances in x and y, 480 world units a draw, so it takes `distance / 480` draws (the cell is 3,200 across); the height starts with an upward speed of 160 x half that
    /// many draws and loses 160 a draw (a parabola that lands where it left, the floor's own height between the two cells aside), the figure shown at the position of draw 0, 1, 2 and so on and put on the target at the end; `drop.wav` plays on landing.
    public struct JumpFlight {
        public let frames: Int
        /// The height above the floor in the draw `i`.
        public func lift(at i: Int) -> Float {
            let start = 160 * (frames / 2)
            return Float(i * start - 80 * i * (i - 1))
        }
    }

    public static func jumpFlight(from: GridPoint, to: GridPoint) -> JumpFlight {
        let far = max(abs(to.x - from.x), abs(to.y - from.y)) * Int(Battlefield.cellSize)
        return JumpFlight(frames: far / 480)
    }

    /// A step to the next cell takes 6 draws (`0x40ebb0`, `0x40ea30`).
    public static let walkSecondsPerCell = 6 / drawsPerSecond
    /// How fast a figure turns, radians a second.
    public static let turnRate: Float = 9

    /// A unit a shot or a blast hits or kills (besides the one aimed at), and by what.
    private struct Casualty { var unit: Int; var killed: Bool; var weapon: Int }

    private enum Step {
        case stood(unit: Int, cell: GridPoint)
        case turned(unit: Int, facing: Facing)
        case walk(unit: Int, path: [GridPoint])
        /// The jet pack's flight (`0x411460`).
        case jump(unit: Int, from: GridPoint, to: GridPoint)
        case shoot(attacker: Int, target: Int, hit: Bool, killed: Bool, melee: Bool, weapon: Int, experience: Int)
        /// The weapon ran out of ammunition or reached its heat limit: the camera circles the soldier while the message shows.
        case alert(unit: Int, hot: Bool)
        /// The effect sequence of a failing weapon (`0x40f420`): the alert's camera circle with the message of the kind, a fire explosion and a spray of blood on the soldier.
        case malfunction(unit: Int, kind: Int)
        /// A soldier's skill level went up (`0x410190`): the message and the camera circling him, like an alert's.
        case skillUp(unit: Int, levels: Int)
        /// First aid: the message, the circle of crosses and the camera round the healed soldier (`0x40fd18`).
        case heal(unit: Int, amount: Int)
        /// A soldier stood on poison when the battle began (`0x40f8f0`): the message, the ring of skulls and the camera round him, like the heal's.
        case poison(unit: Int)
        /// `MoveWorld` (`0x40f230`): the scenery slides under a still camera.
        case moveWorld(eye: SIMD3<Float>, target: SIMD3<Float>, frames: Int, step: SIMD3<Float>)
        /// A box was opened (`0x410780`): its message window shows while the lid lifts, 5 + 20 + 15 frames, then closes.
        case found(unit: Int, message: Int, cell: GridPoint)
        /// A lever was pulled (`0x416ad0`): the camera glides to the eye at the soldier's cell, 3,200 above the lever's floor, looking at the lever, the lever sounds for 10 draws, and the camera glides back to what it kept.
        case lever(unit: Int, cell: GridPoint, down: Bool)
        /// An explosion pack went off on an entry point (`0x416cf0`): a fire explosion fills the cell and the game draws until the effect is gone.
        case planted(unit: Int, cell: GridPoint)
        /// A glow burst at a turn start (`0x4157b0`): the sparks and `gfire.wav` on the cell, the camera to the first victim or the glow.
        case glowBurst(cell: GridPoint, victims: [Int], first: Bool)
        /// A Squee'Coo was taken off the map (`0x46f210`): its figure goes; the `appear` that follows puts the Squee'Ther.
        case transform(unit: Int)
        /// 1: a ParaBomb's blast, 2: a mine defused (the effects of `planted` differ).
        case effect(cell: GridPoint, kind: Int)
        case barrel(unit: Int, cell: GridPoint, model: String)
        case appear(unit: Int, cell: GridPoint)
        /// `GroundUnit` (`0x411fb0`): the alien comes up out of the hole: 8 draws rising 1,120 a draw at the hole from 3,200 and its body height under the floor, then 6 draws moving a fifth of the way to its cell and sinking a fifth of the height it reached each draw, the camera on it, `crush.wav` and `alien_scream.wav`, the landing dust at the end.
        case rise(unit: Int, hole: GridPoint, spot: GridPoint, body: Float, screams: Bool)
        /// `RoofUnit` (`0x411b00`): the camera turns up to the alien at the roof, the roof breaks (`crush.wav`), it falls 3,200 a draw with the camera on it, `drop.wav` and the landing dust at the end.
        case roofFall(unit: Int, cell: GridPoint, height: Float, screams: Bool)
        /// `CrushWall` (`0x415c70`): the wall sinks while the smoke and the pieces over its `cells` fly.
        case wallCrush(cell: GridPoint, cells: [GridPoint])
        /// A cell's model swings open (`0x410f10`...): 19 draws, with the sounds.
        case opening(cell: GridPoint, tube: Bool, sound: String)
        /// A door slides (`0x410a20`): 10 draws with `door.wav`.
        case doorSlide(cell: GridPoint, opening: Bool)
        case drawbridge(cell: GridPoint, from: Int, to: Int)
        case camera(eye: SIMD3<Float>?, target: SIMD3<Float>?)
        case cameraCircle(center: SIMD3<Float>, height: Float)
        /// `ParaBombs` (`0x4160f0`): the bombs fall while the camera watches the first one from the map's corner; the step lasts until every effect is gone.
        case paraBombs(drops: [GameState.BombDrop], camera: Int, mines: [GridPoint])
        /// `Platform` (`0x412a00`): the model and the units on it slide `distance` cells, 320 units a draw, the camera on the model, `platform.wav` looping.
        case platform(origin: GridPoint, centre: GridPoint, step: GridPoint, distance: Int, carried: [Int], objects: [GridPoint])
        /// `Elevator` (`0x4125d0`): the model on `cell`, the unit and the ground object on it move by `delta`, 800 a draw, the camera on the model, `elevator.wav` looping and `elevator2.wav` at the end.
        case elevator(cell: GridPoint, delta: Int)
        /// `FootBridge` (`0x414a70`): the bridge model on `centre` falls and tilts for `frames` draws with the units on it, the camera on it, `bridge2.wav`.
        case bridge(centre: GridPoint, frames: Int, units: [Int])
        /// A barrel, case or block pushed (`0x46d530`): four draws a cell (at 0, 1/3, 2/3 and the whole of the way), dust behind it, `bomber.wav` looping; a hole takes it down 320 a draw for 50 draws.
        case push(unit: Int, pusher: Int, from: GridPoint, path: [GridPoint], fell: Bool)
        /// A laser tower's head turns: no time passes (`0x413653`, `0x413670`).
        case headTurned(cell: GridPoint, angle: Int)
        /// A laser tower's beam and its victims' deaths (`0x413560`): the picture runs until the blobs are gone and the camera has arrived.
        case barrierBeam(tower: GridPoint, direction: Int, length: Int, victims: [GameState.BarrierVictim])
        /// A shield went up on a cell: the sparks fly until they are gone.
        case sparks(cell: GridPoint)
        /// Everything one blast (or a lone event) hits: the results are worked through in one loop with no draw between (`0x40da75`...`0x40e0b1`; `ExecuteBomb` `0x4702c0` hands its whole list to one call, `0x40bd70`), so they bleed together.
        case hurt([Casualty])
        /// The computer's progress bar changes (`0x47da00`); the one that fills it holds for a moment.
        case progress(done: Int, total: Int)
    }

    private struct Active {
        var step: Step
        /// How long a `progress` step stays.
        var hold = 0.0
        var started: Double
        var last: Double
        var leg = 0
        /// The draws of a walk whose footsteps have been counted.
        var stepDraws = 0
        /// Seconds into the step to the next waypoint.
        var legTime = 0.0
        var waypoints: [SIMD2<Float>] = []
        var fired = false
        /// A box opening (`.found`): when its window started (after the glide to the box) and when the glide back did.
        var foundStart: Double?
        /// A platform's slide starts when the camera's glide onto it has ended (`0x40eee0` runs to its end before the loop).
        var slideStart: Double?
        /// A bridge's fall: the random factor of its tilt (`rand (-2, 4)`: -1 three times in four, 1 once; 0 taken as -1) and the draws done.
        var tiltRate = 1
        var bridgeDraw = 0
        /// A jet pack flight: the draws whose trail has been made.
        var trailDraws = 0
        var landed = false
        var bridgeBack: Double?
        var foundBack: Double?
        /// The walk of an alien that comes into sight is shown from its own eyes (`0x46e41b`).
        var pov = false
        /// The eyes' walk uses the wide lens (`0x4034e0 (4)`, `0x46e813`); a soldier's walk in the unit view (`0x46e8bc` with the view mode 1) keeps the normal one.
        var wide = true
        /// The unit is in sight when it starts: the camera keeps its eye and looks at the walker each draw (`0x40ebb0`: `0x403560 (eye, the unit's position)` unless the view is the overview or the free one).
        var watch = false
        /// The shot's flying effects have been made; the hit lands at `impactAt` (seconds into the animation).
        var shotMade = false
        var impactAt = 0.2
        /// When the shot's turn ended and its animation began; its length and hit time in seconds (a blow
        /// without an animation lasts 0.4 s and lands halfway).
        var fightStarted: Double?
        var fightLength = 0.4
        /// The fight loop's draws (`0x40e2f2`), counted from the impact: the sequence ends this long after the results were processed.
        var afterImpact = 0.0
        /// When the fight loop's count begins: at the impact, or for a flying weapon after the draws of `0x40e24e` (`flyingWait`).
        var loopStarted: Double?
        var numbers: [(GridPoint, GameState.DamageNumber)] = []
        /// The others a shot hits (an area weapon's), .
        fileprivate var others: [Casualty] = []
        /// The cells an area weapon's shot is drawn at (`GameState.Happening.volley`).
        var volley: [GridPoint] = []
        var scorch = Scorch()
        /// The units this shot's hit turns into others, at its impact.
        fileprivate var swaps: [Swap] = []
        /// When the weapon's sound starts, seconds into the fight animation (nil once it has).
        var shotSoundAt: Double?
        var hitAt = 0.2
    }

    private let actors: [String: Actor]
    private let objects: ObjectLibrary
    public private(set) var figures: [Int: Figure] = [:]
    /// "<name> received <n> experience points" (texts 17 and 18 of `Txtmod_h`): who got the points of the attack being played, while it plays. The game writes it at the top of the view.
    public private(set) var experienceNotice: (unit: Int, points: Int)?
    /// A word floating up from a cell after a shot (`0x40bbc9`...): its cell, what it says, and when it began.
    public struct FloatingNumber: Equatable { public var cell: GridPoint; public var kind: GameState.DamageNumber; public var started: Double }
    /// The words of the shot being played (the screen draws them: each rises 2 pixels a draw for 14 draws and fades to black over the last 6, `0x40bc03`...).
    public private(set) var floatingNumbers: [FloatingNumber] = []
    /// The words each queued shot will show, in the order of the shots.
    private var pendingNumbers: [[(GridPoint, GameState.DamageNumber)]] = []
    /// The others each queued shot hits, in the same order.
    private var pendingVictims: [[Casualty]] = []
    /// The cells each queued shot is drawn at one by one (`GameState.Happening.volley`), in the same order.
    private var pendingVolleys: [[GridPoint]] = []
    /// A unit that takes another's place (a Squee'Coo hit down to five becomes a Squee'Ther). The dispatcher (`0x40da1d`...`0x40da52`) makes the change in the draw of the impact, before the loop over the shot's results (`0x40da75`), so it is
    /// part of the shot and not a step after it.
    private struct Swap { var old: Int; var cell: GridPoint; var new: Int? }
    /// The changes each queued shot makes, in the same order.
    private var pendingSwaps: [[Swap]] = []
    private var pendingFires: [Scorch] = []
    /// The cells a queued or running shot sets burning: their fires are not drawn before its impact.
    public private(set) var hiddenFireCells: Set<GridPoint> = []
    /// How long they last: the countdown starts at 15 and ends the fight loop when it is used up (`0x40c503`, `0x40e305`).
    public static let floatingDraws = 15
    /// The weapons whose shot clears the flag of the switch `0x40cc5f` (the chainsaw, the explosives, the claws and the bayonets, 36 and 37): their results are followed by the fight loop at once. Every other weapon first draws while effects
    /// live, at least once and at most 21 times (`0x40e24e`...`0x40e262`), and only then counts the clip's draws.
    static let closeWeapons: Set<Int> = [15, 17, 20, 21, 27, 30, 31, 32, 36, 37]
    static let flyingWaitDraws = 21
    /// The `Events.txt` section (0 = `E0`) of the box being opened, while its window shows.
    public private(set) var eventMessage: Int?
    /// A camera move a script asked for, waiting for the screen to take it.
    public struct CameraRequest: Sendable, Equatable {
        public var eye: SIMD3<Float>?, target: SIMD3<Float>?
        /// Set for `RotatingCamera`: the eye circles the target at this height above it.
        public var circleHeight: Float?
        /// A glow's burst camera (`0x4157b0`): the camera's own eye, raised to at least this height (12,800), looking at `target`; with `wallTest` the eye is first turned about the target until it sees it (`0x453510`).
        public var liftEye: Float?
        public var wallTest = false
        /// A box's camera (`0x410780`): the camera as it is now is kept before the glide, and `restore` glides back to it afterwards.
        public var remember = false, restore = false
        /// `SetCamera` (`0x403560`): the camera is put there at once, with no glide (an eye of nil is the eye it has).
        public var set = false
        /// With `set`: a falling bridge's camera at this draw of the fall: the eye keeps its place and sinks 2,400 a draw from the height it had, the point looked at sinks 3,360 a draw from the height the *kept* camera looked at (`0x414d76`, `0x414d7c`).
        public var dive = 0
        public init(eye: SIMD3<Float>?, target: SIMD3<Float>?, circleHeight: Float? = nil, liftEye: Float? = nil, wallTest: Bool = false, remember: Bool = false, restore: Bool = false, set: Bool = false, dive: Int = 0) { self.eye = eye; self.target = target; self.circleHeight = circleHeight; self.liftEye = liftEye; self.wallTest = wallTest; self.remember = remember; self.restore = restore; self.set = set; self.dive = dive }
    }
    public var cameraRequest: CameraRequest?
    /// Whether the picture's camera is still gliding to the place a script asked for (set by the screen).
    public var cameraIsMoving: () -> Bool = { false }
    /// The camera while a box opens (see `begin`).
    public private(set) var eventView: PointOfView?
    private var queue: [Step] = []
    private var active: Active?

    public init(actors: [String: Actor], objects: ObjectLibrary) {
        self.actors = actors
        self.objects = objects
    }

    public var isBusy: Bool { active != nil || !queue.isEmpty || !blobs.isEmpty }

    // MARK: State

    /// Brings the figures in line with the state. While a playback runs only figures that are missing are
    /// added, so the ones being animated keep the place the picture last showed them at.
    private var modelNames: [Int: (name: String, banner: Bool)] = [:]
    public func reconcile(_ state: GameState, catalogue: CharacterCatalogue, hiding hidden: Set<Int> = []) {
        let playing = isBusy
        if !playing { pendingAppearances = []; appearCells = [:]; insertedByScript = []; riders = []; ridingMarks = [:]; heldBack = [:]; waitingMarks = [:] }
        var seen: Set<Int> = []
        // The models of every living unit, the hidden ones too: a jump shows its unit (`0x411460` makes it visible, `0x479370`) whether the squad saw it or not.
        for unit in state.units {
            if let name = catalogue.modelName(for: unit, rules: state.rules), actors[name] != nil { modelNames[unit.id] = (name, unit.equipment.contains(Loadout.Item.banner)) }
        }
        for unit in state.units where unit.isAlive && !hidden.contains(unit.id) {
            guard let position = unit.position, let name = catalogue.modelName(for: unit, rules: state.rules), actors[name] != nil else { continue }
            seen.insert(unit.id)
            if playing, pendingAppearances.contains(unit.id) { continue }   // its moment in the script's sequence has not come: `.appear` makes the figure
            if playing, figures[unit.id] != nil { continue }
            figures[unit.id] = Figure(modelName: name, banner: unit.equipment.contains(Loadout.Item.banner),
                                      x: Float(position.x) * Battlefield.cellSize, z: Float(position.y) * Battlefield.cellSize,
                                      yaw: Float(unit.facing.rawValue) * .pi / 4)
        }
        if !playing { figures = figures.filter { seen.contains($0.key) } }
    }

    /// A script's camera sequence is playing (a platform's slide, a footbridge's fall, a box's window, the rotating camera, the bombs, the world slide). The executable runs each in its own loop of the frame function `0x40b6f0`, which
    /// reads the mouse and the keys but whose only reader of the "pressed" flag (`[0x4fcbdc]`, at `0x4173c3`) is the opening's city flight: these loops are not interruptible, and a click during them does nothing.
    public var isInScriptSequence: Bool {
        switch active?.step {
        case .platform, .elevator, .bridge, .moveWorld, .found, .lever, .cameraCircle, .paraBombs, .rise, .roofFall, .wallCrush: true
        default: false
        }
    }

    /// The cell a soldier still stands on in the picture while a platform that carries him has yet to slide (the state has him on the landing cell already, the figure stays at the start until the slide runs); nil otherwise.
    public func cellOnPlatformStart(of unit: Int) -> GridPoint? {
        let pending = (active.map { [$0.step] } ?? []) + queue
        for case .platform(_, _, _, _, let carried, _) in pending where carried.contains(unit) {
            guard let figure = figures[unit] else { return nil }
            return GridPoint(Int((figure.x / Battlefield.cellSize).rounded()), Int((figure.z / Battlefield.cellSize).rounded()))
        }
        return nil
    }

    /// Cancels the playback: the next `reconcile` puts every figure where the state has it.
    public func skip() {
        platformLag = [:]; groundObjectLag = [:]; platformSlide = nil; platformCarried = [:]; bridgeFalls = [:]; wallDraws = [:]; worldSlide = nil
        elevatorLag = [:]; stopElevator()
        if !platformEnded { platformEnded = true; onSound?("platform-stop") }
        if case .doorSlide = active?.step { onSound?("door-stop") }
        if case .drawbridge = active?.step { onSound?("drawbridge-stop") }
        if case .walk = active?.step { onSound?("walk-stop") }
        if !pushDustStopped { pushDustStopped = true; onSound?("push-stop") }
        pushed = [:]
        queue = []; hiddenMineCells = []; burstingGlows = []; bridgeTurns = [:]; headTurns = [:]
        active = nil
        computerProgress = nil; computerBarStored = 0; computerBarShown = -1
        blobs.clear()
        experienceNotice = nil
        floatingNumbers = []
        pendingNumbers = []
        pendingVictims = []
        pendingVolleys = []
        pendingSwaps = []
        waitingMarks = [:]
        pendingFires = []; hiddenFireCells = []; burningMineCells = []
        eventMessage = nil
        eventView = nil
        cinematic = nil
        pointOfView = nil
        walkFocus = nil
        pendingBlasts = [:]
        pendingAppearances = []
        insertedByScript = []
        riders = []
        ridingMarks = [:]
        heldBack = [:]
        appearCells = [:]
        hiddenOrigins = [:]
    }

    // MARK: Queue

    private enum HurtSource { case alone, shot, blast }

    public func enqueue(_ happenings: [GameState.Happening]) {
        var previous: GameState.Happening?
        // Whose list a `.hurt` belongs to: the last shot's, or the last blast's (`group` is its step in the queue, once it has one). Any other happening but a word over a cell ends it.
        var source = HurtSource.alone, group: Int?
        var shoots = false, swapped = false   // a shot is in this list; the last change of a unit went into it
        for happening in happenings {
            defer { previous = happening }
            switch happening {
            case .shot: source = .shot
            case .blast, .exploded: source = .blast; group = nil
            case .hurt, .damageNumber, .ignited, .volley: break
            default: source = .alone
            }
            switch happening {
            case .moved(let unit, let path):
                // `markedUnits` is still the picture from before what is being queued (`PlaySession.refresh` comes after).
                if !walkers.contains(unit) { waitingMarks[unit] = markedUnits[unit] }
                queue.append(.walk(unit: unit, path: path))
            case .jumped(let unit, let from, let to):
                if !walkers.contains(unit) { waitingMarks[unit] = markedUnits[unit] }
                queue.append(.jump(unit: unit, from: from, to: to))
            case .shot(let attacker, let target, let hit, let killed, let melee, let weapon, let experience, let levels):
                queue.append(.shoot(attacker: attacker, target: target, hit: hit, killed: killed, melee: melee, weapon: weapon, experience: experience))
                pendingNumbers.append([])
                pendingVictims.append([])
                pendingVolleys.append([])
                pendingSwaps.append([])
                shoots = true
                pendingFires.append(Scorch())
                if levels > 0 { queue.append(.skillUp(unit: attacker, levels: levels)) }
            case .weaponAlert(let unit, let hot): queue.append(.alert(unit: unit, hot: hot))
            case .malfunction(let unit, let kind): queue.append(.malfunction(unit: unit, kind: kind))
            case .defenceFire(let unit): reactionShooters.insert(unit)
            case .ignited(let cells, let mines):   // the last shot's fires: not drawn (and the mines they replace still are) until its flames have arrived
                if !pendingFires.isEmpty {
                    pendingFires[pendingFires.count - 1].fires.formUnion(cells); hiddenFireCells.formUnion(cells)
                    pendingFires[pendingFires.count - 1].mines.formUnion(mines); burningMineCells.formUnion(mines)
                }
            case .opened(let cell, let tube, let sound):
                if doorPoses[cell] == nil { doorPoses[cell] = 0 }
                queue.append(.opening(cell: cell, tube: tube, sound: sound))
            case .crushedWall(let cell, let cells):
                wallDraws[cell] = 0   // the state has it gone already; it stands until its turn comes
                queue.append(.wallCrush(cell: cell, cells: cells))
            case .bridgeMoved(let cell, let from, let to):
                if bridgeTurns[cell] == nil { bridgeTurns[cell] = Float(from) }
                queue.append(.drawbridge(cell: cell, from: from, to: to))
            case .doorMoved(let cell, let opening):
                if doorPoses[cell] == nil { doorPoses[cell] = opening ? 0 : 1 }
                queue.append(.doorSlide(cell: cell, opening: opening))
            case .healed(let unit, let amount): queue.append(.heal(unit: unit, amount: amount))
            case .poisoned(let unit): queue.append(.poison(unit: unit))
            case .moveWorld(let eye, let target, let frames, let step): queue.append(.moveWorld(eye: eye, target: target, frames: frames, step: step))
            case .found(let unit, let message, let cell): queue.append(.found(unit: unit, message: message, cell: cell))
            case .levered(let unit, let cell, let down):
                if doorPoses[cell] == nil { doorPoses[cell] = down ? 0 : 1 }     // the handle stays as it was until its turn comes
                queue.append(.lever(unit: unit, cell: cell, down: down))
            case .planted(let unit, let cell): queue.append(.planted(unit: unit, cell: cell))
            case .glowBurst(let cell, let victims, let first, let offset):
                // The state has lost the glow already; it stays in the picture (flashing, kind 1) until its burst comes up in the playback (`burstingGlows`).
                burstingGlows.append(GameState.Glow(cell: cell, kind: 1, offset: offset))
                queue.append(.glowBurst(cell: cell, victims: victims, first: first))
            case .transformed(let unit, let cell):
                swapped = shoots && !pendingSwaps.isEmpty
                if swapped { pendingSwaps[pendingSwaps.count - 1].append(Swap(old: unit, cell: cell)) } else { queue.append(.transform(unit: unit)) }
            case .blast(let cell): queue.append(.effect(cell: cell, kind: 1))
            case .stood(let unit, let cell):
                // A unit the squad did not see as this began: the state may have it in sight already, but no figure is made before its own walk, jump or shot.
                if figures[unit] == nil {
                    pendingAppearances.insert(unit)
                    if !walkers.contains(unit) { waitingMarks[unit] = markedUnits[unit] }
                }
                queue.append(.stood(unit: unit, cell: cell))
            case .rose(let unit, let hole, let spot, let body, let screams): queue.append(.rise(unit: unit, hole: hole, spot: spot, body: body, screams: screams))
            case .fell(let unit, let cell, let height, let screams): queue.append(.roofFall(unit: unit, cell: cell, height: height, screams: screams))
            case .appeared(let unit, let cell):
                pendingAppearances.insert(unit)
                // The unit that takes a transformed one's place (a Squee'Coo hit down to five) stands there at once: the change has no step of the new unit's own.
                if case .transformed(_, let at)? = previous, at == cell {
                    if swapped { pendingSwaps[pendingSwaps.count - 1][pendingSwaps[pendingSwaps.count - 1].count - 1].new = unit; continue }
                    appearsAtOnce.insert(unit)
                }
                queue.append(.appear(unit: unit, cell: cell))
            case .exploded(let unit, let cell, let model):
                pendingBlasts[unit] = (cell, model)
                queue.append(.barrel(unit: unit, cell: cell, model: model))
            case .defused(let cell): queue.append(.effect(cell: cell, kind: 2))
            case .shielded(let cell): queue.append(.sparks(cell: cell))
            case .paraBombs(let drops, let camera, let mines):
                hiddenMineCells.formUnion(mines)   // the bombs come first, the mines are laid after them (`0x470803`)
                queue.append(.paraBombs(drops: drops, camera: camera, mines: mines))
            case .pushed(let unit, let pusher, let from, let path, let fell):
                if let model = objectModels[unit] {
                    let size = Battlefield.cellSize
                    let (x, z) = (Float(from.x) * size, Float(from.y) * size)
                    pushed[unit] = (model: model, position: SIMD3(x, ground(x, z), z))
                    queue.append(.push(unit: unit, pusher: pusher, from: from, path: path, fell: fell))
                }
            case .platform(let origin, let centre, let step, let distance, let carried, let objects):
                // The units on the platform stay as the sight left them while it slides: the executable's routine (`0x412a00`) neither shows nor hides one and rebuilds no sight before the loop (`0x412cee`...`0x412e25`), which moves every
                // rider's model whatever its draw state (`0x4050a0`). A unit the squad sees rides as its figure, a detected one as its spike, and one no soldier sees is not drawn (`0x407132` draws the kinds 1 and 3 only).
                for unit in carried where !riders.contains(unit) && figures[unit] == nil {
                    if let cell = markedUnits[unit] { ridingMarks[unit] = SIMD2(Float(cell.x), Float(cell.y)) * Battlefield.cellSize }
                    pendingAppearances.insert(unit)   // the reconcile must not make its figure on the landing cell the state already has it on
                }
                riders.formUnion(carried)
                for unit in carried { heldBack[unit] = (heldBack[unit] ?? .zero) &+ GridPoint(step.x * distance, step.y * distance) }
                registerPlatform(origin: origin, centre: centre, delta: step, distance: distance, objects: objects)
                queue.append(.platform(origin: origin, centre: centre, step: step, distance: distance, carried: carried, objects: objects))
            case .elevator(let cell, let delta):
                // The state is final when the playback is queued: until the ride runs, the cell is drawn where it was.
                elevatorLag[cell, default: 0] -= Float(delta)
                queue.append(.elevator(cell: cell, delta: delta))
            case .bridgeFall(let centre, let frames, let units):
                bridgeFalls[centre] = BridgeFall()
                queue.append(.bridge(centre: centre, frames: frames, units: units))
            case .headTurned(let cell, let angle):
                if headTurns[cell] == nil { headTurns[cell] = angle == 0 ? 2048 : 0 }   // the head stands as it was until its turn comes
                queue.append(.headTurned(cell: cell, angle: angle))
            case .barrierBeam(let tower, let direction, let length, let victims): queue.append(.barrierBeam(tower: tower, direction: direction, length: length, victims: victims))
            case .camera(let eye, let target): queue.append(.camera(eye: eye, target: target))
            case .cameraCircle(let center, let height): queue.append(.cameraCircle(center: center, height: height))
            case .hurt(let unit, let killed, let weapon):
                let casualty = Casualty(unit: unit, killed: killed, weapon: weapon)
                if source == .shot, !pendingVictims.isEmpty { pendingVictims[pendingVictims.count - 1].append(casualty) }
                else if source == .blast, let at = group, case .hurt(let others) = queue[at] { queue[at] = .hurt(others + [casualty]) }
                else { group = queue.count; queue.append(.hurt([casualty])) }
            case .volley(let cells): if !pendingVolleys.isEmpty { pendingVolleys[pendingVolleys.count - 1] = cells }
            case .damageNumber(let cell, let kind): if !pendingNumbers.isEmpty { pendingNumbers[pendingNumbers.count - 1].append((cell, kind)) }
            case .turned(let unit, let facing): queue.append(.turned(unit: unit, facing: facing))
            case .progress(let done, let total): queue.append(.progress(done: done, total: total))
            }
        }
    }

    /// Moves the playback on to `now`. Returns false once nothing is left to play (the caller then
    /// reconciles with the state).
    public func advance(now: Double) -> Bool {
        var budget = 8   // steps that finish at once (no figure) do not stall a frame
        while budget > 0 {
            budget -= 1
            if active == nil {
                guard !queue.isEmpty else { return settleDown(now: now) }
                active = begin(queue.removeFirst(), now: now)
                if active == nil { continue }
            }
            if step(&active!, now: now) { return true }
            finish(active!)
            active = nil
        }
        // The budget may run out on the last step: the playback must not count as done before it has been closed (the caller does not come back once nothing is busy).
        return active == nil && queue.isEmpty ? settleDown(now: now) : true
    }

    /// Nothing is left to play. The computer's move is over: the bar goes before the player can give orders again. Returns true while effects still live.
    private func settleDown(now: Double) -> Bool {
        computerProgress = nil; computerBarStored = 0; computerBarShown = -1
        walkFocus = nil
        doorPoses = [:]; bridgeTurns = [:]; headTurns = [:]
        blobs.advance(to: now)
        return !blobs.isEmpty
    }

    private func begin(_ step: Step, now: Double) -> Active? {
        switch step { case .walk, .progress, .appear, .stood, .turned: break; default: walkFocus = nil }   // the view keeps looking at the walker through the bar's steps, and gives it up for a shot or an effect
        switch step {
        case .progress(let done, let total):
            // `0x47da00`: the bar shows the larger of the new count and the one stored before (the stored one is then replaced by the new).
            let lit = 21 * done / max(total, 1)
            let shown = max(lit, computerBarStored)
            let changed = shown != computerBarShown
            computerBarStored = lit; computerBarShown = shown
            computerProgress = (done: Self.countFor(lit: shown, total: total), total: total)
            var active = Active(step: step, started: now, last: now)
            active.hold = done >= total ? 0.35 : (changed ? 1.0 / Self.drawsPerSecond : 0)
            return active
        case .stood(let unit, let cell):
            hiddenOrigins[unit] = cell
            return nil
        case .turned(let unit, let facing):
            figures[unit]?.yaw = Float(facing.rawValue) * .pi / 4   // at once: `0x4792a0` sets the model's heading
            return nil
        case .walk(let unit, let path):
            waitingMarks[unit] = nil
            revealAppeared(unit)
            // A unit the squad never saw has no figure; one that walks into sight (and is shot in defence there) gets it where it started, so the move and the shot are shown.
            if figures[unit] == nil, let origin = hiddenOrigins.removeValue(forKey: unit), computerUnits.contains(unit), let end = path.last, seenAt?(unit, end) == true, let model = modelNames[unit] {
                let facing = Facing(delta: (path.first ?? end) &- origin)?.rawValue ?? 0
                figures[unit] = Figure(modelName: model.name, banner: model.banner, x: Float(origin.x) * Battlefield.cellSize, z: Float(origin.y) * Battlefield.cellSize, yaw: Float(facing) * .pi / 4)
            }
            hiddenOrigins[unit] = nil
            guard let figure = figures[unit], let actor = actors[figure.modelName] else { return nil }
            var active = Active(step: step, started: now, last: now)
            // The step function `0x40ebb0` sets the camera each draw for every unit that walks, the player's too (the eye stays, the aim follows the walker's head); a computer unit's only when it is shown (below).
            active.watch = !computerUnits.contains(unit)
            if !computerUnits.contains(unit) {
                active.pov = ownWalkLook.eyes; active.wide = ownWalkLook.wide; active.watch = !ownWalkLook.eyes
                ownWalkLook = (false, false)
            }
            active.waypoints = [SIMD2(figure.x, figure.z)] + path.map { SIMD2(Float($0.x) * Battlefield.cellSize, Float($0.y) * Battlefield.cellSize) }
            // The executable's rule for a computer unit's move (`0x46e220`): it is shown only while "Enemy Move" is on and the unit is in sight at the start or at the end; if it starts in sight the view stays as it is,
            // if it starts out of sight and ends in sight the camera goes into its eyes; every other move happens without being shown.
            if computerUnits.contains(unit), let seenAt, let end = path.last {
                let size = Battlefield.cellSize
                let origin = GridPoint(Int((figure.x / size).rounded()), Int((figure.z / size).rounded()))
                let seenStart = seenAt(unit, origin), seenEnd = seenAt(unit, end)
                if !enemyMoveShown || (!seenStart && !seenEnd) {
                    active.waypoints = [SIMD2(Float(end.x) * size, Float(end.y) * size)]
                    figures[unit]?.x = Float(end.x) * size; figures[unit]?.z = Float(end.y) * size
                    return active
                }
                active.pov = !seenStart && seenEnd
                active.watch = seenStart
            }
            if let walking = actor.walking { figures[unit]?.clip = Clip(animation: walking, started: now, loops: true) }
            return active
        case .jump(let unit, let from, _):
            waitingMarks[unit] = nil
            hiddenOrigins[unit] = nil
            revealAppeared(unit)
            // An alien the squad does not see is shown for the flight all the same (`0x411460` sets it visible first).
            if figures[unit] == nil, let model = modelNames[unit] {
                figures[unit] = Figure(modelName: model.name, banner: model.banner, x: Float(from.x) * Battlefield.cellSize, z: Float(from.y) * Battlefield.cellSize, yaw: 0)
            }
            guard figures[unit] != nil else { return nil }
            // A computer unit takes off with one of the aliens' cries in place of `jump.wav` (`0x411708`, `0x41193f`: `rand(0, 3)`).
            onSound?(computerUnits.contains(unit) ? "jump:s_ali_\(EngineRandom.value(0, 3))" : "jump")
            return Active(step: step, started: now, last: now)
        case .shoot(let attacker, let shotAt, _, _, _, _, _):
            revealAppeared(attacker); revealAppeared(shotAt)
            waitingMarks[attacker] = nil   // shown for its shot: no spike beside the figure
            let numbers = pendingNumbers.isEmpty ? [] : pendingNumbers.removeFirst()
            let others = pendingVictims.isEmpty ? [] : pendingVictims.removeFirst()
            let scorch = pendingFires.isEmpty ? Scorch() : pendingFires.removeFirst()
            let swaps = pendingSwaps.isEmpty ? [] : pendingSwaps.removeFirst()
            let volley = pendingVolleys.isEmpty ? [] : pendingVolleys.removeFirst()
            // The shooter is made visible before it fires (`0x46b643` calls `0x479370 (unit, 0)`), so an alien the squad does not see is shown for its shot; `.stood` told where it is.
            if let origin = hiddenOrigins.removeValue(forKey: attacker), figures[attacker] == nil, computerUnits.contains(attacker), let model = modelNames[attacker] {
                var figure = Figure(modelName: model.name, banner: model.banner, x: Float(origin.x) * Battlefield.cellSize, z: Float(origin.y) * Battlefield.cellSize, yaw: 0)
                if case .shoot(_, let target, _, _, _, _, _) = step, let goal = figures[target] ?? cellFigure(target) { figure.yaw = Self.heading(from: figure, to: goal) }
                figures[attacker] = figure
            }
            guard figures[attacker] != nil else {
                if !others.isEmpty { queue.insert(.hurt(others), at: 0) }
                settle(scorch)
                apply(swaps)
                return nil
            }
            var active = Active(step: step, started: now, last: now)
            active.swaps = swaps
            active.numbers = numbers
            active.others = others
            active.volley = volley
            active.scorch = scorch
            return active
        case .opening(_, _, let sound):
            onSound?(sound)
            return Active(step: step, started: now, last: now)
        case .drawbridge:
            onSound?("drawbridge-loop")   // `0x410da0` plays `drawbridge.wav` with the looping flag (`0x417710 (handle, 1)`) through the 80 draws and stops it after them (`0x417750`)
            return Active(step: step, started: now, last: now)
        case .doorSlide:
            // The door sequence (`0x410a20`) plays `door.wav` with DirectSound's looping flag (`0x410cc2`: `0x417710(handle, 1)`) through its ten draws and stops it after them (`0x410d1f`: `0x417750`): half a second at 20 draws a second, so the 0.68 s file is cut off.
            onSound?("door-loop")
            return Active(step: step, started: now, last: now)
        case .alert(let unit, let hot):
            guard figures[unit] != nil else { return nil }
            cinematic = Cinematic(unit: unit, hot: hot, progress: 0)
            arrowRing(around: unit)
            onSound?("jammed")
            return Active(step: step, started: now, last: now)
        case .malfunction(let unit, let kind):
            guard let figure = figures[unit] else { return nil }
            var circle = Cinematic(unit: unit, hot: false, progress: 0)
            circle.malfunction = kind
            cinematic = circle
            arrowRing(around: unit)
            // `0x40f420` (read again): every kind has the message with its sound (`explosion.wav`, `jammed.wav`, `damage.wav`) and the camera's circle with the ring of arrows; **only kind 1** ("technical problems", the branch `0x40f6a6`) goes on to
            // the fire explosion on the cell (`0x429a80 (x, y, 4)`), the blood of a hit on the soldier (`0x420d80`, mode 0) and hides his model (`0x405320 (model, 5)`). A jammed or damaged weapon (kinds 2 and 3) shows only the message.
            onSound?(kind == 1 ? "explosion" : kind == 2 ? "jammed" : "damage")
            let (x, z) = (figure.x, figure.z)
            blobs.advance(to: now)
            if kind == 1 {
                blobs.fireExplosion(x: x, z: z, floor: ground(x, z))
                spawnEffects(at: figure, unit: unit, killed: false, now: now, weapon: nil)
            }
            let active = Active(step: step, started: now, last: now)
            // Technical problems kill the shooter (`0x46d33c`...`0x4779c0`): its model is hidden as the fire and blood start (`0x40f776`, status 5), before the camera circles the cell.
            if kind == 1 { figures[unit] = nil }
            return active
        case .heal(let unit, let amount):
            guard let figure = figures[unit] else { return nil }
            cinematic = Cinematic(unit: unit, hot: false, progress: 0, healAmount: amount)
            let trait = traits[unit] ?? (large: false, species: 1, height: 1600)
            blobs.healCircle(x: figure.x, z: figure.z, floor: ground(figure.x, figure.z), height: trait.height, large: trait.large)
            onSound?("heal")
            return Active(step: step, started: now, last: now)
        case .poison(let unit):
            // `0x40f8f0`: the same sequence as the heal (the eye 6400 away turning -40 units a frame), with the skulls of `0x4232e0`, the sound of the alerts (`jammed.wav`) and `Txtmod_h` 5.
            guard let figure = figures[unit] else { return nil }
            cinematic = Cinematic(unit: unit, hot: false, progress: 0, poisoned: true)
            let trait = traits[unit] ?? (large: false, species: 1, height: 1600)
            blobs.skullCircle(x: figure.x, z: figure.z, floor: ground(figure.x, figure.z), height: trait.height, large: trait.large)
            onSound?("jammed")
            return Active(step: step, started: now, last: now)
        case .moveWorld(let eye, let target, _, _):
            // The sounds `platform.wav` and `platform2.wav` start it (`0x40f259`, `0x40f29f`); the scenery's offset is 0 at the first draw.
            worldSlide = WorldSlide(eye: eye, target: target, shift: .zero)
            onSound?("platform-loop")
            platformEnded = false
            return Active(step: step, started: now, last: now)
        case .skillUp(let unit, let levels):
            guard figures[unit] != nil else { return nil }
            cinematic = Cinematic(unit: unit, hot: false, progress: 0, skillLevels: levels)
            arrowRing(around: unit)
            onSound?("skill")
            return Active(step: step, started: now, last: now)
        case .hurt(let casualties):
            guard casualties.contains(where: { figures[$0.unit] != nil }) else { return nil }
            var active = Active(step: step, started: now, last: now)
            strike(casualties, &active, now: now)
            resultSounds(casualties.map { (unit: $0.unit, killed: $0.killed) }, weapon: casualties.first?.weapon ?? -1)   // a blast ends in the same routine as a shot (`0x40bd70`)
            return active
        case .planted(_, let cell):
            let size = Battlefield.cellSize
            let (x, z) = (Float(cell.x) * size, Float(cell.y) * size)
            blobs.advance(to: now)
            blobs.mineBurst(x: x, z: z, floor: ground(x, z))
            return Active(step: step, started: now, last: now)
        case .glowBurst(let cell, let victims, let first):
            burstingGlows.removeAll { $0.cell == cell }   // the glow goes as its sparks begin
            onBlast?()
            let size = Battlefield.cellSize
            let (x, z) = (Float(cell.x) * size, Float(cell.y) * size)
            // The camera (`0x415b0c`...`0x415b55`): with victims, and not for the turn start's first burst, the unit-view camera 9 half-cells behind and 7 up from the first of them (`0x4529d0 (x, y, 9, 7, 1, 1)`); otherwise a glide to the
            // cell's object (floor height) from the camera's own eye raised to at least 12,800 (`0x41590c`...), the first burst's eye turned about it until it sees it (`0x453510`, the user view's wall test).
            if !first, let victim = victims.first, let figure = figures[victim] { unitViewCamera(of: figure, unit: victim, back: 9, up: 7) }
            else { cameraRequest = CameraRequest(eye: nil, target: SIMD3(x, ground(x, z), z), liftEye: 12800, wallTest: first) }
            onSound?("gfire")
            blobs.advance(to: now)
            blobs.glowBurst(x: x, z: z, floor: ground(x, z))
            return Active(step: step, started: now, last: now)
        case .push(let unit, let pusher, let from, _, _):
            // `0x46d530`: the camera looks from the soldier's cell at the thing (`0x40eee0`, both at his eye height over their floors), `bomber.wav` loops (`0x416470`, stopped by `0x416a90`), dust each draw.
            let size = Battlefield.cellSize
            let height = traits[pusher]?.height ?? 1600
            let target = SIMD3(Float(from.x) * size, ground(Float(from.x) * size, Float(from.y) * size) + height, Float(from.y) * size)
            if let figure = figures[pusher] { cameraRequest = CameraRequest(eye: SIMD3(figure.x, ground(figure.x, figure.z) + height, figure.z), target: target) }
            else { cameraRequest = CameraRequest(eye: nil, target: target) }
            pushDustDraw = 0
            pushDustStopped = false
            blobs.advance(to: now)
            onSound?("push-loop")
            _ = unit
            return Active(step: step, started: now, last: now)
        case .platform(let origin, let centre, let delta, let distance, let carried, let objects):
            // `0x412a00`: the camera glides to look at the platform's model (`0x40eee0` with the eye it had), `platform.wav` loops (`0x417710(handle, 1)`), then each draw moves the model, the units on it and the objects of its cells 320 units, sets the camera on the model
            // (`0x403560`) and lets the dust out (`0x4234c0`).
            let size = Battlefield.cellSize
            platformLag[origin] = SIMD2(-Float(delta.x * distance) * size, -Float(delta.y * distance) * size)
            for cell in objects { groundObjectLag[cell] = platformLag[origin] }
            platformCarried = [:]
            for unit in carried { if let figure = figures[unit] { platformCarried[unit] = SIMD2(figure.x, figure.z) } }
            carriedMarks = ridingMarks.filter { carried.contains($0.key) }
            platformDraw = 0
            let (x, z) = (Float(centre.x) * size, Float(centre.y) * size)
            // The platform's top is the floor at its landing (its cells got the prop's height there when the command ran).
            platformSlide = (x, z, floorAt(x + Float(delta.x * distance) * size, z + Float(delta.y * distance) * size))
            cameraRequest = CameraRequest(eye: nil, target: SIMD3(x, ground(x, z), z))
            blobs.advance(to: now)
            onSound?("platform-loop")
            platformEnded = false
            return Active(step: step, started: now, last: now)
        case .elevator(let cell, _):
            // `0x4125d0`: the camera glides to look at the model with the eye it had (`0x40eee0`), `elevator.wav` loops, then each draw moves model, unit and cell 800 and puts the camera on the model (`0x403560`).
            elevatorStart = elevatorLag[cell] ?? 0
            elevatorDraw = 0
            cameraRequest = CameraRequest(eye: nil, target: elevatorTarget(cell))
            blobs.advance(to: now)
            onSound?("elevator-loop")
            elevatorRunning = true
            return Active(step: step, started: now, last: now)
        case .bridge(let centre, _, _):
            // `0x414a70`: `bridge2.wav`, the camera (kept, to be put back) glides onto the bridge model keeping its eye, then each draw drops the model 3,360 and turns it, drops the units on it, jostles them and sinks the eye.
            let size = Battlefield.cellSize
            let (x, z) = (Float(centre.x) * size, Float(centre.y) * size)
            blobs.advance(to: now)
            onSound?("bridge2")
            cameraRequest = CameraRequest(eye: nil, target: SIMD3(x, ground(x, z), z), remember: true)
            var started = Active(step: step, started: now, last: now)
            started.tiltRate = { let r = EngineRandom.value(-2, 4); return r == 0 ? -1 : r }()   // `rand (-2, 4)` is -2 + r x 4, truncated: -1, 0 or 1; 0 is taken as -1 (`0x414d18`)
            return started
        case .headTurned(let cell, let angle):
            headTurns[cell] = angle
            return nil
        case .barrierBeam(let tower, let direction, let length, let victims):
            let size = Battlefield.cellSize
            let (x, z) = (Float(tower.x) * size, Float(tower.y) * size)
            blobs.advance(to: now)
            let towerHeight = wallHeight(tower) ?? ground(x, z)   // the tower cell's object, not the floor under it (`0x428a04`): the beam leaves the emitter head
            blobs.barrierBeam(x: x, z: z, floor: towerHeight, step: [SIMD2(0, 1), SIMD2(-1, 0), SIMD2(0, -1), SIMD2(1, 0)][min(max(direction, 0), 3)], count: length)
            onSound?("lbarrier")
            // Every unit in the beam dies in this frame, with no dying movement: sparks from its cell (`0x42ab40`), the laser hit on its figure (`0x42a9d0`), and the figure is taken away (`0x4779c0`).
            for victim in victims {
                let (cellX, cellZ) = (Float(victim.cell.x) * size, Float(victim.cell.y) * size)
                blobs.deathSparks(x: cellX, z: cellZ, floor: ground(cellX, cellZ))
                let figure = figures[victim.unit]
                let (hitX, hitZ) = (figure?.x ?? cellX, figure?.z ?? cellZ)
                blobs.laserHit2(x: hitX, z: hitZ, height: ground(hitX, hitZ) + (figure?.lift ?? 0))
                figures[victim.unit] = nil
            }
            // The camera keeps its eye and glides to the middle victim's cell (the number listed halved), or to the tower when the beam crossed nobody (`0x413802`, `0x41391f`); it is not put back.
            let looked = victims.isEmpty ? tower : victims[victims.count / 2].cell
            let (targetX, targetZ) = (Float(looked.x) * size, Float(looked.y) * size)
            cameraRequest = CameraRequest(eye: nil, target: SIMD3(targetX, wallHeight(looked) ?? ground(targetX, targetZ), targetZ))
            return Active(step: step, started: now, last: now)
        case .paraBombs(let drops, let camera, _):
            // `0x415e90`: the bomber is made (`0x42a8e0`) with `bomber.wav` looping, and the camera sits at (-16,000, 0) at 320,000 up (the script's camera 0; 80,000 for 1) looking at the first live blob a draw at a time until the bomber's life is out
            // (`[0x4fe63c]`); then `0x4160f0` makes the bombs (`0x42b070`) and the camera loop of the bombs follows: `SetCamera (0, 0, 3,200, x, y, min (z, 8,000))` at the first live blob until a bomb has landed, after that the picture is drawn until no blob is left,
            // a landing playing `crush.wav` (three voices in turn). The bomber is a model of world E00 (`L069EE00`), the world of the two maps that drop bombs; a world without it gets the bombs at once.
            blobs.advance(to: now)
            paraBombPlan = (drops, camera)
            if model("L069EE00.3DI") != nil {
                blobs.bomber()
                paraBombFlying = true
                onSound?("push-loop")
                updateParaBombCamera()
            } else {
                startParaBombs()
            }
            return Active(step: step, started: now, last: now)
        case .sparks(let cell):
            let size = Battlefield.cellSize
            let (x, z) = (Float(cell.x) * size, Float(cell.y) * size)
            blobs.advance(to: now)
            blobs.plasmaSparks(x: x, z: z, height: ground(x, z) + 1600)
            return Active(step: step, started: now, last: now)
        case .effect(let cell, let kind):
            let size = Battlefield.cellSize
            let (x, z) = (Float(cell.x) * size, Float(cell.y) * size)
            blobs.advance(to: now)
            let floor = wallHeight(cell) ?? ground(x, z)   // an explosion pack goes off on a grate, a wall
            if kind == 1 { blobs.fireExplosion(x: x, z: z, floor: floor); blobs.shockWave(x: x, z: z, floor: floor, mode: 2) }
            else { blobs.mineDefuse(x: x, z: z, floor: ground(x, z)); onSound?("mine") }   // `PlayDestroyMineSequence` (`0x416de0`) plays `mine.wav`
            return Active(step: step, started: now, last: now)
        case .transform(let unit):
            figures[unit] = nil
            return nil
        case .appear(let unit, let cell):
            insertedByScript.insert(unit)
            // The script's `InsertUnit` makes the unit; it is drawn from its own first step on (a walk, a shot, a jump: `revealAppeared`), not from here: two aliens a script inserts one after the other stood on the ground, gun in hand,
            // while the first one acted (the user's report of `_C_103`'s second jumper), and the original shows the alien where it starts when its own move begins. Until then it stays pending (not drawn); the reconcile after the playback decides for one that never acts.
            appearCells[unit] = cell
            // A unit of the squad's side (Dr. Reich, whom the script inserts when his door is opened) is not hidden in the fog and acts at no step of its own, so it stands there from the moment it is made: the camera that comes to show it finds it.
            if appearsAtOnce.remove(unit) != nil || (!computerUnits.contains(unit) && modelNames[unit] != nil) { revealAppeared(unit) }
            return nil
        case .rise(let unit, let hole, let spot, let body, let screams):
            // The unit is made first (`InsertUnit`), then `0x411fb0` puts its model on the hole's cell 3,200 and its body height under the floor and the sounds are loaded. The camera keeps the eye it had.
            let size = Battlefield.cellSize
            pendingAppearances.remove(unit); appearCells[unit] = nil
            if figures[unit] == nil, let model = modelNames[unit] { figures[unit] = Figure(modelName: model.name, banner: model.banner, x: Float(hole.x) * size, z: Float(hole.y) * size, yaw: 0) }
            figures[unit]?.lift = -(3200 + body)
            blobs.advance(to: now)
            // The sounds (`0x411fb0`): the scream is loaded first and played at once only for a unit whose figure slot is odd (`test [unit + 0x4b], 1`: the byte is the slot `0x406500` gave the figure, so the bit is the slot's parity, in effect an odd record
            // here); then the glide to the camera it already has, 4 draws of waiting for those units, and `crush.wav` plays for every unit.
            riseScreams = screams; riseCrushed = false
            if screams { onSound?("alien_scream") }
            // `0x422610` (before the model is put on the hole): the clods fly from the hole, 1,600 above the floor of the cell the alien lands on.
            blobs.groundBurst(x: Float(hole.x) * size, z: Float(hole.y) * size, height: ground(Float(spot.x) * size, Float(spot.y) * size) + 1600)
            return Active(step: step, started: now, last: now)
        case .roofFall(let unit, let cell, let height, let screams):
            // The unit is made (`InsertUnit`), its model put 160 above the roof height, the sounds are loaded; the scream of a unit with an odd figure slot plays at once, then the camera turns up to it with the eye it had (`0x40eee0`).
            let size = Battlefield.cellSize
            let (x, z) = (Float(cell.x) * size, Float(cell.y) * size)
            pendingAppearances.remove(unit); appearCells[unit] = nil
            if figures[unit] == nil, let model = modelNames[unit] { figures[unit] = Figure(modelName: model.name, banner: model.banner, x: x, z: z, yaw: 0) }
            figures[unit]?.lift = height - ground(x, z)
            blobs.advance(to: now)
            if screams { onSound?("alien_scream") }
            cameraRequest = CameraRequest(eye: nil, target: SIMD3(x, height, z))
            fallStart = nil; fallCrushed = false
            return Active(step: step, started: now, last: now)
        case .wallCrush(_, let cells):
            blobs.advance(to: now)
            onSound?("crushwall")
            for cell in cells {
                let (x, z) = (Float(cell.x) * Battlefield.cellSize, Float(cell.y) * Battlefield.cellSize)
                blobs.wallBurst(x: x, z: z, floor: ground(x, z))
            }
            return Active(step: step, started: now, last: now)
        case .barrel(let unit, _, _):
            // Normally the shot that killed the barrel already set it off at its impact (`playBlast`); a barrel set off by another's blast goes up here, in its turn.
            guard pendingBlasts[unit] != nil else { return nil }
            playBlast(of: unit, now: now)
            return Active(step: step, started: now, last: now)
        case .camera(let eye, let target):
            cameraRequest = CameraRequest(eye: eye, target: target)
            return Active(step: step, started: now, last: now)
        case .cameraCircle(let center, let height):
            cameraRequest = CameraRequest(eye: nil, target: center, circleHeight: height)
            if let unit = figures.first(where: { abs($0.value.x - center.x) < Battlefield.cellSize / 2 && abs($0.value.z - center.z) < Battlefield.cellSize / 2 })?.key { arrowRing(around: unit) }
            return Active(step: step, started: now, last: now)
        case .found(let unit, _, let cell):
            // The camera (`0x410780`): the camera as it is is kept, then glides (`0x40eee0`) to the eye over the soldier's cell, 4,000 above its floor, looking at the box, 800 above its floor; the window and the lid come when it has
            // arrived, and when they are done the camera glides back to what it kept (`0x410a02`).
            if let figure = figures[unit] {
                let size = Battlefield.cellSize
                let box = SIMD2(Float(cell.x) * size, Float(cell.y) * size)
                cameraRequest = CameraRequest(eye: SIMD3(figure.x, ground(figure.x, figure.z) + 4000, figure.z), target: SIMD3(box.x, ground(box.x, box.y) + 800, box.y), remember: true)
            }
            return Active(step: step, started: now, last: now)
        case .lever(let unit, let cell, _):
            // `0x416ad0`: the camera is kept, then glides (`0x40eee0`) to the eye over the soldier's cell at the height of the lever's mount (its floor + 3,200), looking at the lever at that height; the lever sounds and turns for 10 draws,
            // and the camera glides back to what it kept. The handle (the part's word +0x26, 80 a draw) turns through the 10 draws.
            // `0x416b90`...`0x416bdc`: both the eye's and the aim's height are the lever model's own z + 3,200 (`0x406f20` finds the model within 5,000 of the cell's object), and the aim is the model's own x and y: not the floor of
            // the cell, which for a lever in a wall is the wall's top.
            let size = Battlefield.cellSize
            let mount = leverMount(cell) ?? SIMD3(Float(cell.x) * size, ground(Float(cell.x) * size, Float(cell.y) * size), Float(cell.y) * size)
            let height = mount.y + 3200
            let eye = figures[unit].map { SIMD2($0.x, $0.z) } ?? SIMD2(mount.x, mount.z)
            cameraRequest = CameraRequest(eye: SIMD3(eye.x, height, eye.y), target: SIMD3(mount.x, height, mount.z), remember: true)
            return Active(step: step, started: now, last: now)
        }
    }

    /// The camera circles a soldier whose weapon ran hot or out of ammunition (`0x4104a0`): 40 frames, the eye turning by 100 angle units a frame about him, with the interface in its
    /// mode 3 (side buttons and unit panel gone) and the message in the picture.
    public struct Cinematic: Equatable {
        public var unit: Int
        public var hot: Bool
        /// 0...1 over the 40 frames.
        public var progress: Float
        /// Set when the camera circles a soldier whose skill level went up: by how many levels ("increased skill level n"); the interface stays as it is.
        public var skillLevels: Int? = nil
        /// Set when the camera circles a soldier who was healed: the hit points he gained. The eye is then 6400 away and turns the other way, 40 units a frame (`0x40fd18`).
        public var healAmount: Int? = nil
        /// Set when the camera circles a soldier standing on poison (`0x40f8f0`): the heal's camera, the message `Txtmod_h` 5.
        public var poisoned = false
        /// Set when the camera circles a soldier whose weapon failed (kind 1, 2 or 3, the messages `Txtmod_h` 14, 15 and 16).
        public var malfunction: Int? = nil
        /// Whether this is a weapon alert ("Weapon runs hot!" or "Out of ammo!"), not the camera circling for a skill level, a heal or the acid: only an alert has a message of its own to show in mode 3.
        public var isWeaponAlert: Bool { skillLevels == nil && healAmount == nil && !poisoned && malfunction == nil }
    }

    /// The ring of arrows a selection makes (`0x473920`, called after the selection's voice by `0x471a49`/`0x471a72` for a press on a soldier and by `0x471f4c` for the next-soldier selection).
    public func selectionRing(around unit: Int) { arrowRing(around: unit) }

    /// The ring of arrows (`0x422d40`) round a unit's cell.
    private func arrowRing(around unit: Int) {
        guard let figure = figures[unit] else { return }
        blobs.arrowCircle(x: figure.x, z: figure.z, floor: ground(figure.x, figure.z), large: traits[unit]?.large ?? false)
    }
    public private(set) var cinematic: Cinematic?

    /// While the script's `MoveWorld` plays: the camera (in the scenery's own places) and how far the units and effects are from where they stand, which is the way the scenery has gone, reversed (x, height, depth).
    public struct WorldSlide: Equatable {
        public var eye: SIMD3<Float>
        public var target: SIMD3<Float>
        public var shift: SIMD3<Float>
    }
    public private(set) var worldSlide: WorldSlide?
    private var platformEnded = true

    /// While a unit that is seen walks on the computer's turn, the camera is in its eyes (`0x46e41b`: camera mode 4, the eye on the walker at its body height, looking at where it goes at
    /// that height less 160; only when the option "Enemy Move" is on and the move is seen).
    public struct PointOfView: Equatable {
        public var eye: SIMD3<Float>
        public var target: SIMD3<Float>
        /// The wide lens (`0x4034e0 (4)`) goes with the walk of kind 2; the unit view's own walk has the normal one.
        public var wide = true
        /// One of the player's soldiers walks (shown whatever the "Enemy Move" option says).
        public var own = false
        /// Whose eyes these are (nil for a script's own camera, `eventView`).
        public var unit: Int? = nil
    }
    /// The view the player has up (`0x4536d0`, read at every step of a walk): the unit view sees a walker in sight through its eyes, the overview draws the map with its own camera whatever a walk does.
    public enum PlayerView { case other, unit, overview }
    public var playerView = PlayerView.other
    /// The walker that is not drawn because the picture is taken from its eyes: each step of the eyes' walk (`0x40ea30`) sets its model slot's status to 5 before and 1 after (`0x46e825` / `0x46e88a`,
    /// `0x46e8d2` / `0x46e937`).
    public var walkerBehindTheEyes: Int? {
        guard playerView != .overview, let view = pointOfView, view.own || enemyMoveShown else { return nil }
        return view.unit
    }
    /// How the player's next walk is shown (set by the screen before the order is given, taken by the walk's first step): the walker's eyes (`0x40ea30`; the unit view, or the walk of kind 2) with the wide lens or the normal one;
    /// otherwise the view follows him (`0x40ebb0`).
    public var ownWalkLook: (eyes: Bool, wide: Bool) = (false, false)
    public private(set) var pointOfView: PointOfView?
    /// While a unit flies with the jet pack (`0x411460`) the camera keeps the eye it had and looks at the unit (`SetCamera(saved eye, unit position)` each draw; the saved camera comes back after the landing): the unit's place (its floor point plus the lift).
    public private(set) var flightFocus: SIMD3<Float>?
    /// While a computer unit that is in sight at the start of its move walks (and until the next step that is not part of the move), the camera keeps its eye and looks at the walker's head (`0x40ebb0`).
    public private(set) var walkFocus: SIMD3<Float>?
    /// Whether the walker the view looks at is one of the player's soldiers (his own walk is followed whatever the "Enemy Move" option says).
    public private(set) var walkFocusIsOwn = false

    /// The progress of the computer's move (`0x47da00`): how many of the steps of units that are not the player's are done and how many there are. The panel shows it as a bar of 22 cells,
    /// 1 + 21 * done / total of them lit (`vp.LIB` 0 lit, 1 dark), with the sound `progress.wav` each time the count changes.
    public private(set) var computerProgress: (done: Int, total: Int)?
    /// A shot or blow begins (its fight animation starts; the weapon's sound plays there, `0x417710` at `0x40e217` just before the fight loop) and its hit or miss lands (the effects' moment).
    public var onShot: ((_ attacker: Int, _ weapon: Int, _ melee: Bool) -> Void)?
    /// The sounds' loudness in percent by number (`GameRules.soundVolumes`).
    public var soundVolumes: [Int: Int] = [:]
    private var cries = Cries()
    /// The coin of the attack camera (`0x40bfe5`: `rand(0, 10) >= 5.0` chooses the view behind the attacker, otherwise the one behind the target); replaceable for tests.
    /// The soldiers and aliens whose next shot is reaction fire (the happening before it).
    private var reactionShooters: Set<Int> = []
    public var shotCameraCoin: () -> Bool = { EngineRandom.value(0, 10) >= 5 }   // `rand (0, 10) >= 5`: 0...9, half and half
    public var onImpact: ((_ attacker: Int, _ target: Int, _ hit: Bool, _ killed: Bool) -> Void)?
    /// The units that are not the player's, so their steps count towards `computerProgress`.
    public var computerUnits: Set<Int> = []
    /// Whether the squad would see a computer unit on a cell, and the option "Enemy Move" (`Txtmod_h` 54): see `begin`.
    public var seenAt: ((Int, GridPoint) -> Bool)?
    /// Whether the camera sees a point of the scene (`0x453050` and `0x403960` in the attack function: on the screen and the camera's line to it clear) and whether the free camera is on (`0x4536d0 == 4`): what decides whether an alien's shot moves the camera.
    public var cameraSees: ((_ cellPoint: SIMD3<Float>, _ attacker: Bool) -> Bool)?
    public var cameraIsFree: (() -> Bool)?
    /// The doors, tubes and gates being moved by the steps of the queue, from shut (0) to open (1): they stay at the pose of their step until the whole queue is played (the state is ahead of the picture).
    public internal(set) var doorPoses: [GridPoint: Float] = [:]
    /// The drawbridge's first part's word while `Bridge` turns it (see `GameState.bridgeTurns`); the second part's is its negative.
    public internal(set) var bridgeTurns: [GridPoint: Float] = [:]
    /// The turn a laser tower's head is shown at while its change waits in the playback (see `GameState.headTurns`).
    public internal(set) var headTurns: [GridPoint: Int] = [:]
    /// The cells of the doors whose model has no hinged parts: they change height at once.
    public var instantDoors: Set<GridPoint> = []
    /// Shows every door at `pose` (0 shut, 1 open), for headless pictures.
    public func debugDoorPose(_ pose: Float, cells: [GridPoint]) { for cell in cells { doorPoses[cell] = pose } }
    public var enemyMoveShown = true
    private var computerBarStored = 0, computerBarShown = -1
    /// The smallest `done` that makes the bar show `lit` (of 21) steps for `total` units: the bar's cells are `1 + 21 * done / total`.
    private static func countFor(lit: Int, total: Int) -> Int {
        guard total > 0 else { return 0 }
        return (0...total).first { 21 * $0 / total >= lit } ?? total
    }
    /// The eye height (the unit type's height byte times 160) of the units whose walks are shown from their own eyes.
    public var eyeHeights: [Int: Float] = [:]
    /// What the camera shows is one draw of the battle's frame function, 20 a second (see `drawsPerSecond`).
    public static let cinematicFrames = 40
    /// Called with the name of a sound at the moment the stage starts something that makes one.
    public var onSound: ((String) -> Void)?

    /// Plays one step up to `now`; true while it is not over.
    private func step(_ active: inout Active, now: Double) -> Bool {
        let dt = Float(max(0, now - active.last))
        active.last = now
        switch active.step {
        case .found(_, let message, _):
            guard let shown = active.foundStart else {
                if now - active.started < 0.1 || cameraIsMoving() { return true }   // the glide to the box
                active.foundStart = now
                eventMessage = message
                return true
            }
            if active.foundBack == nil {
                if (now - shown) * Self.drawsPerSecond < Double(Self.cinematicFrames) { return true }
                active.foundBack = now
                eventMessage = nil
                cameraRequest = CameraRequest(eye: nil, target: nil, restore: true)
            }
            return now - (active.foundBack ?? now) < 0.1 || cameraIsMoving()   // the glide back
        case .lever(_, let cell, let down):
            guard let shown = active.foundStart else {
                if now - active.started < 0.1 || cameraIsMoving() { return true }   // the glide to the lever
                active.foundStart = now
                onSound?("lever")
                return true
            }
            if active.foundBack == nil {
                let turned = Float(min((now - shown) * Self.drawsPerSecond / 10, 1))
                doorPoses[cell] = down ? turned : 1 - turned
                if turned < 1 { return true }   // the 10 draws of the turn
                doorPoses[cell] = nil
                active.foundBack = now
                cameraRequest = CameraRequest(eye: nil, target: nil, restore: true)
            }
            return now - (active.foundBack ?? now) < 0.1 || cameraIsMoving()   // the glide back
        case .hurt:
            // The blast's effects play where they were spawned. The executable's loop (`0x40e2f2`) draws a frame, then goes on while the effects it counts are alive (`BlobSystem.isRunning`: `0x42b4a0`), the shooter's
            // animation has draws left (a blast has none) and the numbers' countdown (`0x4fc0a0`, only a shot's) is above 0, so at least one draw.
            blobs.advance(to: now)
            return blobs.isRunning || now - active.started < 1 / Self.drawsPerSecond
        case .drawbridge(let cell, let from, let to):
            // `0x410da0`: 80 draws, the part's word moving 12 a draw.
            let draw = min(Int(((now - active.started) * Self.drawsPerSecond).rounded(.down)), 80)
            let travelled: Float = Float(to - from) * Float(draw) / 80
            bridgeTurns[cell] = Float(from) + travelled
            if draw >= 80, !active.fired { active.fired = true; onSound?("drawbridge-stop") }
            return draw < 80
        case .doorSlide(let cell, let opening):
            let t = Float(min((now - active.started) * Self.drawsPerSecond / 10, 1))
            // A door with no hinged parts (world A's `L100EA00`) takes its new height at once, before the 10 draws (`0x410b88`, `0x410ba4`: 0 or +3,200); the draws only turn angle words that move nothing of it.
            if instantDoors.contains(cell) { doorPoses[cell] = opening ? 1 : 0 } else { doorPoses[cell] = opening ? t : 1 - t }
            if t >= 1, !active.fired { active.fired = true; onSound?("door-stop") }
            return t < 1
        case .opening(let cell, let tube, _):
            // 19 draws of the swing (`0x410f10`: the loop from 0 to 18); a tube starts `air_current.wav` and lets its smoke out (`0x423770`) at the tenth.
            let draw = Int(((now - active.started) * Self.drawsPerSecond).rounded(.down))
            if tube, draw >= 10, !active.fired {
                active.fired = true
                onSound?("air_current")
                let (x, z) = (Float(cell.x) * Battlefield.cellSize, Float(cell.y) * Battlefield.cellSize)
                blobs.advance(to: now)
                blobs.tubeSmoke(x: x, z: z, floor: wallHeight(cell) ?? ground(x, z))
            }
            blobs.advance(to: now)
            doorPoses[cell] = Float(min(Double(draw) / 19, 1))
            // After the swing a tube's command draws frames until no blob is left (`0x4110e5`...`0x4110f1`: `0x40b6f0`, `0x42b4a0`, round again), and only then frees its two sounds (`0x417750`) and lets the script go on, so the next
            // thing (the camera to the next grate, the alien) waits for the whole smoke (up to 25 ticks after the tenth draw).
            return draw < 19 || (tube && !blobs.isEmpty)
        case .turned:
            return false
        case .effect, .barrel, .appear, .stood, .transform:
            blobs.advance(to: now)
            return !blobs.isEmpty
        case .rise(let unit, let hole, let spot, let body, _):
            let size = Battlefield.cellSize
            let draw = min(Int(((now - active.started) * Self.drawsPerSecond).rounded(.down)), Self.riseDraws + Self.arcDraws)
            blobs.advance(to: now)
            if draw >= (riseScreams ? 4 : 0), !riseCrushed { riseCrushed = true; onSound?("crush") }
            // Draw d of the rise: the lift 1,120 higher each; then the arc: a fifth of the way from the hole to the cell each draw (the sixth passes it by a fifth) and a fifth of the height reached lower.
            let start = -(3200 + body)
            var (x, z, lift) = (Float(hole.x) * size, Float(hole.y) * size, start + Self.riseStep * Float(min(draw, Self.riseDraws)))
            if draw > Self.riseDraws {
                let k = Float(draw - Self.riseDraws)
                x += Float(spot.x - hole.x) * size * k / 5; z += Float(spot.y - hole.y) * size * k / 5
                lift -= (start + Self.riseStep * Float(Self.riseDraws)) * k / 5
            }
            if draw >= Self.riseDraws + Self.arcDraws {
                // The model is put on its own place and the landing dust (`0x4227c0`) goes up; the picture runs until the effects are gone.
                if !active.landed {
                    active.landed = true
                    figures[unit]?.x = Float(spot.x) * size; figures[unit]?.z = Float(spot.y) * size; figures[unit]?.lift = 0
                    blobs.landingDust(x: Float(spot.x) * size, z: Float(spot.y) * size, floor: ground(Float(spot.x) * size, Float(spot.y) * size))
                }
                return !blobs.isEmpty
            }
            figures[unit]?.x = x; figures[unit]?.z = z; figures[unit]?.lift = lift
            if draw > 0 { cameraRequest = CameraRequest(eye: nil, target: SIMD3(x, ground(x, z) + lift, z), set: true) }
            return true
        case .roofFall(let unit, let cell, let height, let screams):
            let size = Battlefield.cellSize
            let (x, z) = (Float(cell.x) * size, Float(cell.y) * size)
            let floor = ground(x, z)
            blobs.advance(to: now)
            // The glide first; then, for a unit that screamed, 4 draws; then `crush.wav` and the roof's pieces (`0x422460`), 5 draws, and the fall of 3,200 a draw with the camera on the model, down to the floor.
            guard let start = fallStart else {
                if now - active.started >= 0.1, !cameraIsMoving() { fallStart = now }
                return true
            }
            let wait = screams ? 4 : 0
            let draw = Int(((now - start) * Self.drawsPerSecond).rounded(.down))
            if draw < wait { return true }
            if !active.landed, !fallCrushed {
                fallCrushed = true
                onSound?("crush")
                blobs.roofBurst(x: x, z: z, height: height)
            }
            let falling = draw - wait - Self.fallPause
            if falling < 0 { return true }
            let level = height - Self.fallStep * Float(falling)
            if level > floor {
                figures[unit]?.lift = level - floor
                cameraRequest = CameraRequest(eye: nil, target: SIMD3(x, level, z), set: true)
                return true
            }
            // On the floor: `drop.wav` and the landing dust (`0x4227c0`); the picture runs until the effects are gone.
            if !active.landed {
                active.landed = true
                figures[unit]?.lift = 0
                onSound?("drop")
                blobs.landingDust(x: x, z: z, floor: floor)
            }
            return !blobs.isEmpty
        case .wallCrush(let cell, _):
            blobs.advance(to: now)
            wallDraws[cell] = Float(((now - active.started) * Self.drawsPerSecond).rounded(.down))
            return !blobs.isEmpty   // the loop ends with the last effect (`0x42b4a0`)
        case .cameraCircle:
            // The glide there (about 0.3 s), 40 draws of the circle and the glide back.
            return now - active.started < 0.3 + Double(Self.cinematicFrames) / Self.drawsPerSecond + 0.3
        case .progress:
            // Each call redraws the interface once (`0x47c2c0`), one draw (a twentieth of a second) here, so the bar's states show; the call that fills the bar is held for about a third of a second, so the full bar is seen
            // before the interface changes back (the original has no timed hold: its speed here is the machine's).
            return now - active.started < active.hold
        case .camera:
            // `0x40eee0` draws frames until the camera has arrived (a third of what is left each draw) and only then does the script go on (the door that opens next, the unit that is inserted next): the step lasts as long as the glide.
            return now - active.started < 0.1 || cameraIsMoving()
        case .headTurned:
            return false
        case .barrierBeam:
            // `0x40eee0` to the cell, then frames while any effect lives (`0x413829`, `0x41396a`).
            blobs.advance(to: now)
            return !blobs.isEmpty || now - active.started < 0.1 || cameraIsMoving()
        case .sparks:
            blobs.advance(to: now)
            return !blobs.isEmpty
        case .push(let unit, let pusher, let from, let path, let fell):
            let draws = path.count * 4 + (fell ? 50 : 0)
            let draw = min(Int(((now - active.started) * Self.drawsPerSecond).rounded(.down)), draws)
            let size = Battlefield.cellSize
            func centre(_ cell: GridPoint) -> SIMD2<Float> { SIMD2(Float(cell.x) * size, Float(cell.y) * size) }
            let rolled = min(draw, path.count * 4)
            // Each cell takes four draws (`0x46d822`...`0x46d868`): the model is set, then a third of the way is added, so they show it at 0, 1/3, 2/3 and the whole of the way, never past the cell; the dust is let out after the addition, a third ahead.
            func along(_ draw: Int, ahead: Int) -> SIMD2<Float> {
                let cell = draw / 4
                guard cell < path.count else { return centre(path[path.count - 1]) }
                let begin = cell == 0 ? centre(from) : centre(path[cell - 1])
                return begin + (centre(path[cell]) - begin) * (Float(draw % 4 + ahead) / 3)
            }
            var position = along(rolled, ahead: 0)
            var height: Float = 0
            if fell, draw > path.count * 4 {
                position = centre(path[path.count - 1])
                height = -320 * Float(draw - path.count * 4)
                if !pushDustStopped { pushDustStopped = true; onSound?("push-stop") }
            }
            pushed[unit]?.position = SIMD3(position.x, ground(position.x, position.y) + height, position.y)
            blobs.advance(to: now)
            while pushDustDraw < rolled {
                let puff = along(pushDustDraw, ahead: 1)
                pushDustDraw += 1
                blobs.pushDust(x: puff.x, z: puff.y, height: ground(puff.x, puff.y))
            }
            _ = pusher
            return draw < draws
        case .elevator(let cell, let delta):
            let draws = max(abs(delta) / 800, 1)
            guard let slideStart = active.slideStart else {
                if now - active.started < 0.1 || cameraIsMoving() { return true }   // the glide onto the model
                active.slideStart = now
                return true
            }
            let draw = min(Int(((now - slideStart) * Self.drawsPerSecond).rounded(.down)), draws)
            elevatorLag[cell] = elevatorStart + Float(delta) * Float(draw) / Float(draws)
            blobs.advance(to: now)
            if draw > elevatorDraw { elevatorDraw = draw; cameraRequest = CameraRequest(eye: nil, target: elevatorTarget(cell), set: true) }
            return draw < draws
        case .platform(let origin, let centre, let delta, let distance, _, let objects):
            let size = Battlefield.cellSize
            let draws = max(distance * 10, 1)
            guard let slideStart = active.slideStart else {
                if now - active.started < 0.1 || cameraIsMoving() { return true }   // the glide onto the platform
                active.slideStart = now
                return true
            }
            let draw = min(Int(((now - slideStart) * Self.drawsPerSecond).rounded(.down)), draws)
            let travelled = Float(draw) / Float(draws)
            let slide = SIMD2(Float(delta.x * distance), Float(delta.y * distance)) * size
            platformLag[origin] = -slide * (1 - travelled)
            for cell in objects { groundObjectLag[cell] = platformLag[origin] }
            for (unit, start) in platformCarried { figures[unit]?.x = start.x + slide.x * travelled; figures[unit]?.z = start.y + slide.y * travelled }
            for (unit, start) in carriedMarks { ridingMarks[unit] = start + slide * travelled }
            let (px, pz) = (Float(centre.x) * size + slide.x * travelled, Float(centre.y) * size + slide.y * travelled)
            if let top = platformSlide?.top { platformSlide = (px, pz, top) }
            blobs.advance(to: now)
            while platformDraw < draw { platformDraw += 1; blobs.platformDust(x: px, z: pz, height: ground(px, pz) + 1600) }
            // Each draw moves the model first and then `SetCamera (0x403560)` puts the camera on the eye it had before the glide, looking at the model: there is no draw 0, so the camera stays where the glide left it until the model has
            // moved (a camera set on the model's start place stepped back about 90 units, where the glide stopped short of it, and then jumped 320 on).
            if draw > 0 { cameraRequest = CameraRequest(eye: nil, target: SIMD3(px, ground(px, pz), pz), set: true) }
            return draw < draws
        case .bridge(let centre, let frames, let units):
            let size = Battlefield.cellSize
            let (x, z) = (Float(centre.x) * size, Float(centre.y) * size)
            blobs.advance(to: now)
            guard let start = active.slideStart else {
                if now - active.started < 0.1 || cameraIsMoving() { return true }   // the glide onto the bridge
                active.slideStart = now
                return true
            }
            if let back = active.bridgeBack { return now - back < 0.1 || cameraIsMoving() }   // the glide back
            let draw = min(Int(((now - start) * Self.drawsPerSecond).rounded(.down)), frames)
            while active.bridgeDraw < draw {
                active.bridgeDraw += 1
                // The model sinks 3,360 a draw, its turn about the vertical grows by 25 and its tilt by 17 angle units (of 4,096) times the random factor; each unit sinks 3,200 less 160 and spins by 25 and tilts by 12,
                // the other way for every second unit.
                bridgeFalls[centre] = BridgeFall(drop: 3360 * Float(active.bridgeDraw), yaw: 25 * Float(active.tiltRate) * Float(active.bridgeDraw), tiltY: 17 * Float(active.tiltRate) * Float(active.bridgeDraw))
                for (index, unit) in units.enumerated() {
                    let sign: Float = index % 2 == 0 ? 1 : -1
                    figures[unit]?.lift -= 3040
                    figures[unit]?.yaw += sign * 25 * 2 * .pi / 4096
                    figures[unit]?.roll += sign * 12 * 2 * .pi / 4096
                }
                cameraRequest = CameraRequest(eye: nil, target: SIMD3(x, ground(x, z), z), set: true, dive: active.bridgeDraw)
            }
            if draw < frames { return true }
            // The fallen are gone (`0x43b8d0`, `0x4779c0`), the model is removed, and the camera glides back to the one kept.
            for unit in units { figures[unit] = nil }
            bridgeFalls[centre] = nil
            active.bridgeBack = now
            cameraRequest = CameraRequest(eye: nil, target: nil, restore: true)
            return true
        case .paraBombs:
            blobs.advance(to: now)
            if paraBombFlying {
                if blobs.flightOver {
                    // `0x4160b4` (`0x41e370`) frees every blob, the bomber's bombs with it.
                    onSound?("push-stop")
                    blobs.removeAll()
                    startParaBombs()
                } else { updateParaBombCamera() }
                return true
            }
            if blobs.landings > paraBombLandings {
                // Every landing is a flag for the loop (`0x42b480`): the first ends the camera loop (the picture is then drawn from the last place), each plays `crush.wav`.
                paraBombWatching = false
                paraBombLandings = blobs.landings
                onSound?("crush-voice")   // three buffers in turn, a busy one stays silent (`0x416364`)
            }
            if paraBombWatching { updateParaBombCamera() }
            if blobs.isEmpty { onSound?("crush-stop") }   // the loop's end stops the three buffers (`0x4163bb`)
            return !blobs.isEmpty
        case .planted, .glowBurst:
            // `0x416cf0` (and `0x415b5d`) draws frames while the blob system still holds a blob (`0x42b4a0`).
            blobs.advance(to: now)
            return !blobs.isEmpty
        case .moveWorld(let eye, let target, let frames, let slide):
            // Every draw (20 a second) moves the scenery one step and the eye with it, so in the scenery's own places the eye stays and the target and the units go the other way; then 30 draws more with the scenery still (`0x40f3d8`).
            let draw = Int(((now - active.started) * Self.drawsPerSecond).rounded(.down))
            let moved = Float(min(draw, frames))
            worldSlide = WorldSlide(eye: eye, target: target + slide * moved, shift: slide * moved)
            // The loop is stopped when the slide ends and `platform2.wav` plays once for the 30 draws that follow (`0x40f381`...).
            if draw >= frames, !platformEnded { platformEnded = true; onSound?("platform-stop"); onSound?("platform2") }
            return draw < frames + 30
        case .alert, .skillUp, .heal, .poison, .malfunction:
            let progress = Float((now - active.started) * Self.drawsPerSecond / Double(Self.cinematicFrames))
            cinematic?.progress = min(progress, 1)
            return progress < 1
        case .jump(let unit, let from, let to):
            guard var figure = figures[unit] else { return false }
            let flight = Self.jumpFlight(from: from, to: to)
            let draw = Int(((now - active.started) * Self.drawsPerSecond).rounded(.down))
            // A soldier's flight leaves the jet pack's trail every draw (`0x4117d4`: not for the computer's units), at the position and height of that draw.
            if !computerUnits.contains(unit) {
                let last = min(draw, flight.frames - 1)
                if last >= active.trailDraws { for d in active.trailDraws...last {
                    let along = Float(d) / Float(max(flight.frames, 1))
                    let (x, z) = (Float(from.x) * Battlefield.cellSize + Float(to.x - from.x) * Battlefield.cellSize * along, Float(from.y) * Battlefield.cellSize + Float(to.y - from.y) * Battlefield.cellSize * along)
                    blobs.jetTrail(x: x, z: z, height: ground(x, z) + flight.lift(at: d) + 1600)
                } ; active.trailDraws = last + 1 }
            }
            blobs.advance(to: now)
            if draw >= flight.frames {
                flightFocus = nil
                figure.x = Float(to.x) * Battlefield.cellSize; figure.z = Float(to.y) * Battlefield.cellSize; figure.lift = 0; figure.pitch = 0
                figures[unit] = figure
                if !active.landed { active.landed = true; onSound?(computerUnits.contains(unit) ? "jump-stop" : "drop") }   // the take-off's buffer is released at the landing
                return !blobs.isEmpty   // the trail's last puffs fade out
            }
            let way = Float(draw) / Float(max(flight.frames, 1))
            figure.x = Float(from.x) * Battlefield.cellSize + Float(to.x - from.x) * Battlefield.cellSize * way
            figure.z = Float(from.y) * Battlefield.cellSize + Float(to.y - from.y) * Battlefield.cellSize * way
            figure.lift = flight.lift(at: draw)
            flightFocus = SIMD3(figure.x, ground(figure.x, figure.z) + figure.lift, figure.z)
            // The flight sets the figure's yaw once, at take-off and exactly (`0x403aa0`, `0x4051e0` at `0x41169f`): no turning over time.
            if from != to { figure.yaw = atan2(Float(to.x - from.x), Float(to.y - from.y)) }
            // ... and its pitch, once: the elevation of the straight line from the floor at take-off to the floor at the landing (`0x403aa0`: the line turned by the yaw, `atan2(...)` less a quarter turn): 0 between cells of one height.
            let start = SIMD2(Float(from.x), Float(from.y)) * Battlefield.cellSize, end = SIMD2(Float(to.x), Float(to.y)) * Battlefield.cellSize
            let across = simd_length(end - start)
            figure.pitch = across > 0 ? atan2(ground(end.x, end.y) - ground(start.x, start.y), across) : 0
            figures[unit] = figure
            return true
        case .walk(let unit, _):
            guard var figure = figures[unit], actors[figure.modelName] != nil else { return false }
            // The walk loops `0x40ebb0` and `0x40ea30` (the executable's two ways to move a unit one step) draw 6 frames a cell and move the unit a sixth of the way each, whatever the animation: a cell
            // takes 6 / 20 = 0.3 s, a diagonal one too. The animation only plays on the figure.
            var budget = Double(dt)
            while active.leg + 1 < active.waypoints.count && budget > 0 {
                let from = active.waypoints[active.leg], to = active.waypoints[active.leg + 1]
                let way = to - from
                if simd_length(way) > 0.5 { figure.yaw = Self.turn(figure.yaw, toward: atan2(way.x, way.y), by: Self.turnRate * dt) }
                let spent = min(budget, Self.walkSecondsPerCell - active.legTime)
                active.legTime += spent
                budget -= spent
                let done = Float(min(active.legTime / Self.walkSecondsPerCell, 1))
                figure.x = from.x + way.x * done
                figure.z = from.y + way.y * done
                if active.legTime >= Self.walkSecondsPerCell - 1e-9 { active.leg += 1; active.legTime = 0 }
            }
            figures[unit] = figure
            footsteps(of: unit, &active)
            // A walker the view would follow is seen through its eyes instead in the unit view (`0x46e8bc`: view mode 1), with the normal lens.
            let throughEyes = active.pov || (active.watch && playerView == .unit)
            if active.watch && !throughEyes { walkFocus = SIMD3(figure.x, ground(figure.x, figure.z) + (traits[unit]?.height ?? 1600), figure.z); walkFocusIsOwn = !computerUnits.contains(unit) }
            if !throughEyes { pointOfView = nil }
            if throughEyes, let height = eyeHeights[unit] ?? traits[unit]?.height {
                walkFocus = nil   // the eyes' camera takes over from the follow of an earlier walk
                let goal = active.waypoints[min(active.leg + 1, active.waypoints.count - 1)]
                pointOfView = PointOfView(eye: SIMD3(figure.x, ground(figure.x, figure.z) + height, figure.z), target: SIMD3(goal.x, ground(goal.x, goal.y) + height - 160, goal.y), wide: active.pov && active.wide, own: !computerUnits.contains(unit), unit: unit)
            }
            return active.leg + 1 < active.waypoints.count

        case .shoot(let attacker, let target, let hit, let killed, let melee, let weapon, let experience):
            guard var shooter = figures[attacker], let actor = actors[shooter.modelName] else { return false }
            // The message is made once the attacker is ready (`0x40bf15`: after the preparing animation `0x4055e0` has been played, before the fight loop) and drawn by the frame renderer (`0x40bb79`), so it shows from the
            // start of the fight animation and goes with it; not while the soldier is still turning to the target (the user's report: it came before the shot).
            // First turn to the target; then the fight animation, whose BREAK frame is the hit.
            if active.fightStarted == nil {
                // The Norc'Yn and its arms stand as modelled and never turn (`PC_ArmL_011`, `PC_ArmR_011`: the user's report of the real game: the arm stays and the spores fly); turned about its base an arm swung round like a dropped limb.
                let aim = Self.isFixedFigure(shooter.modelName) ? shooter.yaw : Self.heading(from: shooter, to: figures[target] ?? cellFigure(target))
                shooter.yaw = Self.turn(shooter.yaw, toward: aim, by: Self.turnRate * dt)
                if abs(Self.difference(shooter.yaw, aim)) < 0.01 {
                    active.fightStarted = now
                    active.shotSoundAt = 0   // a blow without a clip sounds at once; with one, see below
                    startShotCamera(attacker: attacker, target: target, now: now)
                    if let animation = (melee ? actor.striking : nil) ?? actor.fighting {
                        // The fight animation is made by `0x4055e0` (`0x405b17`) with the speed **6.0** (key frames a draw: the walk's is 2.0) and a stored length of its key-frame length times 1/6 (`0x405b26`, the constant at
                        // `0x4b116c`): the draws that last as long as the clip. A clip of 60 frames is 10 draws (half a second). The preparing loop (`0x40bec9`) draws a third of that (`(int)length / 3`, none when it is under 3), and only then
                        // the shot is made: the message, the flying effects and the weapon's sounds (`0x40bf15`, `0x40cef4`..., `0x40e1e8`, `0x40e217`), at about the clip's BREAK frame (3 draws = frame 18 against BREAK 17 and 20). The fight loop
                        // (`0x40e2f2`) then draws the whole length again, longer while effects still run. The hit does not wait for the BREAK frame: the executable never reads it.
                        shooter.clip = Clip(animation: animation, started: now, loops: false, rate: 6 * Self.drawsPerSecond)
                        let draws = Int(Float(animation.duration) * Self.drawsPerClipFrame)
                        active.fightLength = Double(draws + draws / 3) / Self.drawsPerSecond   // the clip ends on its last pose (clamped) and holds it
                        active.afterImpact = Double(draws) / Self.drawsPerSecond
                        active.shotSoundAt = Double(draws / 3) / Self.drawsPerSecond
                        active.hitAt = active.shotSoundAt ?? 0
                    }
                }
                figures[attacker] = shooter
                return true
            }
            let elapsed = now - active.fightStarted!
            if let at = active.shotSoundAt, elapsed >= at { active.shotSoundAt = nil; onShot?(attacker, weapon, melee) }
            if !active.shotMade, elapsed >= active.hitAt {
                active.shotMade = true
                let travel = Double(fireEffects(from: shooter, at: figures[target] ?? cellFigure(target), target: target, weapon: weapon, melee: melee, volley: active.volley, shooterHeight: traits[attacker]?.height, now: now)) * BlobSystem.tick
                active.impactAt = active.hitAt + travel
            }
            if active.shotMade, !active.fired, elapsed >= active.impactAt {
                active.fired = true
                // The message is made at the shot (`0x40bf15`) but the frame renderer draws it only in draw mode 0 (`0x40baf5`); the wait for the flying effects runs in mode 4 (`0x40d4aa`) and mode 0 is
                // set again once the results (the hit's blood, the kill, state 5 of the target, `0x40da75`...) are processed (`0x40e23a`): the message shows from the impact on, after the alien is gone.
                experienceNotice = experience > 0 ? (attacker, experience) : nil
                floatingNumbers = active.numbers.map { FloatingNumber(cell: $0.0, kind: $0.1, started: now) }
                onImpact?(attacker, target, hit, killed)
                let struck = (hit ? [(unit: target, killed: killed)] : []) + active.others.map { (unit: $0.unit, killed: $0.killed) }
                resultSounds(struck, weapon: melee && !computerUnits.contains(attacker) ? 30 : weapon)
                settle(active.scorch)
                // A barrel the shot kills goes up at the impact, with the bullets' arrival, not after the whole shot.
                if killed, pendingBlasts[target] != nil { playBlast(of: target, now: now) }
                // The Plasma Gun's blasts go off at every unit it was fired at, hit or not (`0x40d590`).
                if weapon == 9 { plasmaBlasts(at: active.volley, now: now) }
                if hit, let victim = figures[target] { spawnEffects(at: victim, unit: target, killed: killed, now: now, weapon: weapon, from: figures[attacker]) }
                // A killed unit is not drawn from here on: the dispatcher sets its model slot's status to 5 (`0x40dc9c`) as it starts the blood, and the battle draws a slot only with status 1 or 3 (`0x407132`).
                if killed { figures[target] = nil }
                // The others the shot reaches are worked through in the same pass.
                strike(active.others, &active, now: now, from: figures[attacker])
                apply(active.swaps)
                active.swaps = []   // the new unit may have the old one's number (the creator takes the first free record)
            }
            // The loop draws on while effects live (`0x40e2f2`, `0x42b4a0`), so a kill's fountain or splatter is over before anything else happens.
            blobs.advance(to: now)
            if active.fired, active.loopStarted == nil {
                let waited = (elapsed - active.impactAt) * Self.drawsPerSecond
                if melee || Self.closeWeapons.contains(weapon) {
                    active.loopStarted = active.impactAt
                } else if waited >= Double(Self.flyingWaitDraws) || (waited >= 1 && !blobs.isRunning) {
                    active.loopStarted = elapsed
                }
            }
            let going = active.loopStarted.map { elapsed < max(active.fightLength, $0 + active.afterImpact, active.impactAt + Double(Self.floatingDraws) / Self.drawsPerSecond) || blobs.isRunning } ?? true
            // The shooter holds the clip's last pose until the step is over: the release (`0x405d40`) comes after the loop (`0x40e321`).
            if !going, shooter.clip != nil {
                shooter.clip = nil
                figures[attacker] = shooter
            }
            return going
        }
    }

    /// `0x4529d0` with kind 1: the eye behind the unit along its facing, the focus 1,600 above the floor under it.
    private func unitViewCamera(of f: Figure, unit: Int, back: Float, up: Float) {
        let facing = Facing(rawValue: ((Int((f.yaw / (.pi / 4)).rounded()) % 8) + 8) % 8) ?? .north
        let (dx, dz) = (Float(facing.delta.x), Float(facing.delta.y))
        let base = ground(f.x, f.z)
        let axis: Float = dx == 0 || dz == 0 ? 3200 : 0
        let height = traits[unit]?.height ?? 1600
        cameraRequest = CameraRequest(eye: SIMD3(f.x - dx * (back * 1600 + axis), base + height + up * 1600, f.z - dz * (back * 1600 + axis)), target: SIMD3(f.x, base + 1600, f.z))
    }

    /// An alien's ordinary shot (`0x40c27d`...`0x40c4f8`, read), when the attacker is a computer unit: with both units in the camera's sight and the free camera off nothing moves; when attacker and target stand on one cell, the unit-view camera (`0x4529d0`) goes behind the attacker
    /// (5 half-cells back, 2 up); within 3 cells and 4,800 of height it goes behind the attacker if the target's cell is empty (9 back, 5 up) and behind the target otherwise (5 back, 3 up); farther away or higher the eye goes behind the attacker along the line to the target,
    /// 3,200 (5,600 for a large unit) back and 1,600 above his height, looking at the target (`0x46d400`, then the same glide `0x40eee0`). "In the camera's sight" is the executable's own test (`cameraSees`, set by the screen): see there.
    private func startAlienShotCamera(attacker: Int, target: Int) {
        // The shooter is made visible first (`0x46b643`: `0x479370 (unit, 0)`), seen by the squad or not, so there is no "unseen" exception here; `.shoot` has given it a figure.
        guard let a = figures[attacker], let t = figures[target] ?? cellFigure(target) else { return }
        let emptyCell = GameState.cell(ofTarget: target) != nil   // `0x40c3e1`: no unit id on the target's cell
        let size = Battlefield.cellSize
        func cell(_ f: Figure) -> GridPoint { GridPoint(Int((f.x / size).rounded()), Int((f.z / size).rounded())) }
        let (aBase, tBase) = (ground(a.x, a.z), ground(t.x, t.z))
        let unitHeight = traits[attacker]?.height ?? 1600
        let sees = cameraSees ?? { _, _ in true }
        let (seesA, seesT) = (sees(SIMD3(a.x, aBase, a.z), true), sees(SIMD3(t.x, tBase, t.z), false))
        let (ca, ct) = (cell(a), cell(t))
        func behind(_ f: Figure, unit: Int, back: Float, up: Float) { unitViewCamera(of: f, unit: unit, back: back, up: up) }
        if ca == ct {
            if seesA { behind(a, unit: attacker, back: 5, up: 2) }
            return
        }
        if seesA && seesT && !(cameraIsFree?() ?? false) { return }
        let distance = Int((Float((ca.x - ct.x) * (ca.x - ct.x) + (ca.y - ct.y) * (ca.y - ct.y))).squareRoot())
        if distance <= 3, abs(aBase - tBase) <= 4800 {
            if emptyCell { behind(a, unit: attacker, back: 9, up: 5) }   // the target's cell is empty (`0x40c3ed`: 9, 5 at the attacker's cell)
            else { behind(t, unit: target, back: 5, up: 3) }               // it holds a unit: the camera goes behind him
            return
        }
        let (dx, dz, dy) = (t.x - a.x, t.z - a.z, tBase - aBase)
        let length = (dx * dx + dz * dz + dy * dy).squareRoot()
        guard length > 1 else { return }
        let back: Float = (traits[attacker]?.large ?? false) ? 5600 : 3200
        cameraRequest = CameraRequest(eye: SIMD3(a.x - back * dx / length, aBase + unitHeight + 1600, a.z - back * dz / length), target: SIMD3(t.x, tBase + unitHeight, t.z))
    }

    /// The attack's cinematic camera for reaction fire (`0x40bf77`...`0x40c4e9`, read). A coin (`rand(0, 10) >= 5.0`) picks the view **behind the attacker** or **behind the target**; the line between their bases (`0x46d400`, a unit vector in
    /// three dimensions) gives the eye its place: the eye stands `2,400` (a small unit, `5,600` a large one: the size byte `+0x4c` -> `0x51c09b` of **the attacker** in the first view, of **the target** in the second) behind
    /// the one it is behind along that line, at his base height plus the attacker's height times `(1 - the line's vertical part)`, and looks at the other one's base height plus the attacker's height (both views use the
    /// attacker's height, `0x47ad70` of the unit kept at `[esp+0x24]`). Then `0x40eee0` makes the camera glide there (the script camera of `MoveCamera`) and the executable **leaves it there**: nothing puts the old camera back.
    /// A shot at a cell with no unit (`GameState.cellTarget`): a figure-less stand-in at the cell for the turn and the flame's flight.
    private func cellFigure(_ target: Int) -> Figure? {
        guard let cell = GameState.cell(ofTarget: target) else { return nil }
        return Figure(modelName: "", banner: false, x: Float(cell.x) * Battlefield.cellSize, z: Float(cell.y) * Battlefield.cellSize, yaw: 0)
    }

    private func startShotCamera(attacker: Int, target: Int, now: Double) {
        // Reaction fire gets the cinematic camera: the attack function's fifth argument is 1 for the two reaction-fire calls (`0x46cdfe`, `0x46d080`) and 0 for a soldier's own shot (`0x473197`) and an alien's (`0x40a56f`); with 0 the cinematic block is skipped
        // (`0x40bfaf`). Then a soldier's shot moves no camera at all (`0x40c285`), and an alien's goes on to the unit-view camera (`startAlienShotCamera`).
        guard reactionShooters.remove(attacker) != nil else {
            if computerUnits.contains(attacker) { startAlienShotCamera(attacker: attacker, target: target) }
            return
        }
        guard let a = figures[attacker], let t = figures[target] else { return }
        let size = Battlefield.cellSize
        func cell(_ f: Figure) -> GridPoint { GridPoint(Int((f.x / size).rounded()), Int((f.z / size).rounded())) }
        let aBase = ground(a.x, a.z), tBase = ground(t.x, t.z)
        let attackerHeight = traits[attacker]?.height ?? 1600
        let behindAttacker = shotCameraCoin()
        let (from, to, fromBase, toBase, owner) = behindAttacker ? (a, t, aBase, tBase, attacker) : (t, a, tBase, aBase, target)
        let (dx, dz, dy) = (to.x - from.x, to.z - from.z, toBase - fromBase)
        let length = (dx * dx + dz * dz + dy * dy).squareRoot()
        guard length > 1 else { return }
        let distance: Float = (traits[owner]?.large ?? false) ? 5600 : 2400
        let eye = SIMD3(from.x - distance * dx / length, fromBase + attackerHeight * (1 - dy / length), from.z - distance * dz / length)
        cameraRequest = CameraRequest(eye: eye, target: SIMD3(to.x, toBase + attackerHeight, to.z))
    }

    /// Where an elevator's model is now: the camera looks at it.
    private func elevatorTarget(_ cell: GridPoint) -> SIMD3<Float> {
        let (x, z) = (Float(cell.x) * Battlefield.cellSize, Float(cell.y) * Battlefield.cellSize)
        return SIMD3(x, elevatorHeight(cell) + (elevatorLag[cell] ?? 0), z)
    }

    private func stopElevator() {
        if elevatorRunning { elevatorRunning = false; onSound?("elevator-stop") }
    }

    /// The part of the elevators' rides still to come, in world units of height, by cell: the floor, the model and what stands on them are drawn that much off their final places.
    public private(set) var elevatorLag: [GridPoint: Float] = [:]
    /// Where the lever model near a cell stands (x, z, depth as the scene has them), if the map has one there (set by whoever draws it).
    public var leverMount: (GridPoint) -> SIMD3<Float>? = { _ in nil }
    /// The final height of the model on a cell (set by whoever draws it).
    public var elevatorHeight: (GridPoint) -> Float = { _ in 0 }
    private var elevatorStart: Float = 0
    private var elevatorDraw = 0
    private var elevatorRunning = false

    /// The platform model stands at its start from the moment the state has moved it (the state is final when the playback is queued; the model is drawn at its final place plus this lag), and the floor under it is its own top.
    private func registerPlatform(origin: GridPoint, centre: GridPoint, delta: GridPoint, distance: Int, objects: [GridPoint]) {
        let size = Battlefield.cellSize
        platformLag[origin] = SIMD2(-Float(delta.x * distance) * size, -Float(delta.y * distance) * size)
        for cell in objects { groundObjectLag[cell] = platformLag[origin] }
        if platformSlide == nil {
            let (x, z) = (Float(centre.x) * size, Float(centre.y) * size)
            platformSlide = (x, z, floorAt(x + Float(delta.x * distance) * size, z + Float(delta.y * distance) * size))
        }
    }

    /// The part of a platform's slide still to come, in world units (the model is drawn at its final place plus this), by the cell the model started on; the figures that ride it and their starting places.
    public private(set) var platformLag: [GridPoint: SIMD2<Float>] = [:]
    /// The same for the ground objects the platform carries (`0x412d9c`: the cell's object record, moved with the model), by the cell they stand on now.
    public private(set) var groundObjectLag: [GridPoint: SIMD2<Float>] = [:]
    private var platformCarried: [Int: SIMD2<Float>] = [:]
    /// How far a falling bridge model has dropped and turned about the vertical (`yaw`) and tilted (`tiltY`, the word at +0x22) (the engine's angle units, 4,096 a turn), by its centre cell; listed from when the fall is queued (the model stays where it was until then) to its end.
    public struct BridgeFall: Equatable, Sendable {
        public var drop: Float = 0, yaw: Float = 0, tiltY: Float = 0
        public init(drop: Float = 0, yaw: Float = 0, tiltY: Float = 0) { self.drop = drop; self.yaw = yaw; self.tiltY = tiltY }
    }
    public private(set) var bridgeFalls: [GridPoint: BridgeFall] = [:]
    /// How many draws each wall a `CrushWall` is bringing down has sunk, by the command's cell (0 while its turn has not come).
    public private(set) var wallDraws: [GridPoint: Float] = [:]
    private var platformDraw = 0
    private var pushDustDraw = 0
    private var pushDustStopped = true
    /// The model file of each pushable unit (barrels, cases, blocks), set by the session.
    public var objectModels: [Int: String] = [:]
    /// The things being pushed: while one is listed the overlay does not draw it and the stage draws it here (at its first cell until its step runs, then where it rolls).
    public private(set) var pushed: [Int: (model: String, position: SIMD3<Float>)] = [:]
    public var pushedUnits: Set<Int> { Set(pushed.keys) }
    private var paraBombLandings = 0, paraBombWatching = false, paraBombFlying = false
    /// The mines a `ParaBombs` lays after its bombs: not drawn until its sequence is over.
    public private(set) var hiddenMineCells: Set<GridPoint> = []
    /// The glows that have burst in the state and are still drawn (flashing) until the playback gets to their burst.
    public private(set) var burstingGlows: [GameState.Glow] = []
    private var paraBombPlan: (drops: [GameState.BombDrop], camera: Int) = ([], 0)

    /// `0x4160f0`: the bombs are made where the script's loop found cells for them, and the camera loop of the bombs starts.
    private func startParaBombs() {
        paraBombFlying = false
        let size = Battlefield.cellSize
        // The camera of the loop stands still until a bomb is nearly down: it looks at the first bomb's cell, 8,000 up.
        let target = paraBombPlan.drops.first.map { SIMD3(Float($0.cell.x) * size, 8000, Float($0.cell.y) * size) }
        for drop in paraBombPlan.drops {
            let (x, z) = (Float(drop.cell.x) * size, Float(drop.cell.y) * size)
            let lowest = target.map { Self.heightAboveView(x: x, z: z, eye: Self.paraBombEye, target: $0) } ?? 0
            blobs.paraBomb(x: x, z: z, floor: ground(x, z), delay: drop.delay, lowestStart: lowest)
        }
        paraBombLandings = blobs.landings
        paraBombWatching = true
        updateParaBombCamera()
    }
    /// `0x42b4b0` and `SetCamera (0, 0, 3,200, x, y, min (z, 8,000))` of the bombs' loop (the engine's x, depth, height; here x, height, depth): the eye in the map's corner at 3,200 up, looking at the first blob that is alive.
    private func updateParaBombCamera() {
        guard let first = blobs.blobs.first else { return }
        if paraBombFlying {
            eventView = PointOfView(eye: SIMD3(-16000, paraBombPlan.camera == 1 ? 80000 : 320000, 0), target: first.position)   // `0x415fb4`, `0x416014`: the eye stays, the aim follows the first live blob (the bomber)
            // `0x416019`...`0x416070`: the loop's sound volume (`0x436fd0(0, handle, v)`, DirectSound hundredths of a decibel) is minus the eye's distance to the blob over the ground (|dx| + |dy|) divided by 300 (`0x4160 magic 0xe4b17e4b`),
            // not below -10,000 and not above the effects level.
            let distance = abs(-16000 - first.position.x) + abs(first.position.z)
            onSound?("push-volume:\(max(-10000, Int(-distance / 300)))")
            return
        }
        eventView = PointOfView(eye: Self.paraBombEye, target: SIMD3(first.position.x, min(first.position.y, 8000), first.position.z))
    }
    static let paraBombEye = SIMD3<Float>(0, 3200, 0)

    /// The height a parachute's origin needs over (x, z) for all of it to stand above the top of the battle's picture: its model hangs 14,117 below the origin, and is tilted a little (15,000 here).
    /// **Not the executable's**, which starts every bomb at 48,000 (`0x42b12e`): by its own camera and lens a bomb over a far cell then shows up well inside the picture, and in the real game the parachutes
    /// glide in from the top (user's report). What makes that so there was not found.
    static func heightAboveView(x: Float, z: Float, eye: SIMD3<Float>, target: SIMD3<Float>) -> Float {
        let forward = simd_normalize(target - eye)
        let up = simd_cross(simd_normalize(simd_cross(forward, SIMD3(0, 1, 0))), forward)
        let edge = Float(BattleView.window.height) / 2 / BattleView.focalLength   // the top edge's rise for each unit of depth
        let across = SIMD3(x - eye.x, 0, z - eye.z)
        return eye.y + (edge * simd_dot(forward, across) - simd_dot(up, across)) / (up.y - edge * forward.y) + 15000
    }

    private func finish(_ active: Active) {
        switch active.step {
        case .jump:
            flightFocus = nil
        case .moveWorld:
            worldSlide = nil
        case .alert, .skillUp, .heal, .poison:
            cinematic = nil
        case .malfunction:
            cinematic = nil
        case .found:
            eventMessage = nil
        case .paraBombs(_, _, let mines):
            eventMessage = nil
            eventView = nil
            hiddenMineCells.subtract(mines)
        case .platform(let origin, _, let step, let distance, let carried, let objects):
            // The loop is stopped when the slide ends and `platform2.wav` plays once (`0x412ec1`...).
            // The sight is rebuilt at the end of a slide when a unit is selected (`0x4130e6`, `0x471f70`): a rider not drawn on the way is made or marked now, unless a later slide of the same script carries it on. At the battle's
            // start none is selected, and the riders stay as they were until the script is over.
            if sightRefreshesAfterSlides {
                var toRide: [Int: GridPoint] = [:]   // how far each unit has yet to be carried
                for case .platform(_, _, let step, let distance, let later, _) in queue {
                    for unit in later { toRide[unit] = (toRide[unit] ?? .zero) &+ GridPoint(step.x * distance, step.y * distance) }
                }
                for unit in carried where toRide[unit] == nil {
                    riders.remove(unit)
                    ridingMarks[unit] = nil
                    pendingAppearances.remove(unit)
                }
                for unit in carried { heldBack[unit] = (heldBack[unit] ?? .zero) &- GridPoint(step.x * distance, step.y * distance) }
                rebuildSight(toRide)
                if !carried.isEmpty || !toRide.isEmpty { onSightRefresh?() }
            }
            platformLag[origin] = nil
            platformSlide = nil
            for cell in objects { groundObjectLag[cell] = nil }
            platformCarried = [:]
            if !platformEnded { platformEnded = true; onSound?("platform-stop"); onSound?("platform2") }
        case .elevator(let cell, _):
            if !queue.contains(where: { if case .elevator(let later, _) = $0 { later == cell } else { false } }) { elevatorLag[cell] = nil }
            stopElevator()
            onSound?("elevator2")
        case .push(let unit, _, _, _, _):
            pushed[unit] = nil
            onSightRefresh?()   // the picture of the things, which left this one out while it rolled, takes it again now: the dust still plays
            if !pushDustStopped { pushDustStopped = true; onSound?("push-stop") }
        case .bridge(let centre, _, let units):
            // A fall cut short (any key skips the playback) still takes the fallen and the model away.
            for unit in units { figures[unit] = nil }
            bridgeFalls[centre] = nil
        case .roofFall(let unit, _, _, _):
            figures[unit]?.lift = 0   // cut short, the alien stands on its cell
        case .wallCrush(let cell, _):
            wallDraws[cell] = nil
        case .rise(let unit, _, let spot, _, _):
            // Cut short, the alien stands on its cell.
            figures[unit]?.x = Float(spot.x) * Battlefield.cellSize; figures[unit]?.z = Float(spot.y) * Battlefield.cellSize; figures[unit]?.lift = 0
        case .headTurned(let cell, let angle):
            headTurns[cell] = angle
        case .turned(let unit, let facing):
            figures[unit]?.yaw = Float(facing.rawValue) * .pi / 4
        case .barrierBeam(_, _, _, let victims):
            for victim in victims { figures[victim.unit] = nil }
        case .planted, .glowBurst, .sparks, .camera, .cameraCircle, .effect, .barrel, .appear, .transform, .stood, .progress, .opening, .doorSlide, .drawbridge, .lever:
            break
        case .walk(let unit, _):
            figures[unit]?.clip = nil
            pointOfView = nil
            onSound?("walk-stop")   // the walk releases its step buffers as it ends (`0x46ebe5`), cutting off a step still sounding
        case .shoot(let attacker, let target, _, let killed, _, _, _):
            settle(active.scorch)
            experienceNotice = nil
            floatingNumbers = []
            figures[attacker]?.clip = nil
            if killed { figures[target] = nil }   // a playback cut short before the impact
            for casualty in active.others where casualty.killed { figures[casualty.unit] = nil }
            apply(active.swaps)
        case .hurt(let casualties):
            for casualty in casualties where casualty.killed { figures[casualty.unit] = nil }
        }
    }

    // MARK: Sounds

    /// The footsteps of a walk (`0x40ebb0`, `0x40ea30`): the walk draws 6 times a cell, and one step sounds every interval + 1 draws, counted across the cells (`[0x4faed0]`), so a short walk of a slow counter is silent.
    private func footsteps(of unit: Int, _ active: inout Active) {
        guard let step = typeIDs[unit].flatMap(UnitSounds.step(type:)) else { return }
        let walked = Double(active.leg) * Self.walkSecondsPerCell + active.legTime
        let drawn = min((active.waypoints.count - 1) * 6, Int(walked * Self.drawsPerSecond + 1e-6) + 1)
        while active.stepDraws < drawn {
            active.stepDraws += 1
            if active.stepDraws % (step.interval + 1) == 0 { onSound?("walk:\(step.name):\(soundVolumes[step.volumeEntry] ?? 100)") }
        }
    }

    /// What is heard when a shot's or a blast's results show: one cry for all of them, then the weapon's own sound.
    private func resultSounds(_ struck: [(unit: Int, killed: Bool)], weapon: Int) {
        if let last = struck.last, let type = typeIDs[last.unit], let species = traits[last.unit]?.species,
           let name = cries.cry(type: type, species: species, killed: struck.contains { $0.killed }) { onSound?(name) }
        if let name = UnitSounds.impact(weapon: weapon) { onSound?(name) }
    }

    // MARK: Effects

    /// The casualties bleed and cry together; a killed unit's model is gone as its blood starts (status 5, `0x40dc9c`).
    private func strike(_ casualties: [Casualty], _ active: inout Active, now: Double, from shooter: Figure? = nil) {
        for casualty in casualties {
            guard let victim = figures[casualty.unit] else { continue }
            spawnEffects(at: victim, unit: casualty.unit, killed: casualty.killed, now: now, weapon: casualty.weapon, from: shooter)
            if casualty.killed { figures[casualty.unit] = nil }
        }
    }

    /// The blobs of the hits and kills in flight (`BlobSystem`: the executable's effect engine, read from `0x420950`, `0x420d80`, `0x4216d0` and the jump table `0x420814`).
    public private(set) var blobs = BlobSystem()
    /// How the units are built, for choosing the effect: whether a unit is large and its species (`SetUnitInfo`: 0 human, 1 alien, 2 unorganic, 3 mech). Set by the caller.
    public var traits: [Int: (large: Bool, species: Int, height: Float)] = [:]
    /// The unit type of each unit (the byte +0x4c of its record).
    public var typeIDs: [Int: Int] = [:]
    /// The special of each unit's type (`+0x27` of the type record): 12 a barrel, 13 a case, 16 the Bea'Coo.
    public var specials: [Int: Int] = [:]
    /// The camera's eye: the blood and explosion cards have one front, and the engine draws them only from there (nil: both sides are drawn).
    public var viewEye: SIMD3<Float>?
    /// The game's gore level (`GameData.goreLevel`, 1...3).
    public var goreLevel = 3
    private var effectModels: [String: Prototype] = [:]

    /// A hit: blood for the living (`BloodFlood` mode 1: 15 sprites on the spot), a ring of flashes for machines (`FlyingDebris` mode 0). A kill adds what the dispatcher at `0x40dc50` picks for
    /// a bullet (kind 1): a large unit bleeds in all directions (`BloodFlood` mode 2, 35 sprites within 4800), a machine bursts (`FlyingDebris` mode 2), a small one leaves the pieces of `0x420b80`.
    /// The barrels shot or blasted but not yet gone up: they stay in the picture until their moment (the unit's id: the cell and the model it throws).
    /// The units the script inserted whose moment in the sequence has not come yet.
    /// The units the script inserts whose moment in the sequence has not come: they have no figure yet and must not be drawn as the overlay's stand-in box either.
    public private(set) var pendingAppearances: Set<Int> = []
    /// The units a queued or running slide carries: what they show is what they showed when it was queued, until the sight is rebuilt.
    private var riders: Set<Int> = []
    /// The detected spikes that ride a platform, in world units (x, z): on the cell the unit rode from, then moved with the slide.
    public private(set) var ridingMarks: [Int: SIMD2<Float>] = [:]
    private var carriedMarks: [Int: SIMD2<Float>] = [:]
    /// Whether a slide ends with the sight rebuilt (`0x4130e6`): only when a unit is selected, which none is at the battle's start.
    public var sightRefreshesAfterSlides = true
    /// Where a computer unit the squad could not see stood before its next walk (`GameState.Happening.stood`).
    private var hiddenOrigins: [Int: GridPoint] = [:]
    /// Where the script inserted each unit that has not had a step of its own yet (`.appear`).
    private var appearCells: [Int: GridPoint] = [:]
    private var appearsAtOnce: Set<Int> = []
    /// The units whose `InsertUnit` has had its turn in the playback: the executable refreshes the sight right after the creator (`0x4418c0` -> `0x4798c0`), so a detected one's blip stands from then, not before (the grate it comes out of opens first).
    private var insertedByScript: Set<Int> = []

    /// The old unit's figure goes and the new one stands on the cell.
    private func apply(_ swaps: [Swap]) {
        for swap in swaps {
            figures[swap.old] = nil
            guard let new = swap.new else { continue }
            insertedByScript.insert(new)
            appearCells[new] = swap.cell
            revealAppeared(new)
        }
    }

    /// The unit's own first step has come: it is drawn where the script put it, if the squad sees it there (an alien it does not see is left to the hidden-origin rules of the steps).
    private func revealAppeared(_ unit: Int) {
        pendingAppearances.remove(unit)
        guard let cell = appearCells.removeValue(forKey: unit) else { return }
        if figures[unit] == nil, let model = modelNames[unit], seenAt?(unit, cell) ?? true {
            figures[unit] = Figure(modelName: model.name, banner: model.banner, x: Float(cell.x) * Battlefield.cellSize, z: Float(cell.y) * Battlefield.cellSize, yaw: 0)
        }
    }
    /// `GroundUnit`'s numbers (`0x411fb0`): the model starts 3,200 and its type's body height (`0x47ad70`: the height byte x 160) under the floor, climbs 1,120 a draw for 8 draws, then arcs for 6.
    static let riseStep: Float = 1120
    static let riseDraws = 8, arcDraws = 6
    private var riseScreams = false, riseCrushed = false
    /// `RoofUnit`'s numbers (`0x411b00`): 3,200 a draw, 5 draws between the roof's breaking and the fall.
    static let fallStep: Float = 3200
    static let fallPause = 5
    private var fallStart: Double?, fallCrushed = false
    public private(set) var pendingBlasts: [Int: (cell: GridPoint, model: String)] = [:]
    /// Called when a barrel goes up, so the picture can drop its model.
    public var onBlast: (() -> Void)?
    /// Called when the stage's figures should be brought in line with the state at once (a slide has ended and the units it carried may now be seen).
    public var onSightRefresh: (() -> Void)?

    /// The sight of the computer's units with some platforms still to slide (`GameState.sight(ridesAhead:)`).
    public var sightAfterSlide: (([Int: GridPoint]) -> [Int: GameState.UnitSight])?

    /// How far each carried unit counts as not yet carried while the script's platforms are playing: the picture's sight is that of the battle with these still behind (`GameState.holdingBack`). A slide's end takes its ride off
    /// where the sight is rebuilt there; where it is not, all stay until the script is over.
    public var ridesAhead: [Int: GridPoint] { isBusy ? heldBack.filter { $0.value != .zero } : [:] }
    private var heldBack: [Int: GridPoint] = [:]

    /// The rebuild after a slide judges every unit of the computer where it stands then. One with a ride ahead is a figure, a spike or nothing where it waits; another the squad has lost goes (the refresh makes and marks the rest).
    private func rebuildSight(_ toRide: [Int: GridPoint]) {
        for (unit, sight) in sightAfterSlide?(ridesAhead) ?? [:] where !walkers.contains(unit) && !insertedByScript.contains(unit) {
            guard toRide[unit] != nil else {
                if case .seen = sight {} else { figures[unit] = nil }
                continue
            }
            ridingMarks[unit] = nil
            switch sight {
            case .seen(let cell, let facing):
                pendingAppearances.remove(unit)
                if figures[unit] == nil, let model = modelNames[unit] {
                    figures[unit] = Figure(modelName: model.name, banner: model.banner, x: Float(cell.x) * Battlefield.cellSize, z: Float(cell.y) * Battlefield.cellSize, yaw: Float(facing.rawValue) * .pi / 4)
                }
            case .detected(let cell):
                figures[unit] = nil
                pendingAppearances.insert(unit)
                ridingMarks[unit] = SIMD2(Float(cell.x), Float(cell.y)) * Battlefield.cellSize
            case .hidden:
                figures[unit] = nil
                pendingAppearances.insert(unit)
            }
        }
    }

    /// The barrel's death (`0x40db08`: `0x429700` throws its own model, `0x429a80` makes the fire, the explosion sound plays).
    private func playBlast(of unit: Int, now: Double) {
        guard let blast = pendingBlasts.removeValue(forKey: unit) else { return }
        let size = Battlefield.cellSize
        let (x, z) = (Float(blast.cell.x) * size, Float(blast.cell.y) * size)
        blobs.advance(to: now)
        blobs.barrelFlight(model: blast.model, x: x, z: z, floor: ground(x, z))
        blobs.fireExplosion(x: x, z: z, floor: ground(x, z))
        onSound?("explosion2")   // `0x40dbd2`
        onBlast?()
    }

    private func spawnEffects(at victim: Figure, unit: Int?, killed: Bool, now: Double, weapon: Int? = nil, from shooter: Figure? = nil) {
        let trait = unit.flatMap { traits[$0] } ?? (large: false, species: 1, height: 1600)
        // The gore level's two switches (`GameData.goreLevel`): the simple kill for level 1 and for the soldiers at level 2; the cards of the blood spray for level 3 and for the aliens at level 2 (`0x420fe2`).
        let shooterPoint = shooter.map { SIMD3($0.x, ground($0.x, $0.z), $0.z) }
        let alien = unit.map { computerUnits.contains($0) } ?? true
        let simple = goreLevel == 1 || (goreLevel == 2 && !alien)
        let cards = goreLevel == 3 || (goreLevel == 2 && alien)
        let (x, z) = (victim.x, victim.z), floor = ground(x, z)
        blobs.advance(to: now)
        // The Mine Thrower's shell bursts in a fire explosion where it lands (the impact switch, `0x40e5d4`). Its three effects start at the height of the cell's object (`[record + 0x18]`: `0x429ac5`, `0x42ad29`, `0x4296d7`), a wall's top included.
        if weapon == 8 { blobs.mineBurst(x: x, z: z, floor: wallHeight(GridPoint(Int((x / Battlefield.cellSize).rounded()), Int((z / Battlefield.cellSize).rounded()))) ?? floor) }
        if weapon == 13 { blobs.enhancedMineImpact(x: x, z: z, floor: floor) }
        // `0x40d4fa`, `0x40d52c`, `0x40d55e` push (x, y, 0, mode): weapons 25 and 23 mode 1 (three rounds), 26 mode 0 (nine).
        if weapon == 23 || weapon == 25 || weapon == 26 { blobs.sporeExplosion(x: x, z: z, floor: floor, mode: weapon == 26 ? 0 : 1) }
        if weapon == 14 { blobs.laserHit2(x: x, z: z, height: floor + 640) }   // 640 over the cell's object (`0x40d72b`)
        if weapon == 44 { blobs.fireWheel(x: x, z: z, floor: floor) }
        // The unorganic species 2 (barrels, cases, blocks) have a result of their own (`0x40c6c6`, `0x40c73a`): 4 for a hit, which the dispatcher ignores whatever the weapon, and 5 for a kill, which only a barrel (special 12, thrown
        // model and fire, `playBlast`) and a case (special 13, `0x4298d0`: ten pieces) answer; the others make nothing.
        if trait.species == 2 {
            if killed, let unit, specials[unit] == 13 { blobs.caseDebris(x: x, z: z, floor: floor) }
            return
        }
        // A kill: the dispatcher `0x40dc3f` switches on the weapon's kind (below); the machines (species 3) burn at every kind but the fire's.
        if killed {
            let large = trait.large
            // The Bea'Coo (special 16) answers a kill with its own puffs and nothing else (`0x40dcd4`, `0x423ad0`).
            if let unit, specials[unit] == 16 { blobs.beaCooDeath(x: x, z: z, floor: floor); return }
            if trait.species == 3, Self.killKind(weapon: weapon) != 2 { blobs.fireExplosion(x: x, z: z, floor: floor); return }
            switch Self.killKind(weapon: weapon) {
            case 2:
                // The flame's kind: `FireDeath` only (`0x40df0b`, `0x42b1d0`).
                blobs.fireDeath(x: x, z: z, floor: floor)
            case 1:
                // Plasma, the destroyers, the explosives, the spores (`0x40df38`): the spray alone, mode 2 for a large unit and 1 for a small one (`0x420d80`).
                blobs.bloodFlood(x: x, z: z, floor: floor, height: trait.height, mode: large ? 2 : 1, towardShooter: shooterPoint, cards: cards)
            case 3:
                // The chainsaw and the bayonets (`0x40de34`): a large unit the mode-2 spray; a small one `0x420b80` alone, the fountain at the low gore levels (level 1; level 2 for the soldiers) and else the cards of `A_BLUT4`.
                if large { blobs.bloodFlood(x: x, z: z, floor: floor, height: trait.height, mode: 2, towardShooter: shooterPoint, cards: cards) }
                else if simple { blobs.fountain(x: x, z: z, floor: floor) } else { blobs.smallKill(x: x, z: z, floor: floor) }
            default:
                // Every other weapon, the rifles and the lasers among them (`0x40dd1e`, the kind the shot function starts with): a large unit the mode-2 spray and the chunks (`0x40dd7f`, at every gore level); a small one `0x421c50`: the fountain
                // alone at level 1 and at level 2 for the soldiers, else the big splat of the types 50, 51 and 56 six times in ten, or the mode-1 spray and the chunks (`0x421dbe`).
                if !large {
                    if simple { blobs.fountain(x: x, z: z, floor: floor); return }
                    if let unit, let type = typeIDs[unit], [50, 51, 56].contains(type), blobs.splatRoll() {
                        blobs.rayTherSplat(x: x, z: z, floor: floor, height: trait.height, type: type)
                        return
                    }
                }
                blobs.bloodFlood(x: x, z: z, floor: floor, height: trait.height, mode: large ? 2 : 1, towardShooter: shooterPoint, cards: cards)
                blobs.unitDebris(x: x, z: z, floor: floor, height: trait.height)
            }
            return
        }
        // A hit that leaves the unit alive (the dispatcher's hit case, `0x40e01d`, for every weapon and species but 2): the aimed flashes `0x421360` for a *large* unit that is not the computer's (`[+0x45] != 0xff`, the size flag `0x40e036`),
        // the spray of mode 0 (`0x420d80`) for every other.
        if trait.large, !alien {
            if let shooter { blobs.aimedDebris(x: x, z: z, floor: floor, height: trait.height, toward: SIMD2(shooter.x, shooter.z)) } else { blobs.flyingDebris(x: x, z: z, floor: floor, mode: 0) }
        }
        else { blobs.bloodFlood(x: x, z: z, floor: floor, height: trait.height, mode: 0, towardShooter: shooterPoint, cards: cards) }
    }

    /// The dispatcher's kind for a kill (`[esp + 0x1c]` of the shot function `0x40c3a0`: set to 0 at `0x40cc49` before the weapon switch and then only by these weapons): 3 for the chainsaw and the bayonets (`0x40ccb8`), 1 for the Plasma Gun,
    /// the Multi-target Destroyers, the explosives and the spores (`0x40cfec`, `0x40d0f0`, `0x40d153`, `0x40cd6b`, `0x40cda0`), 2 for the Flame Thrower's second mode (`0x40d06a`, the first sets nothing); 0 for everything else.
    static func killKind(weapon: Int?) -> Int {
        switch weapon {
        case 15, 30, 31, 32: 3
        case 9, 11, 44, 17, 22: 1
        case 40: 2
        default: 0
        }
    }

    /// The weapons whose shot is a burst of tracer bullets (`Blob_CreateTracerBullet`, `0x4247c0`) and how many bullets the shot makes (the call's count: 10 for the rifles, 5 for the
    /// combat guns that have no entry of their own, 9 for the Combot weapon and, at each unit of its sweep, for the Rapid Fire's burst).
    static let tracerBullets: [Int: Int] = [0: 5, 1: 5, 2: 10, 3: 10, 5: 10, 6: 10, 12: 9, 41: 9]

    /// The four lasers' shots (`Blobs.swift`): from the muzzle (10, 14, 47) or the shooter's body (45) to the target's body (10, 45) or to 800 over his floor (14, 47).
    private func fireLaser(_ weapon: Int, from shooter: SIMD2<Float>, muzzle: SIMD3<Float>, to victim: SIMD2<Float>, targetHeight: Float) -> Int {
        let floor = SIMD3(victim.x, ground(victim.x, victim.y), victim.y)
        let body = floor + SIMD3(0, targetHeight, 0)
        let distance = max(abs(victim.x - shooter.x), abs(victim.y - shooter.y))
        switch weapon {
        case 10: return blobs.laserBeam(from: muzzle, to: body, distance: distance)
        case 45: return blobs.paralysisBeam(from: SIMD3(shooter.x, ground(shooter.x, shooter.y) + 2880, shooter.y), to: body, distance: distance)
        case 14: return blobs.enhancedLaserBolt(from: muzzle, to: floor)
        default: return blobs.takeoverBeam(from: muzzle, to: floor)
        }
    }

    /// `0x42af10` on each of the cells, at the height of the body of the unit standing there.
    private func plasmaBlasts(at cells: [GridPoint], now: Double) {
        blobs.advance(to: now)
        for cell in cells {
            let (x, z) = (Float(cell.x) * Battlefield.cellSize, Float(cell.y) * Battlefield.cellSize)
            let unit = figures.first { $0.value.x == x && $0.value.z == z }?.key
            blobs.plasmaExplosion2(x: x, z: z, height: ground(x, z) + (unit.flatMap { traits[$0]?.height } ?? 1600))
        }
    }

    /// What flies when a weapon fires, at the shot's BREAK frame. Returns how many ticks the first bullet needs to arrive (0: nothing flies, the hit is at once).
    private func fireEffects(from shooter: Figure, at victim: Figure?, target: Int, weapon: Int, melee: Bool, volley: [GridPoint] = [], shooterHeight: Float? = nil, now: Double) -> Int {
        guard !melee, let victim else { return 0 }
        // The shot goes to the target's whole body height (each creator's second `0x47ad30`); one at an empty cell takes the shooter's.
        let targetHeight = traits[target]?.height ?? shooterHeight ?? 1600
        // The muzzle is the node "M" of a soldier's model in the pose of the shot's animation at this moment (`0x42c660`). A model without it, as the aliens', fires from the shooter's body height over its cell (the start each creator holds before the call).
        func muzzlePoint(_ node: String) -> SIMD3<Float>? {
            guard let actor = actors[shooter.modelName] else { return nil }
            var animation = actor.fighting, frame: Float = 0
            if let clip = shooter.clip { animation = clip.animation; frame = clip.frame(at: now) }
            let placement = CharacterModel.placement(x: shooter.x, z: shooter.z, yaw: shooter.yaw, pitch: shooter.pitch, roll: shooter.roll, height: ground(shooter.x, shooter.z) + shooter.lift)
            return actor.model.nodePosition(named: node, animation: animation, frame: frame, placement: placement)
        }
        let muzzle = muzzlePoint("M") ?? SIMD3(shooter.x, ground(shooter.x, shooter.z) + (shooterHeight ?? 1600), shooter.z)
        let aim = SIMD3(victim.x, ground(victim.x, victim.z) + targetHeight, victim.z)
        func floorPoint(_ cell: GridPoint) -> SIMD3<Float> {
            let (x, z) = (Float(cell.x) * Battlefield.cellSize, Float(cell.y) * Battlefield.cellSize)
            return SIMD3(x, ground(x, z), z)
        }
        // The Rapid Fire's burst: nine rounds at every unit of the sweep (`0x40d269`...`0x40d2d1`).
        if weapon == 41, !volley.isEmpty {
            return volley.map { blobs.tracerBullets(from: muzzle, to: floorPoint($0) + SIMD3(0, targetHeight, 0), count: 9) }.max() ?? 0
        }
        if let count = Self.tracerBullets[weapon] {
            // The Combot weapon makes the burst twice in a row, from the model's nodes "M" and "MM", one gun each (`0x40d20d`, `0x40d23d`).
            let second = weapon == 12 ? muzzlePoint("MM") : nil
            let ticks = blobs.tracerBullets(from: muzzle, to: aim, count: count)
            return max(ticks, second.map { blobs.tracerBullets(from: $0, to: aim, count: count) } ?? 0)
        }
        switch weapon {
        case 4: return blobs.doubleFire(from: muzzle, to: aim)
        case 10, 45, 47, 14:
            return fireLaser(weapon, from: SIMD2(shooter.x, shooter.z), muzzle: muzzle, to: SIMD2(victim.x, victim.z), targetHeight: targetHeight)
        case 7, 40: return blobs.flameStream(from: muzzle, to: SIMD3(victim.x, ground(victim.x, victim.z), victim.z), count: weapon == 7 ? 4 : 10)
        case 9:
            let body = SIMD3(shooter.x, ground(shooter.x, shooter.z) + 2880, shooter.z)
            // A pair of bolts for every unit of the sweep, the n-th n / 3 ticks late (`0x40cf65`...`0x40cfea`).
            let floors = volley.isEmpty ? [SIMD3(victim.x, ground(victim.x, victim.z), victim.z)] : volley.map(floorPoint)
            return floors.enumerated().map { index, floor in blobs.plasmaBolts(from: body, to: floor, aim: floor, delay: index / 3) + index / 3 }.max() ?? 0
        case 11, 44:
            // The salvo (`0x426070`): six rockets from the shooter's body, a call for the target (variant 0) in the first mode and five calls with random points in the second.
            let body = SIMD3(shooter.x, ground(shooter.x, shooter.z) + 2880, shooter.z)   // a soldier's body height (the shooter's `0x47ad30`)
            let floor = SIMD3(victim.x, ground(victim.x, victim.z), victim.z)
            let aimPoint = floor   // `0x405100`: the character's own position (the translation of its object's matrix: the floor under him)
            let cellsOff = SIMD2(victim.x - shooter.x, victim.z - shooter.z) / Battlefield.cellSize
            let near = Int((cellsOff.x.rounded() * cellsOff.x.rounded() + cellsOff.y.rounded() * cellsOff.y.rounded()).squareRoot()) < 6   // `0x44ae10`
            var ticks = 0
            for call in 0..<(weapon == 44 ? 5 : 1) { ticks = max(ticks, blobs.rockets(from: body, to: floor, aim: aimPoint, variant: call, random: weapon == 44, near: near && weapon == 11)) }
            return ticks
        case 16: return blobs.needles(from: muzzle, to: aim)
        case 43:
            // The Plasma Gun's second mode (`0x427810`): from the shooter's body to the target's body.
            let body = SIMD3(shooter.x, ground(shooter.x, shooter.z) + 2880, shooter.z)
            return blobs.plasmaStream(from: body, to: SIMD3(victim.x, ground(victim.x, victim.z) + targetHeight, victim.z))
        case 26:
            // The Spike Gun (`0x425810`): from the shooter's body to the target's body (each `0x47ad30` above its cell's floor).
            let body = SIMD3(shooter.x, ground(shooter.x, shooter.z) + 2880, shooter.z)
            return blobs.spikeStream(from: body, to: SIMD3(victim.x, ground(victim.x, victim.z) + targetHeight, victim.z))
        case 23: return blobs.stingStream(from: muzzle, to: aim)
        case 29: return blobs.shockBolts(from: muzzle, to: aim)
        case 25: return blobs.sporeShot(from: muzzle, to: aim)
        case 13, 46:
            return blobs.grenade(from: muzzle, to: SIMD3(victim.x, ground(victim.x, victim.z) + targetHeight, victim.z), spidy: true)
        case 8, 42:
            // The grenade is aimed at the target's whole body height (`0x425ca0`: the occupant's `0x47ad30` above the cell's floor).
            return blobs.grenade(from: muzzle, to: SIMD3(victim.x, ground(victim.x, victim.z) + targetHeight, victim.z))
        default: return 0
        }
    }

    /// Queues only a heal step (for headless pictures).
    public func skipToHeal(unit: Int, amount: Int) { queue = [.heal(unit: unit, amount: amount)] }

    /// Queues only a box message (for headless pictures).
    public func skipToFound(unit: Int, message: Int, cell: GridPoint) { queue = [.found(unit: unit, message: message, cell: cell)] }

    /// Queues only the skill-up step (for headless pictures).
    public func skipToSkillUp(unit: Int, levels: Int) {
        queue = [.skillUp(unit: unit, levels: levels)]
    }

    /// Fires a weapon's shot effect from one cell to another, and its impact where it ends, at `now`, without a shot (for headless pictures).
    public func spawnShot(weapon: Int, fromCell from: GridPoint, toCell to: GridPoint, now: Double) {
        let size = Battlefield.cellSize
        let start = SIMD3(Float(from.x) * size, ground(Float(from.x) * size, Float(from.y) * size) + 1280, Float(from.y) * size)
        let end = SIMD3(Float(to.x) * size, ground(Float(to.x) * size, Float(to.y) * size) + 960, Float(to.y) * size)
        blobs.advance(to: now)
        if let count = Self.tracerBullets[weapon] { blobs.tracerBullets(from: start, to: end, count: count) }
        else if weapon == 4 { blobs.doubleFire(from: start, to: end) }
        else if weapon == 10 || weapon == 45 || weapon == 47 || weapon == 14 {
            _ = fireLaser(weapon, from: SIMD2(start.x, start.z), muzzle: start, to: SIMD2(end.x, end.z), targetHeight: 2880)
        }
        else if weapon == 7 || weapon == 40 { blobs.flameStream(from: start, to: end, count: weapon == 7 ? 4 : 10) }
        else if weapon == 16 { blobs.needles(from: start, to: end) }
        else if weapon == 43 { blobs.plasmaStream(from: SIMD3(start.x, start.y + 1600, start.z), to: SIMD3(end.x, end.y + 640, end.z)) }
        else if weapon == 26 { blobs.spikeStream(from: SIMD3(start.x, start.y + 1600, start.z), to: SIMD3(end.x, end.y + 640, end.z)) }
        else if weapon == 23 { blobs.stingStream(from: start, to: end) }
        else if weapon == 29 { blobs.shockBolts(from: start, to: end) }
        else if weapon == 25 { blobs.sporeShot(from: start, to: end) }
        else if weapon == 9 { blobs.plasmaBolts(from: SIMD3(start.x, start.y + 1600, start.z), to: end, aim: end) }
        else if weapon == 11 || weapon == 44 { blobs.rockets(from: SIMD3(start.x, start.y + 1600, start.z), to: end, aim: end, variant: 0, random: weapon == 44, near: false); if weapon == 44 { blobs.fireWheel(x: end.x, z: end.z, floor: ground(end.x, end.z)) } }
        else if weapon == 13 { blobs.grenade(from: start, to: SIMD3(end.x, end.y + 640, end.z), spidy: true) }
        else if weapon == 8 || weapon == 42 { blobs.grenade(from: start, to: SIMD3(end.x, end.y + 640, end.z)) }
        else if weapon == 46 { blobs.landingDust(x: end.x, z: end.z, floor: ground(end.x, end.z)) }
    }

    /// Fires a burst of tracers from one cell to another at `now`, without a shot (for headless pictures).
    public func spawnTracers(fromCell from: GridPoint, toCell to: GridPoint, count: Int, now: Double) {
        let size = Battlefield.cellSize
        let start = SIMD3(Float(from.x) * size, ground(Float(from.x) * size, Float(from.y) * size) + 1280, Float(from.y) * size)
        let end = SIMD3(Float(to.x) * size, ground(Float(to.x) * size, Float(to.y) * size) + 960, Float(to.y) * size)
        blobs.tracerBullets(from: start, to: end, count: count)
    }

    /// Starts the effects of a hit (and a kill) on a cell at `now`, without a shot (for headless pictures).
    public func spawnEffects(atCell cell: GridPoint, unit: Int? = nil, killed: Bool, now: Double, weapon: Int? = nil) {
        if weapon == 9 { plasmaBlasts(at: [cell], now: now) }
        spawnEffects(at: Figure(modelName: "", banner: false, x: Float(cell.x) * Battlefield.cellSize, z: Float(cell.y) * Battlefield.cellSize, yaw: 0), unit: unit, killed: killed, now: now, weapon: weapon)
    }

    /// The models that never turn: the Norc'Yn's body and arms.
    static func isFixedFigure(_ model: String) -> Bool { model == "PC_011" || model == "PC_ArmL_011" || model == "PC_ArmR_011" }

    private func model(_ name: String) -> Prototype? {
        if let cached = effectModels[name] { return cached }
        guard let prototype = try? objects.prototype(named: name) else { return nil }
        effectModels[name] = prototype
        return prototype
    }

    /// For headless checks: the live effect blobs grouped by type, with the first one's kind, velocity and life.
    public var debugBlobTypes: String {
        Dictionary(grouping: blobs.blobs, by: \.type).sorted { $0.key < $1.key }.map { type, list in
            "type \(type) x\(list.count) \(list[0].kind) v=\(list[0].velocity) life=\(list[0].life) delay=\(list[0].delay)"
        }.joined(separator: "\n")
    }

    /// The sprite blobs to draw (a cell of the `anim` sheet each, added to the picture).
    public var spriteBlobs: [BlobSystem.Blob] { blobs.blobs.filter { $0.delay == 0 && $0.kind == .sprite && $0.life > 0 && $0.type != 59 } }

    /// The model blobs (gore, rods, cases, sparks, cards) as geometry with their own polygons and pictures: the gore from the blood splashes of the effect sheet, black see-through, the glowing ones (type 28) added to the picture.
    private func appendBlobModels(to mesh: inout RenderMesh) {
        for blob in blobs.blobs where blob.delay == 0 {
            guard case .model(let name) = blob.kind, let prototype = model(name) else { continue }
            let (c, s) = (cos(blob.spin), sin(blob.spin))
            let centre = blob.position
            // The engine draws each polygon of an `A_*` model only from its front (`RenderMesh.append`): a flat card vanishes from behind, and of two glowing polygons back to back one is added.
            let eye = name.hasPrefix("A_") ? viewEye : nil
            if name.hasPrefix("A_BLUT") || name == "A_EXPL03.3DI" || name == "A_EXPL04.3DI" || blob.type == 18 {
                // The pieces of type 18 turn all three angle words alike (`0x41ff28`: +140 a draw each); the other blood and explosion cards keep the zero words they are made with.
                let words = SIMD3<Float>(repeating: blob.type == 18 ? blob.spin : 0)
                mesh.append(prototype, seenFrom: eye) { v in centre + Self.engineTurn(SIMD3(Float(v.x), Float(v.y), Float(v.z)), words: words) }
            } else if blob.type == 52 {
                // the bomber: the yaw, then the second angle word
                mesh.append(prototype, seenFrom: eye) { v in centre + Self.bomberPoint(SIMD3(Float(v.x), Float(v.y), Float(v.z)), spin: blob.spin, tilt: blob.tumble.z) }
            } else if blob.type == 38 || blob.type == 1 || blob.type == 12 {
                // the lasers' rods and squares and the second plasma mode's bolts and cards (`Blob.tumble` holds the three words)
                mesh.append(prototype, seenFrom: eye) { v in centre + Self.engineTurn(SIMD3(Float(v.x), Float(v.y), Float(v.z)), words: blob.tumble) }
            } else if blob.type == 6 || blob.type == 77 || blob.type == 0 || blob.type == 29 || blob.type == 39 || blob.type == 5 {
                // a grenade, a bomb's splinter and the pieces of a broken wall, roof or floor tumble about their three axes
                let (sx, cx, sy, cy, sz, cz) = (sin(blob.tumble.x), cos(blob.tumble.x), sin(blob.tumble.y), cos(blob.tumble.y), sin(blob.tumble.z), cos(blob.tumble.z))
                mesh.append(prototype, seenFrom: eye) { v in
                    let p = SIMD3(Float(v.x), Float(v.y), Float(v.z))
                    let a = SIMD3(p.x, p.y * cx - p.z * sx, p.y * sx + p.z * cx)
                    let b = SIMD3(a.x * cy + a.z * sy, a.y, -a.x * sy + a.z * cy)
                    let r = SIMD3(b.x * cz - b.y * sz, b.x * sz + b.y * cz, b.z)
                    return centre + SIMD3(r.x, r.z, r.y)
                }
            } else if blob.type == 15 || blob.type == 72 || blob.type == 26 || blob.type == 27 || blob.type == 19 || blob.type == 61 {
                // a tracer rod lies along its flight (the model's long axis is y)
                let along = simd_normalize(blob.velocity + SIMD3(0, 0.001, 0))
                let across = simd_normalize(simd_cross(SIMD3(0, 1, 0), along)), above = simd_cross(along, across)
                mesh.append(prototype, seenFrom: eye) { v in centre + across * Float(v.x) + along * Float(v.y) + above * Float(v.z) }
            } else {
                mesh.append(prototype, seenFrom: eye) { v in
                    let (x, y) = (Float(v.x), Float(v.y))
                    return centre + SIMD3(x * c - y * s, Float(v.z), x * s + y * c)
                }
            }
        }
    }

    // MARK: Angles

    static func heading(from shooter: Figure, to target: Figure?) -> Float {
        guard let target else { return shooter.yaw }
        let d = GridPoint(Int((target.x - shooter.x).rounded()), Int((target.z - shooter.z).rounded()))
        return Float(Facing.nearest(to: d).rawValue) * .pi / 4
    }

    /// The signed shortest turn from `a` to `b`, in (-π, π].
    static func difference(_ a: Float, _ b: Float) -> Float {
        var d = (b - a).truncatingRemainder(dividingBy: 2 * .pi)
        if d > .pi { d -= 2 * .pi }
        if d <= -.pi { d += 2 * .pi }
        return d
    }

    /// A point of the bomber's model (x, its long axis y, z up) as drawn, x, up, depth from the plane's place: turned to its heading (`spin`), **then** tilted about the world's depth axis by `tilt`, the second angle word (+3 a tick, `0x41e63d`).
    /// The engine applies the three words in that order about fixed axes (`_E3D_init_matrix_RzRxRy`, `docs/reference/rendering.md`), so on its diagonal course the plane dips its nose and one wing together.
    static func bomberPoint(_ p: SIMD3<Float>, spin: Float, tilt: Float) -> SIMD3<Float> {
        let x = p.x * cos(spin) - p.y * sin(spin), depth = p.x * sin(spin) + p.y * cos(spin)
        return SIMD3(x * cos(tilt) + p.z * sin(tilt), -x * sin(tilt) + p.z * cos(tilt), depth)
    }

    /// A model point (x, depth, height) turned by an object's three angle words (in radians) as `_E3D_init_matrix_RzRxRy` does, in the scene's coordinates (x, height, depth):
    /// about the vertical first, then about x, then about the depth axis, each about the scene's fixed axes.
    static func engineTurn(_ p: SIMD3<Float>, words: SIMD3<Float>) -> SIMD3<Float> {
        let (sx, cx, sy, cy, sz, cz) = (sin(words.x), cos(words.x), sin(words.y), cos(words.y), sin(words.z), cos(words.z))
        let a = SIMD3(p.x * cz + p.y * sz, -p.x * sz + p.y * cz, p.z)
        let b = SIMD3(a.x, a.y * cx + a.z * sx, -a.y * sx + a.z * cx)
        return SIMD3(b.x * cy + b.z * sy, -b.x * sy + b.z * cy, b.y)
    }

    static func turn(_ yaw: Float, toward target: Float, by amount: Float) -> Float {
        let d = difference(yaw, target)
        return abs(d) <= amount ? target : yaw + (d > 0 ? amount : -amount)
    }

    // MARK: Drawing

    /// The cells of the aliens no soldier sees but a scanner detects. Each shows the model `A_BLIB.3DI`, which turns: a detected unit's character is switched to the blip (`0x479370` sets its draw mode 3) and the loop at `0x407160`
    /// adds 50 angle units (of 4096 to a turn) to its rotation every frame (20 a second).
    /// A unit whose walk is playing or still to come shows no spike on the cell it ends on, where the state already has it: a spike there while the figure still walks in sight would be one alien too many (the user's report); it appears when the walk is
    /// over. Until the walk begins, the spike stays where it was (`waitingMarks`): the walk `0x46e220` changes no unit's visible state, so the original leaves a waiting alien's spike alone while the ones before it move.
    public var hiddenMarkers: [GridPoint] { markedUnits.filter { !riders.contains($0.key) && !walkers.contains($0.key) && (!pendingAppearances.contains($0.key) || insertedByScript.contains($0.key)) }.map(\.value) + waitingMarks.values }
    /// The spikes of the units whose first queued walk has not begun, on the cells they stood on when it was queued.
    private var waitingMarks: [Int: GridPoint] = [:]
    private var walkers: Set<Int> {
        var units: Set<Int> = []
        for step in queue.map({ $0 }) + (active.map { [$0.step] } ?? []) { switch step { case .walk(let unit, _), .jump(let unit, _, _): units.insert(unit); default: break } }
        return units
    }
    /// The detected aliens and the cells they stand on in the state (`PlaySession.refresh`).
    public var markedUnits: [Int: GridPoint] = [:]
    /// Where the spikes stand (x, z in world units): on the cells of `hiddenMarkers` and under the platforms that carry one.
    public var markerPositions: [SIMD2<Float>] {
        hiddenMarkers.map { SIMD2(Float($0.x), Float($0.y)) * Battlefield.cellSize } + ridingMarks.keys.sorted().compactMap { ridingMarks[$0] }
    }

    /// The script's warning lights (`CreateBGB` type 2): `A_FLIGHT.3DI` turning about the vertical by `step` of 4096 each draw (`0x41e55a`; a positive step turns clockwise seen from above, like a mine), its flat beam (a glowing polygon, black see-through) sweeping round.
    public var beacons: [GameState.Beacon] = []

    /// The cells with a shield on them (`GameState.fields`); the stage draws them because they turn.
    public var shieldCells: [GridPoint] = []
    /// The shields (`A_SHILD.3DI`, a scene object of kind 3: `0x42fc63`): the scene-object loop (`0x407292`) turns the yaw word with each draw by `0x19`, `0x33` or `0x66` as the object's byte +0x41 is 1, 2 or another number. The creator
    /// copies the cell's phase there, always 2 (`0x42fbf9`), and nothing remakes the object at a turn change, so a shield turns like a mine, 51 of 4,096 a draw.
    private func appendShields(to mesh: inout RenderMesh, now: Double) {
        shieldBirth = shieldBirth.filter { shieldCells.contains($0.key) }
        guard !shieldCells.isEmpty, let shield = model("A_SHILD.3DI"), !shield.polygons.isEmpty else { return }
        let draws = Int((now * Self.drawsPerSecond).rounded(.down))
        let size = Battlefield.cellSize, low = Float(shield.boundsMin.z)
        for cell in shieldCells {
            let born = shieldBirth[cell] ?? draws
            shieldBirth[cell] = born
            let angle = -Float((max(0, draws - born) * 51) % 4096) * 2 * .pi / 4096
            let (c, s) = (cos(angle), sin(angle))
            let lag = groundObjectLag[cell] ?? .zero
            let (cx, cz) = (Float(cell.x) * size + lag.x, Float(cell.y) * size + lag.y)
            let base = ground(cx, cz)
            mesh.append(shield, seenFrom: viewEye) { v in SIMD3(cx + Float(v.x) * c - Float(v.y) * s, base + Float(v.z) - low, cz + Float(v.x) * s + Float(v.y) * c) }
        }
    }
    private var shieldBirth: [GridPoint: Int] = [:]

    /// The cells with a mine on them (`GameState.mines`); the stage draws them because they turn.
    public var mineCells: [GridPoint] = []
    /// The mines that have a model on the floor now: those of the state that have landed, and those a flame thrower's shot is about to burn.
    public var drawnMineCells: [GridPoint] {
        mineCells.filter { !hiddenMineCells.contains($0) } + burningMineCells.filter { !mineCells.contains($0) }.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
    }
    private var burningMineCells: Set<GridPoint> = []
    /// What a shot's flames change on the floor, held back until they arrive.
    private struct Scorch {
        var fires: Set<GridPoint> = [], mines: Set<GridPoint> = []
    }
    private func settle(_ scorch: Scorch) {
        hiddenFireCells.subtract(scorch.fires)
        burningMineCells.subtract(scorch.mines)
    }

    /// The mines (`A_MINE.3DI`, a scene object of kind 2: `0x42fa70` pushes the kind 2): the scene-object loop of `0x407100` adds `0x33` (51 of 4,096) to the object's yaw word (+0x24, the turn about the vertical) with each draw
    /// (`0x407199`, the draw's animate flag set), so a mine turns once in about four seconds (51 x 20 a second). The object is made with every angle word 0 (`0x42fb3d`: the creator's arguments are all 0 but the kind), so **each mine
    /// starts at 0 on the draw it is made** (here: the first draw it is seen, after its bomb has landed, `hiddenMineCells`) and turns from there. The record's yaw word is the map record's: the sense is `Battlefield.propMapping`'s
    /// (the word negated, which the crates' ring in `_C_126` fixes). It stands on its cell with the model's own origin over it (the five-cornered base is centred on it, not on its box).
    private func appendMines(to mesh: inout RenderMesh, now: Double) {
        mineBirth = mineBirth.filter { drawnMineCells.contains($0.key) }
        guard !drawnMineCells.isEmpty, let mine = model("A_MINE.3DI"), !mine.polygons.isEmpty else { return }
        let draws = Int((now * Self.drawsPerSecond).rounded(.down))
        let size = Battlefield.cellSize, low = Float(mine.boundsMin.z)
        for cell in drawnMineCells {
            let born = mineBirth[cell] ?? draws
            mineBirth[cell] = born
            let angle = -Float((max(0, draws - born) * 51) % 4096) * 2 * .pi / 4096
            let (c, s) = (cos(angle), sin(angle))
            let lag = groundObjectLag[cell] ?? .zero
            let (cx, cz) = (Float(cell.x) * size + lag.x, Float(cell.y) * size + lag.y)
            let base = ground(cx, cz)
            mesh.append(mine, seenFrom: viewEye) { v in SIMD3(cx + Float(v.x) * c - Float(v.y) * s, base + Float(v.z) - low, cz + Float(v.x) * s + Float(v.y) * c) }
        }
    }
    /// The draw each mine was first drawn on (its own turn starts there).
    private var mineBirth: [GridPoint: Int] = [:]

    /// The fires on the ground (`0x42f840`: a flame thrower's, an explosion pack's on an alien tube's grate): the model by phase (4 and up `A_FIRE1`, 2-3 `A_FIRE2`, 0-1 `A_FIRE3`), a scene object of kind 1 at the cell object's position moved by `rand(-300, 600)`
    /// along both axes. The scene-object loop (`0x407179`, kind 1 at `0x4071af`, the draw's animate flag set) gives the **second angle word of each of the model's two parts (+0x2a and +0x30, the turn about the vertical) a new random value 0...4095
    /// every draw**, 20 a second: the flame cards of each part (two crossed ones, `A_FIRE1`'s vertices 4...11 and 12...19) jump to a new heading each draw, which is the flicker; the glow on the floor (vertices 0...3) stays. The part records give the pivot
    /// (the glow's height) the cards' vertices are relative to. *Inferred:* that the first part runs from its first vertex to the next part's (the counts in the records, 1 and 3, are not understood); the random values here come from a hash of the cell and the draw (the
    /// executable's random state is not known), the same for every picture of one draw.
    public var fireObjects: [(cell: GridPoint, phase: Int)] = []
    private func appendFires(to mesh: inout RenderMesh, now: Double) {
        guard !fireObjects.isEmpty else { return }
        let draws = Int((now * Self.drawsPerSecond).rounded(.down))
        let size = Battlefield.cellSize
        for fire in fireObjects where !hiddenFireCells.contains(fire.cell) {
            guard let prototype = model(fire.phase >= 4 ? "A_FIRE1.3DI" : fire.phase >= 2 ? "A_FIRE2.3DI" : "A_FIRE3.3DI") else { continue }
            let cell = fire.cell
            // The place within the cell is rolled once when the fire is made (the game's random state is not known: a hash of the cell stands in, so it is the same every time).
            func jitter(_ salt: Int) -> Float { Float(((cell.x &* 7919 &+ cell.y &* 104729 &+ salt &* 15485863) % 601 + 601) % 601 - 300) }
            let lag = groundObjectLag[cell] ?? .zero
            let (cx, cz) = (Float(cell.x) * size + jitter(1) + lag.x, Float(cell.y) * size + jitter(2) + lag.y)
            let base = wallHeight(cell) ?? ground(cx, cz)
            var turned = prototype.vertices
            for (index, part) in prototype.turningParts.enumerated() {
                // A word of 0...4095 a draw, a new one each (`0x4071c6`: `rand(0, 0x1000)`).
                var hash = UInt64(truncatingIfNeeded: cell.x &* 73856093 ^ cell.y &* 19349663 ^ draws &* 83492791 ^ (index + 1) &* 2654435761)
                hash = (hash ^ (hash >> 13)) &* 0x5bd1e995; hash ^= hash >> 15
                let angle = Float(hash % 4096) * 2 * .pi / 4096
                let (c, s) = (cos(angle), sin(angle))
                for i in part.vertices {
                    let v = prototype.vertices[i]
                    turned[i] = SIMD3(part.pivot.x + Int32((Float(v.x) * c - Float(v.y) * s).rounded()), part.pivot.y + Int32((Float(v.x) * s + Float(v.y) * c).rounded()), part.pivot.z + v.z)
                }
            }
            let shown = Prototype(name: prototype.name, radius: prototype.radius, boundsMin: prototype.boundsMin, boundsMax: prototype.boundsMax, vertices: turned, polygons: prototype.polygons)
            let start = mesh.vertices.count
            mesh.append(shown, seenFrom: viewEye) { v in SIMD3(cx + Float(v.x), base + Float(v.z), cz + Float(v.y)) }
            // The fire's polygons are type 28: `RenderMesh` already marks them added to what lies behind (mode 6), which is why a fire is brighter than the "see-through black" (mode 2) they were given before.
            _ = start
        }
    }

    /// The glows `SetGroundFire` scattered (`0x42fcb0`): `GLOW1.3DI` (kind 2) and `GLOW2.3DI` (kind 1), both made as scene objects of type 4. The loop `0x407179` (case `0x40726a`, the animate flag set) adds `rand(0, 0x1000)` to the object's yaw word
    /// (+0x24) **every draw**: each draw the glow's quads stand turned to a new heading about their middle, 20 times a second, which is the flashing. The random values here come from a hash of the cell and the draw.
    /// The state's glows plus the ones still waiting for their burst to play (`burstingGlows`).
    public var glowObjects: [GameState.Glow] = []
    private func appendGlows(to mesh: inout RenderMesh, now: Double) {
        let glows = glowObjects + burstingGlows
        guard !glows.isEmpty else { return }
        let draws = Int((now * Self.drawsPerSecond).rounded(.down))
        let size = Battlefield.cellSize
        for glow in glows {
            guard let prototype = model(glow.model) else { continue }
            let cell = glow.cell
            let (cx, cz) = (Float(cell.x) * size + glow.offset.x, Float(cell.y) * size + glow.offset.y)
            let base = wallHeight(cell) ?? ground(cx, cz)
            var hash = UInt64(truncatingIfNeeded: cell.x &* 73856093 ^ cell.y &* 19349663 ^ draws &* 83492791 ^ glow.kind &* 2654435761)
            hash = (hash ^ (hash >> 13)) &* 0x5bd1e995; hash ^= hash >> 15
            let angle = Float(hash % 4096) * 2 * .pi / 4096
            let (c, s) = (cos(angle), sin(angle))
            mesh.append(prototype) { v in SIMD3(cx + Float(v.x) * c - Float(v.y) * s, base + Float(v.z), cz + Float(v.x) * s + Float(v.y) * c) }
        }
    }

    private func appendBeacons(to mesh: inout RenderMesh, now: Double) {
        guard !beacons.isEmpty, let lamp = model("A_FLIGHT.3DI"), !lamp.polygons.isEmpty else { return }
        let draws = Int((now * Self.drawsPerSecond).rounded(.down))
        for beacon in beacons {
            let turn = (draws * beacon.step) % 4096
            // The word is the blob's yaw (+0x28 of the record = +0x24 of the scene object it embeds), turned by the same matrix as a prop's: the sense of `Battlefield.propMapping` (the word negated).
            let angle = -Float(turn) * 2 * .pi / 4096
            let (c, s) = (cos(angle), sin(angle))
            let origin = beacon.position
            func place(_ v: SIMD3<Int32>) -> SIMD3<Float> { SIMD3(origin.x + Float(v.x) * c - Float(v.y) * s, origin.y + Float(v.z), origin.z + Float(v.x) * s + Float(v.y) * c) }
            mesh.append(lamp, seenFrom: viewEye) { place($0) }
        }
    }

    private func appendHiddenMarkers(to mesh: inout RenderMesh, now: Double) {
        appendBeacons(to: &mesh, now: now)
        appendMines(to: &mesh, now: now)
        appendShields(to: &mesh, now: now)
        appendFires(to: &mesh, now: now)
        appendGlows(to: &mesh, now: now)
        let spikes = markerPositions
        guard !spikes.isEmpty, let blip = model("A_BLIB.3DI"), !blip.polygons.isEmpty else { return }
        let angle = Float((now * Self.drawsPerSecond).rounded(.down)) * 50 * 2 * .pi / 4096
        let (c, s) = (cos(angle), sin(angle))
        for spike in spikes {
            let (cx, cz) = (spike.x, spike.y)
            let base = ground(cx, cz)
            // Every polygon of `A_BLIB` is type 28, so the mesh already marks it glowing (mode 6, added to what lies behind).
            mesh.append(blip, seenFrom: viewEye) { v in SIMD3(cx + Float(v.x) * c - Float(v.y) * s, base + Float(v.z), cz + Float(v.x) * s + Float(v.y) * c) }
        }
    }

    /// Every figure posed at `now`: playing clips, otherwise standing.
    /// The height of the floor at renderer (x, z), for maps whose floors are not all level (`Battlefield.groundHeights`).
    public var floorAt: (Float, Float) -> Float = { _, _ in 0 }
    /// Where an effect on a wall cell stands (`GameState.wallHeight`). The executable places a grate's smoke (`0x423770`), the fires on the ground (`0x42f840`) and a Mine Thrower shell's burst at the cell object's position, height included.
    public var wallHeight: (GridPoint) -> Float? = { _ in nil }
    /// The floor at (x, z): `floorAt`, except under a sliding platform, which is its own floor. The map's floor between a platform's two stops is the bottom of its shaft (-360,000 in `_C_105`); the soldiers and aliens
    /// riding it were drawn there, 112 cells down, and showed again only when the slide ended and the cells of the landing got the platform's height.
    private func ground(_ x: Float, _ z: Float) -> Float {
        if let slide = platformSlide, abs(x - slide.x) <= 1.5 * Battlefield.cellSize, abs(z - slide.z) <= 1.5 * Battlefield.cellSize { return slide.top }
        return floorAt(x, z)
    }
    private var platformSlide: (x: Float, z: Float, top: Float)?

    /// The four stand animation slots, and the clock their draws are counted by.
    private(set) var standSlots = StandSlots()
    private var standClock: (time: Double, draws: Double)?
    /// The unit record the first slot is kept for (`_C_118`: the Norc'Yn, record 0; see `StandSlots`).
    public var standFavourite: Int? {
        get { standSlots.favourite }
        set { standSlots.favourite = newValue }
    }

    /// Runs the draws due by `now`: 20 a second while something plays, 30 while the battle waits.
    private func drawStandSlots(to now: Double) {
        guard var clock = standClock else { standClock = (now, 0); return }
        clock.draws += max(now - clock.time, 0) * (isBusy ? Self.drawsPerSecond : Self.interfaceDrawsPerSecond)
        clock.time = now
        // A long gap (another window) is not caught up with.
        let due = min(Int(clock.draws + 1e-6), 300)
        clock.draws -= Double(Int(clock.draws + 1e-6))
        standClock = clock
        for _ in 0..<due {
            standSlots.draw { unit in
                guard let figure = figures[unit], figure.clip == nil else { return nil }
                return actors[figure.modelName]?.standing?.duration
            }
        }
    }

    public func mesh(now: Double) -> RenderMesh {
        var mesh = RenderMesh()
        let behindTheEyes = walkerBehindTheEyes
        drawStandSlots(to: now)
        for (unit, figure) in figures where unit != behindTheEyes {
            guard let actor = actors[figure.modelName] else { continue }
            var animation = actor.standing
            var frame: Float = 0
            if figure.clip == nil, actor.standing != nil { frame = standSlots.frame(of: unit) }
            if let clip = figure.clip {
                animation = clip.animation
                frame = clip.frame(at: now)
                if clip.animation.duration > 0 {
                    frame = clip.loops ? frame.truncatingRemainder(dividingBy: clip.animation.duration) : min(frame, clip.animation.duration)
                }
            }
            let placement = CharacterModel.placement(x: figure.x, z: figure.z, yaw: figure.yaw, pitch: figure.pitch, roll: figure.roll, height: ground(figure.x, figure.z) + figure.lift)
            mesh.append(actor.model.mesh(objects: objects, animation: animation, frame: frame, placement: placement,
                                         showsBanner: figure.banner, inPlace: true))
        }
        blobs.advance(to: now)
        appendBlobModels(to: &mesh)
        for (_, thing) in pushed {
            guard let prototype = model(thing.model) else { continue }
            Battlefield.place(prototype, atCell: SIMD2(thing.position.x, thing.position.z), ground: thing.position.y, in: &mesh)
        }
        if let shift = worldSlide?.shift, shift != .zero { for i in mesh.vertices.indices { mesh.vertices[i].position += shift } }
        appendHiddenMarkers(to: &mesh, now: now)
        return mesh
    }
}
