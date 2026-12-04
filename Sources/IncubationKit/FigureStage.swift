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
        case shoot(attacker: Int, target: Int, killed: Bool, melee: Bool)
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

    public var isBusy: Bool { active != nil || !queue.isEmpty }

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
    }

    // MARK: Queue

    public func enqueue(_ happenings: [GameState.Happening]) {
        for happening in happenings {
            switch happening {
            case .moved(let unit, let path): queue.append(.walk(unit: unit, path: path))
            case .shot(let attacker, let target, _, let killed, let melee): queue.append(.shoot(attacker: attacker, target: target, killed: killed, melee: melee))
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
                guard !queue.isEmpty else { return false }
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
        case .shoot(let attacker, _, _, _):
            guard figures[attacker] != nil else { return nil }
            return Active(step: step, started: now, last: now)
        }
    }

    /// Plays one step up to `now`; true while it is not over.
    private func step(_ active: inout Active, now: Double) -> Bool {
        let dt = Float(max(0, now - active.last))
        active.last = now
        switch active.step {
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
            return active.leg + 1 < active.waypoints.count

        case .shoot(let attacker, let target, let killed, let melee):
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
        case .walk(let unit, _):
            figures[unit]?.clip = nil
        case .shoot(let attacker, let target, let killed, _):
            figures[attacker]?.clip = nil
            if killed { figures[target] = nil }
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
        return mesh
    }
}
