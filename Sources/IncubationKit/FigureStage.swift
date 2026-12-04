import Foundation
import simd

/// The units of a mission as figures on the battlefield, and the animation that takes them from where the
/// last picture left them to where the rules have already put them.
///
/// `GameState` changes at once; this plays it back. The state's `happenings` (walks, shots) are queued and
/// shown one after the other: a walk moves the figure cell by cell with the move animation (`M0`), a shot
/// turns the shooter and plays the fight animation (`F0`, or `F1` for blows) with the hit landing on the
/// animation's `BREAK` event, and a kill lays the target down. When the queue is empty the figures stand where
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
        /// 0 upright, 1 lying on its back.
        public var fall: Float = 0
    }

    public struct Clip {
        public let animation: CharacterAnimation
        public let started: Double
        public let loops: Bool
    }

    /// What the figures do at the pace of the original's animation frames (a guess: the files carry none).
    public static let framesPerSecond: Double = 30
    /// How fast a figure turns, radians a second.
    public static let turnRate: Float = 9
    /// How long a killed figure takes to fall, seconds.
    public static let fallTime: Double = 0.7

    private enum Step {
        case walk(unit: Int, path: [GridPoint])
        case shoot(attacker: Int, target: Int, hit: Bool, killed: Bool, melee: Bool)
        /// The weapon ran out of ammunition or reached its heat limit: the camera circles the soldier while the message shows.
        case alert(unit: Int, hot: Bool)
    }

    private struct Active {
        var step: Step
        var started: Double
        var last: Double
        var leg = 0
        var waypoints: [SIMD2<Float>] = []
        var fired = false
        var fallStarted: Double?
        /// When the shot's turn ended and its animation began; its length and hit time in seconds (a blow
        /// without an animation lasts 0.4 s and lands halfway).
        var fightStarted: Double?
        var fightLength = 0.4
        var hitAt = 0.2
    }

    private let actors: [String: Actor]
    private let objects: ObjectLibrary
    public private(set) var figures: [Int: Figure] = [:]
    private var queue: [Step] = []
    private var active: Active?

    public init(actors: [String: Actor], objects: ObjectLibrary) {
        self.actors = actors
        self.objects = objects
    }

    public var isBusy: Bool { active != nil || !queue.isEmpty || !effects.isEmpty }

    // MARK: State

    /// Brings the figures in line with the state. While a playback runs only figures that are missing are
    /// added, so the ones being animated keep the place the picture last showed them at.
    public func reconcile(_ state: GameState, catalogue: CharacterCatalogue, hiding hidden: Set<Int> = []) {
        let playing = isBusy
        var seen: Set<Int> = []
        for unit in state.units where unit.isAlive && !hidden.contains(unit.id) {
            guard let position = unit.position, let name = catalogue.modelName(for: unit, rules: state.rules), actors[name] != nil else { continue }
            seen.insert(unit.id)
            if playing, figures[unit.id] != nil { continue }
            figures[unit.id] = Figure(modelName: name, banner: unit.equipment.contains(Loadout.Item.banner),
                                      x: Float(position.x) * Battlefield.cellSize, z: Float(position.y) * Battlefield.cellSize,
                                      yaw: Float(unit.facing.rawValue) * .pi / 4)
        }
        if !playing { figures = figures.filter { seen.contains($0.key) } }
    }

    /// Cancels the playback: the next `reconcile` puts every figure where the state has it.
    public func skip() {
        queue = []
        active = nil
        effects = []
        cinematic = nil
        pointOfView = nil
    }

    // MARK: Queue

    public func enqueue(_ happenings: [GameState.Happening]) {
        for happening in happenings {
            switch happening {
            case .moved(let unit, let path): queue.append(.walk(unit: unit, path: path))
            case .shot(let attacker, let target, let hit, let killed, let melee): queue.append(.shoot(attacker: attacker, target: target, hit: hit, killed: killed, melee: melee))
            case .weaponAlert(let unit, let hot): queue.append(.alert(unit: unit, hot: hot))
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
                guard !queue.isEmpty else {
                    effects.removeAll { now - $0.born > $0.life }
                    return !effects.isEmpty
                }
                active = begin(queue.removeFirst(), now: now)
                if active == nil { continue }
            }
            if step(&active!, now: now) { return true }
            finish(active!)
            active = nil
        }
        return isBusy
    }

    private func begin(_ step: Step, now: Double) -> Active? {
        switch step {
        case .walk(let unit, let path):
            guard let figure = figures[unit], let actor = actors[figure.modelName] else { return nil }
            var active = Active(step: step, started: now, last: now)
            active.waypoints = [SIMD2(figure.x, figure.z)] + path.map { SIMD2(Float($0.x) * Battlefield.cellSize, Float($0.y) * Battlefield.cellSize) }
            if let walking = actor.walking { figures[unit]?.clip = Clip(animation: walking, started: now, loops: true) }
            return active
        case .shoot(let attacker, _, _, _, _):
            guard figures[attacker] != nil else { return nil }
            return Active(step: step, started: now, last: now)
        case .alert(let unit, let hot):
            guard figures[unit] != nil else { return nil }
            cinematic = Cinematic(unit: unit, hot: hot, progress: 0)
            onSound?("jammed")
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
    }
    public private(set) var cinematic: Cinematic?

    /// While a unit that is seen walks on the computer's turn, the camera is in its eyes (`0x46e41b`: camera mode 4, the eye on the walker at its body height, looking at where it goes at
    /// that height less 160; only when the option "Enemy Move" is on and the move is seen).
    public struct PointOfView: Equatable {
        public var eye: SIMD3<Float>
        public var target: SIMD3<Float>
    }
    public private(set) var pointOfView: PointOfView?
    /// The eye height (the unit type's height byte times 160) of the units whose walks are shown from their own eyes.
    public var eyeHeights: [Int: Float] = [:]
    /// What the camera shows is one frame in 25 a second (a guess, like the cut-scenes').
    public static let cinematicFrames = 40
    /// Called with the name of a sound at the moment the stage starts something that makes one.
    public var onSound: ((String) -> Void)?

    /// Plays one step up to `now`; true while it is not over.
    private func step(_ active: inout Active, now: Double) -> Bool {
        let dt = Float(max(0, now - active.last))
        active.last = now
        switch active.step {
        case .alert:
            let progress = Float((now - active.started) * 25 / Double(Self.cinematicFrames))
            cinematic?.progress = min(progress, 1)
            return progress < 1
        case .walk(let unit, _):
            guard var figure = figures[unit], let actor = actors[figure.modelName] else { return false }
            // A walk cycle of the animation covers one cell; without one, two cells a second.
            let cellsPerSecond = Float(actor.walking.map { $0.duration > 0 ? Self.framesPerSecond / Double($0.duration) : 2 } ?? 2)
            var distance = cellsPerSecond * Battlefield.cellSize * dt
            while active.leg + 1 < active.waypoints.count {
                let here = SIMD2(figure.x, figure.z)
                let to = active.waypoints[active.leg + 1]
                let way = to - here
                let length = simd_length(way)
                if length > 0.5 { figure.yaw = Self.turn(figure.yaw, toward: atan2(way.x, way.y), by: Self.turnRate * dt) }
                if length <= distance {
                    figure.x = to.x; figure.z = to.y
                    distance -= length
                    active.leg += 1
                } else {
                    figure.x += way.x / length * distance
                    figure.z += way.y / length * distance
                    distance = 0
                    break
                }
            }
            figures[unit] = figure
            if let height = eyeHeights[unit] {
                let goal = active.waypoints[min(active.leg + 1, active.waypoints.count - 1)]
                pointOfView = PointOfView(eye: SIMD3(figure.x, ground(figure.x, figure.z) + height, figure.z), target: SIMD3(goal.x, ground(goal.x, goal.y) + height - 160, goal.y))
            }
            return active.leg + 1 < active.waypoints.count

        case .shoot(let attacker, let target, let hit, let killed, let melee):
            guard var shooter = figures[attacker], let actor = actors[shooter.modelName] else { return false }
            // First turn to the target; then the fight animation, whose BREAK frame is the hit; then wait for a
            // killed target to finish falling.
            if active.fightStarted == nil {
                let aim = Self.heading(from: shooter, to: figures[target])
                shooter.yaw = Self.turn(shooter.yaw, toward: aim, by: Self.turnRate * dt)
                if abs(Self.difference(shooter.yaw, aim)) < 0.01 {
                    active.fightStarted = now
                    if let animation = (melee ? actor.striking : nil) ?? actor.fighting {
                        shooter.clip = Clip(animation: animation, started: now, loops: false)
                        active.fightLength = Double(animation.duration) / Self.framesPerSecond
                        active.hitAt = min(active.fightLength, Double(animation.frame(ofEvent: "BREAK") ?? animation.duration * 0.5) / Self.framesPerSecond)
                    }
                }
                figures[attacker] = shooter
                return true
            }
            let elapsed = now - active.fightStarted!
            if !active.fired, elapsed >= active.hitAt {
                active.fired = true
                if hit, let victim = figures[target] { spawnEffects(at: victim, killed: killed, now: now) }
                if killed, figures[target] != nil { active.fallStarted = now }
            }
            if elapsed >= active.fightLength, shooter.clip != nil {
                shooter.clip = nil
                figures[attacker] = shooter
            }
            if let started = active.fallStarted {
                figures[target]?.fall = Float(min(1, (now - started) / Self.fallTime))
                return now - started < Self.fallTime || elapsed < active.fightLength
            }
            return elapsed < active.fightLength || !active.fired
        }
    }

    private func finish(_ active: Active) {
        switch active.step {
        case .alert:
            cinematic = nil
        case .walk(let unit, _):
            figures[unit]?.clip = nil
            pointOfView = nil
        case .shoot(let attacker, let target, _, let killed, _):
            figures[attacker]?.clip = nil
            if killed { figures[target] = nil }
        }
    }

    // MARK: Effects

    /// What the executable calls `Blob_CreateHittingBlobs` and `Blob_CreateUnitSplatter`, as far as they are readable: the hit is an exploding card (`A_HIT2.3DI`, a flat polygon
    /// that always faces the camera), the death of a unit throws blood cards (`A_BLUT1`-`6`) and gibs (`A_SPLAT1`-`5`, small solids) from where it stood in all directions on arcs
    /// until they reach the floor. The speeds, counts and times are guesses to match what screenshots and the user describe.
    public struct Effect {
        public enum Kind { case hit, death }
        var kind: Kind
        var born: Double
        var x: Float, z: Float
        var seed: UInt32
        var life: Double { kind == .hit ? 0.45 : 1.5 }
    }

    public private(set) var effects: [Effect] = []
    /// The yaw of the camera, so the cards face it.
    public var viewYaw: Float = 0
    private var effectModels: [String: Prototype] = [:]
    private var spawned: UInt32 = 0

    private func spawnEffects(at victim: Figure, killed: Bool, now: Double) {
        spawned &+= 1
        effects.append(Effect(kind: .hit, born: now, x: victim.x, z: victim.z, seed: spawned &* 2654435761))
        if killed { effects.append(Effect(kind: .death, born: now, x: victim.x, z: victim.z, seed: spawned &* 40503 &+ 12345)) }
    }

    /// Starts the effects of a hit (and a kill) on a cell at `now`, without a shot (for headless pictures).
    public func spawnEffects(atCell cell: GridPoint, killed: Bool, now: Double) {
        spawnEffects(at: Figure(modelName: "", banner: false, x: Float(cell.x) * Battlefield.cellSize, z: Float(cell.y) * Battlefield.cellSize, yaw: 0), killed: killed, now: now)
    }

    private func model(_ name: String) -> Prototype? {
        if let cached = effectModels[name] { return cached }
        guard let prototype = try? objects.prototype(named: name) else { return nil }
        effectModels[name] = prototype
        return prototype
    }

    private static func random(_ seed: UInt32, _ k: Int, _ salt: Int) -> Float {
        var h = seed &+ UInt32(truncatingIfNeeded: k &* 7919 &+ salt &* 104729)
        h = (h ^ (h >> 16)) &* 0x45d9f3b
        h = (h ^ (h >> 16)) &* 0x45d9f3b
        h ^= h >> 16
        return Float(h & 0xffff) / 65535
    }

    private func appendEffects(to mesh: inout RenderMesh, now: Double) {
        let right = SIMD3<Float>(cos(viewYaw), 0, sin(viewYaw)), up = SIMD3<Float>(0, 1, 0)
        // The cards' own pictures are the animation frames of the real effect, which are not drawn here: they take a flat colour instead.
        func tint(from start: Int, _ color: SIMD3<Float>) {
            for i in start..<mesh.vertices.count { mesh.vertices[i].color = color; mesh.vertices[i].texture = -1; mesh.vertices[i].normal = SIMD3(0, 1, 0) }
        }
        func card(_ name: String, at centre: SIMD3<Float>, scale: Float, color: SIMD3<Float>) {
            guard let prototype = model(name), scale > 0.02 else { return }
            let start = mesh.vertices.count
            mesh.append(prototype) { v in centre + right * (Float(v.x) * scale) + up * (Float(v.z) * scale) }
            tint(from: start, color)
        }
        func chunk(_ name: String, at centre: SIMD3<Float>, turn: Float, scale: Float, color: SIMD3<Float>) {
            guard let prototype = model(name) else { return }
            let (c, s) = (cos(turn), sin(turn))
            let start = mesh.vertices.count
            mesh.append(prototype) { v in
                let (x, y) = (Float(v.x) * scale, Float(v.y) * scale)
                return centre + SIMD3(x * c - y * s, Float(v.z) * scale, x * s + y * c)
            }
            tint(from: start, color)
        }
        for effect in effects {
            let t = Float(now - effect.born)
            guard t >= 0, Double(t) <= effect.life else { continue }
            let floor = ground(effect.x, effect.z)
            switch effect.kind {
            case .hit:
                let u = t / Float(effect.life)
                // The flash grows fast and dies down; two cards turned half a card against each other make it a burst.
                let size = 0.3 + 1.6 * sin(.pi * min(u, 1)) + 0.4 * u
                let centre = SIMD3(effect.x, floor + 1100, effect.z)
                card("A_HIT2.3DI", at: centre, scale: size, color: SIMD3(1.0, 0.55 + 0.4 * (1 - u), 0.1))
                card("A_HIT2.3DI", at: centre + up * 80, scale: size * 0.55, color: SIMD3(1.0, 1.0, 0.7))
            case .death:
                let u = t / Float(effect.life)
                if t < 0.55 {
                    let burst = Int(t * 12) % 3 + 4
                    card("A_BLUT\(burst).3DI", at: SIMD3(effect.x, floor + 1000 + 600 * t, effect.z), scale: 0.6 + 2.0 * t, color: SIMD3(0.8, 0.05, 0.08))
                }
                let pieces = 20, gravity: Float = 16000
                for k in 0..<pieces {
                    let angle = (Float(k) + Self.random(effect.seed, k, 1) * 0.8) / Float(pieces) * 2 * .pi
                    let horizontal = 1800 + Self.random(effect.seed, k, 2) * 3600
                    let vertical = 4500 + Self.random(effect.seed, k, 3) * 5500
                    let x = effect.x + cos(angle) * horizontal * t, z = effect.z + sin(angle) * horizontal * t
                    let y = floor + 1100 + vertical * t - 0.5 * gravity * t * t
                    guard y > ground(x, z) + 40 else { continue }
                    let position = SIMD3(x, y, z)
                    if k % 3 == 0 {
                        chunk("A_SPLAT\(k / 3 % 5 + 1).3DI", at: position, turn: t * (4 + Self.random(effect.seed, k, 4) * 8), scale: 2.2, color: SIMD3(0.65, 0.08, 0.1))
                    } else {
                        card("A_BLUT\(k % 3 + 1).3DI", at: position, scale: 1.4 + Self.random(effect.seed, k, 5) * 1.0 - 0.5 * u, color: SIMD3(0.75, 0.03, 0.06))
                    }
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

    static func turn(_ yaw: Float, toward target: Float, by amount: Float) -> Float {
        let d = difference(yaw, target)
        return abs(d) <= amount ? target : yaw + (d > 0 ? amount : -amount)
    }

    // MARK: Drawing

    /// Every figure posed at `now`: playing clips, otherwise standing.
    /// The height of the floor at renderer (x, z), for maps whose floors are not all level (`Battlefield.groundHeights`).
    public var ground: (Float, Float) -> Float = { _, _ in 0 }

    public func mesh(now: Double) -> RenderMesh {
        var mesh = RenderMesh()
        for figure in figures.values {
            guard let actor = actors[figure.modelName] else { continue }
            var animation = actor.standing
            var frame: Float = 0
            if let clip = figure.clip {
                animation = clip.animation
                frame = Float((now - clip.started) * Self.framesPerSecond)
                if clip.animation.duration > 0 {
                    frame = clip.loops ? frame.truncatingRemainder(dividingBy: clip.animation.duration) : min(frame, clip.animation.duration)
                }
            }
            let placement = CharacterModel.placement(x: figure.x, z: figure.z, yaw: figure.yaw, fall: figure.fall, height: ground(figure.x, figure.z))
            mesh.append(actor.model.mesh(objects: objects, animation: animation, frame: frame, placement: placement,
                                         showsBanner: figure.banner, inPlace: true))
        }
        appendEffects(to: &mesh, now: now)
        return mesh
    }
}
