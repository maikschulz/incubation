import Foundation
import simd

/// The executable's effect blobs (`aBlobs.cpp`): records of 88 bytes created by `0x420950` and moved one step per tick by the jump table at `0x420814` (type = the record's byte +0x44).
/// Only what the hit and kill effects use is here:
///
/// * **sprite blobs** (kind 2) are cells of the 8 x 8 sheet `anim` (32 pixels a cell; texture library of the world): the record's word +0x24 is the row (the effect), +0x26 the column (the
///   frame), and the size is a byte times 160 world units. Type 60 (blood) and 50 (flash) show frame `7 - life` for a life of 8 ticks; type 60 also moves by its velocity and loses a third of
///   it every tick, type 50 stands still.
/// * **model blobs** (kind 0) are 3D models (`A_SPLAT5.3DI`, `A_BLUT4.3DI`) thrown with gravity: type 18 (spinning, gravity 100 a tick), type 17 (gravity 50), type 43 (gravity 640 for the
///   first 5 ticks of 15, then 32; a new random sideways push at 10 ticks left).
///
/// A blob first waits `delay` ticks, then it is gone when its life is used up or its height is below 0.
public struct BlobSystem {
    public struct Blob: Equatable {
        public enum Kind: Equatable { case sprite, model(String) }
        public var kind: Kind
        public var type: Int
        public var position: SIMD3<Float>      // x, height, z in world units
        public var velocity: SIMD3<Float>      // per tick
        public var row = 0
        public var frame = 0
        public var size: Float = 0             // sprites: world units across
        public var life: Int
        public var delay = 0
        public var spin: Float = 0             // model blobs: angle in radians
        public var pivot = SIMD3<Float>.zero   // type 37: the point it circles
        public var tumble = SIMD3<Float>.zero     // the three turn words, radians (grenades, debris, the lasers' models)
        /// The record slot the executable would give it (the lowest free of the 450, taken when the first tick finds it); only a parachute's turning direction reads it (`0x41e725`).
        public var slot = -1
        /// Whether a battle's sequence waits for it: the loops that end a shot or a blast (`0x40e2f2`) go on while `[0x4fe640]` is not 0, the count the tick makes of the live records (`0x41e3fc`...`0x41e425`) whose kind (`+0x56`, the second argument of the creator `0x420950`) is 0 (a model) or 2 (a sprite). The kinds 1 and 3 are only the main map's background (the `7_fire` puff, `0x42a660`; the lights and panels `0x42a50e`...`0x42a790`), which never end.
        public var counts = true
    }

    /// A tick of the blob engine in seconds: one per frame of the battle's frame function, 20 a second (`0x47f2e0 (10, 20)` in `0x40b6f0`).
    public static let tick = 1.0 / 20

    /// A background-blob creator (`CreateBGB`, the records at `0x4fe408`, 28 bytes each; created by `0x41df10`, which stores the position times 16, the *live* count in both the counter (+0x418) and its reload (+0x419),
    /// and the *random* range (+0x41a)). Each tick (`0x41e1a0`, run for all twenty creators before the blobs move, `0x41e3d0`): a counter at 0 (or 0xff) is first re-armed: with a random range the creator rolls
    /// `(int) rand(0, range)` and only a 0 (one chance in `range`) lights it, any other number makes this tick do nothing; the counter then counts down (0xff stays) and the creator does its work, so it works for
    /// `live` ticks, rests until the roll succeeds, and works again. The `7_fire` creator's work (`Blob_CreateMainMapFire`, `0x42a660`) is one flame puff a tick.
    public struct Creator: Equatable {
        public var position: SIMD3<Float>   // x, height, ground y in world units
        public var live: Int
        public var random: Int
        public var counter: Int
    }

    /// The number of effect records the executable has (`0x420950` takes a free one of 450 and gives up when none is left).
    public static let recordLimit = 450
    /// Every model a blob can be (all the `.model(...)` names below): their pictures must be in the shared texture array, or the piece is drawn as a plain grey one (the aliens' body pieces `A_50A`...`A_56C`, the cases, the debris, the sparks were missing).
    public static let modelNames: [String] = ["A_50A.3DI", "A_50B.3DI", "A_50C.3DI", "A_51A.3DI", "A_51B.3DI", "A_51C.3DI", "A_56A.3DI", "A_56B.3DI", "A_56C.3DI", "A_ARROW.3DI", "A_BLASER.3DI", "A_BLIZ01.3DI", "A_BLIZ02.3DI", "A_BLIZ03.3DI", "A_BLUT1.3DI", "A_BLUT2.3DI", "A_BLUT3.3DI", "A_BLUT4.3DI", "A_CASE.3DI", "A_CROSS.3DI", "A_CROSS1.3DI", "A_CROSS2.3DI", "A_CROSS3.3DI", "A_DEBRIS.3DI", "A_EXPL03.3DI", "A_EXPL04.3DI", "A_EXPL05.3DI", "A_FUNKE.3DI", "A_HIT1.3DI", "A_LASER.3DI", "A_LASERG.3DI", "A_PARAB1.3DI", "L069EE00.3DI", "A_LINE2.3DI", "A_LINE5.3DI", "A_LINE6.3DI", "A_MINE1.3DI", "A_MINE2.3DI", "A_PLSMA1.3DI", "A_SKULL.3DI", "A_SPARK.3DI", "A_SPLAT5.3DI"]
    public private(set) var blobs: [Blob] = []
    public private(set) var creators: [Creator] = []
    /// The length of a tick in seconds: the battle's 20 a second, or the main map's 25 (`0x454596` limits the menu's frame to 25 a second).
    public var tickLength = BlobSystem.tick
    private var seed: UInt64
    private var elapsed: Double?
    public init(seed: UInt64 = 1) { self.seed = seed | 1 }
    public var isEmpty: Bool { blobs.isEmpty && creators.isEmpty }
    /// Some effect that a battle's sequence waits for is alive (`Blob.counts`; `0x42b4a0` returns the executable's count).
    public var isRunning: Bool { blobs.contains { $0.counts } }

    /// `CreateBGB (n, 7_fire, x, y, z, live, random, gamma)`: the script's numbers are 16 units to a world unit shift (`0x41df54`, x, y and z shifted left by 4); the fire burns at once, for `live` ticks.
    public mutating func addFire(x: Float, y: Float, z: Float, live: Int, random: Int) {
        creators.append(Creator(position: SIMD3(x * 16, z * 16, y * 16), live: live, random: random, counter: live))
    }

    // MARK: Random

    private mutating func next() -> UInt64 {
        seed &+= 0x9E3779B97F4A7C15
        var z = seed
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    /// The engine's `rand (a, b)`: `a + r x b`, truncated towards zero (`EngineRandom`): the second number is a width.
    private mutating func random(_ a: Int, _ b: Int) -> Float {
        let r = Double(next() >> 11) / 9_007_199_254_740_992
        return Float(Int(Double(a) + r * Double(b)))
    }

    // MARK: Effects

    /// `Blob_CreateBloodFlood` (`0x420d80`; its level switch `0x420fe2` picks one of three creator calls): the spray of a unit, **sprites** (row 5, type 60, life 8, size 5-10 x 160) at the low gore levels and for the soldiers at
    /// level 2, **cards** (`A_BLUT4.3DI`, a model blob of type 17, life 8) at level 3 and for the aliens at level 2. Mode 0 (a hit) gives 12 of them within 800 of the unit, mode 1 (a kill) 15 on the spot, mode 2 (a large unit's
    /// kill) 35 within 4800.
    /// * **Where:** x and depth are the victim's cell centre and the random spread; the height is **the cell's floor plus half the unit's body height (`0x47ad70` halved, `ebp`) plus `rand(0, top)`**, `top` being 160, 2400 and 6400 for
    ///   the modes (the local `[esp+0x54]` of `0x420f70`...`0x420fc3`).
    /// * **How they fly:** sprites sideways `rand(-200, 400)` and up `rand(100, 20 / 400 / 400)`, cards sideways `rand(0, 50)` and the same upward speed.
    /// * **A hit (mode 0) with a shooter is aimed** (`0x420eef`: only when the mode is 0, the direction from the victim to the shooter by `0x46d400`, the longer horizontal part 1): every piece starts **1,280 along it** (`0x4b1258`) and its
    ///   three speeds gain the direction times 16, 16 and 160 (`0x4b1248`, `0x4b1250`; the third is the height part). Kills are not aimed.
    public mutating func bloodFlood(x: Float, z: Float, floor: Float, height: Float, mode: Int, towardShooter shooter: SIMD3<Float>? = nil, cards: Bool = false) {
        let (count, rise, spread, top): (Int, Int, Int, Int) = switch mode { case 0: (12, 20, 800, 160); case 1: (15, 400, 0, 2400); default: (35, 400, 4800, 6400) }
        // The direction as `0x46d400` gives it: the longer horizontal part is 1, the height part is the difference over the horizontal distance (the floors differ; the half body heights cancel).
        var aim = SIMD3<Float>.zero
        if mode == 0, let shooter {
            let (dx, dz) = (shooter.x - x, shooter.z - z)
            let longest = max(abs(dx), abs(dz), 1), distance = max((dx * dx + dz * dz).squareRoot(), 1)
            aim = SIMD3(dx / longest, (shooter.y - floor) / distance, dz / longest)
        }
        let shift = SIMD3(aim.x * 1280, 0, aim.z * 1280)
        let push = SIMD3((aim.x * 16).rounded(.towardZero), (aim.y * 160).rounded(.towardZero), (aim.z * 16).rounded(.towardZero))
        for _ in 0..<count {
            var px = x, pz = z
            if spread > 0 { px += random(-spread, 2 * spread); pz += random(-spread, 2 * spread) }
            let start = SIMD3(px, floor + height / 2 + random(0, top), pz) + shift
            if cards {
                blobs.append(Blob(kind: .model("A_BLUT4.3DI"), type: 17, position: start, velocity: SIMD3(random(0, 50), random(100, rise), random(0, 50)) + push, life: 8))
            } else {
                blobs.append(Blob(kind: .sprite, type: 60, position: start, velocity: SIMD3(random(-200, 400), random(100, rise), random(-200, 400)) + push, row: 5, size: random(5, 10) * 160, life: 8))
            }
        }
    }

    /// The card form of the blood spray (see `bloodFlood`).
    public mutating func bloodCards(x: Float, z: Float, floor: Float, height: Float, mode: Int, towardShooter shooter: SIMD3<Float>? = nil) {
        bloodFlood(x: x, z: z, floor: floor, height: height, mode: mode, towardShooter: shooter, cards: true)
    }

    /// The simple kill of the low gore levels (`0x4297f0`, called by `0x420b80` and `0x421c50` at level 1, and at level 2 for units that are not the computer's): one emitter (type 59, life 20, an unseen record that starts a random 5...20 ticks
    /// late) at the unit's cell, which rises 600 a tick and throws sprites of row 1 (type 60, life 8) every tick (`0x4200c7`).
    public mutating func fountain(x: Float, z: Float, floor: Float) {
        blobs.append(Blob(kind: .sprite, type: 59, position: SIMD3(x, floor, z), velocity: .zero, row: 1, size: 0, life: 20, delay: Int(random(5, 20))))
    }

    /// The impact of the Mine Thrower Enhanced (weapon 13, the impact switch's case `0x40d63a`: `0x429180(x, y, 150, 0)` then `0x429c30(x, y, 0)`).
    ///
    /// * **The rods** (`0x429180`): 150 pieces of `A_LINE6.3DI` (a glowing rod, type 72, life `rand(10, 15)`, a delay of `rand(0, 4)` ticks) leave the cell object's point. Each takes a direction towards a point `rand(-160, 320)` along both axes and 640
    ///   above the cell (`0x46d400`: the longer horizontal part 1, the height part over the horizontal distance) and the speeds `rand(480, 320)` along the two horizontal parts and `160` times the height part; the model lies along its flight.
    ///   Type 72's tick (`0x41f3ab`): it moves by its velocity and loses 144 of its rising speed.
    /// * **The clouds** (`0x429c30`): three sprites of row 0 and type 75 (life 10, 6, 5; rising 640, 480, 320 a tick; 30, 25, 20 x 160 across). Type 75 (`0x41e9f8`): moves, loses 32 of its rising speed, shows the next picture each tick; when its life
    ///   ends it **breaks into four** of two thirds its size (integer: `size - size / 3`; life `rand(3, 10)`, speeds `rand(-320, 640)` sideways and `rand(-160, 320)` more than its own rising speed) until the size is 2 or less; the pool of 450 records
    ///   (`0x420950` fails when it is full) limits it.
    public mutating func enhancedMineImpact(x: Float, z: Float, floor: Float) {
        for _ in 0..<150 {
            let target = SIMD3(x + random(-160, 320), floor + 640, z + random(-160, 320))
            let dx = target.x - x, dz = target.z - z
            let longest = max(abs(dx), abs(dz), 1), distance = max((dx * dx + dz * dz).squareRoot(), 1)
            let direction = SIMD3(dx / longest, (target.y - floor) / distance, dz / longest)
            let velocity = SIMD3((random(480, 320) * direction.x).rounded(.towardZero), (160 * direction.y).rounded(.towardZero), (random(480, 320) * direction.z).rounded(.towardZero))
            blobs.append(Blob(kind: .model("A_LINE6.3DI"), type: 72, position: SIMD3(x, floor, z), velocity: velocity, life: Int(random(10, 15)), delay: Int(random(0, 4))))
        }
        for (life, rise, size) in [(10, 640, 30), (6, 480, 25), (5, 320, 20)] as [(Int, Int, Int)] {
            blobs.append(Blob(kind: .sprite, type: 75, position: SIMD3(x, floor, z), velocity: SIMD3(0, Float(rise), 0), row: 0, size: Float(size) * 160, life: life))
        }
    }

    /// `Blob_CreateFlyingDebris` (`0x421360`, which takes the shooter and the target and a mode): flashes (row 1, type 50, size 10 x 160) that stand still where they are made, each one tick later than the one before
    /// (mode 0: 4 of them, mode 1: 15, mode 2: 35 within 4800 of the unit, up to height 6400).
    public mutating func flyingDebris(x: Float, z: Float, floor: Float, mode: Int) {
        let (count, top, spread): (Int, Int, Int) = switch mode { case 0: (4, 160, 0); case 1: (15, 2400, 0); default: (35, 6400, 4800) }
        for index in 0..<count {
            var px = x, pz = z
            if spread > 0 { px += random(-spread, 2 * spread); pz += random(-spread, 2 * spread) }
            blobs.append(Blob(kind: .sprite, type: 50, position: SIMD3(px, floor + random(0, top), pz), velocity: .zero, row: 1, size: 10 * 160, life: 8, delay: index))
        }
    }

    /// The aimed form of `Blob_CreateFlyingDebris` (`0x421360`, called for a bullet that hits a *large* unit and leaves it alive, `0x40e052`): the direction from the target to the shooter is taken as `0x46d400` gives it (the longer horizontal
    /// part 1, the other the ratio) and the four flashes (row 1, type 50, size 10 x 160, standing still, a tick apart) appear **1,280 along it** from the target, at half its height: in front of the unit, on the shooter's side.
    public mutating func aimedDebris(x: Float, z: Float, floor: Float, height: Float, toward shooter: SIMD2<Float>) {
        let (dx, dz) = (shooter.x - x, shooter.y - z)
        let longest = max(abs(dx), abs(dz), 1)
        let at = SIMD3(x + dx / longest * 1280, floor + height / 2, z + dz / longest * 1280)
        for index in 0..<4 {
            blobs.append(Blob(kind: .sprite, type: 50, position: at, velocity: .zero, row: 1, size: 10 * 160, life: 8, delay: index))
        }
    }

    /// The death of a small unit by a projectile (`0x420b80`): 15 times two pieces of `A_BLUT4.3DI` (type 17 and type 43, 15 ticks), two rounds to a tick (`0x420c96`: half the counter), each at a
    /// random height up to 2400 with sideways speeds 0...100. The rising speed is `rand (500, 500)`, one draw for both, and the second piece gets 1600 more of it (`0x420cf6`).
    public mutating func smallKill(x: Float, z: Float, floor: Float) {
        for index in 0..<15 {
            let rise = random(500, 500)
            for (type, extra) in [(17, Float(0)), (43, Float(1600))] {
                let across = random(0, 100), along = random(0, 100)
                blobs.append(Blob(kind: .model("A_BLUT4.3DI"), type: type, position: SIMD3(x, floor + random(0, 2400), z),
                                  velocity: SIMD3(across, rise + extra, along), life: 15, delay: index / 2))
            }
        }
    }

    /// `Blob_CreateUnitSplatter` (`0x421c50`) for the special unit types: two chunks of `A_SPLAT5.3DI` (type 18, 30 ticks) with all three speeds 500...1000.
    public mutating func splatter(x: Float, z: Float, floor: Float, height: Float) {
        for _ in 0..<2 {
            blobs.append(Blob(kind: .model("A_SPLAT5.3DI"), type: 18, position: SIMD3(x, floor + height / 2, z),
                              velocity: SIMD3(random(500, 1000), random(500, 1000), random(500, 1000)), life: 30))
        }
    }

    /// The pieces a unit's death throws (`0x4216d0`, called with the unit's cell by the kill dispatcher and by `0x421c50`; its position is the cell object's, its height `0x47ad70` of the unit's model, half of it taken here
    /// as `height / 2`). Three groups of model blobs of type 18 (a spinning chunk under gravity 100):
    /// * 12 times (5 with a low detail setting, `0x461e80`; the high one is taken) a chunk of `A_SPLAT1`...`A_SPLAT5` in turn, life 50, at a random height 0...3,200 above half the unit's, with the three speeds
    ///   `rand(-1000, 2000)` (sideways, sideways, and 500 more upward), and with it four pieces (`A_BLUT1`, `A_BLUT1`, `A_BLUT2`, `A_BLUT3`, life 30) that leave at the same speeds;
    /// * then 5 chunks of `A_SPLAT1`...`A_SPLAT5`, life 30, speeds `rand(-250, 500)` sideways and `rand(0, 500) + 500` upward.
    /// (The blobs' creator `0x420950` was read; the last argument, a random 0...3 for the chunks and the piece number for the pieces, is not drawn.)
    public mutating func unitDebris(x: Float, z: Float, floor: Float, height: Float) {
        for i in 0..<12 {
            let (vx, vz, vup) = (random(-1000, 2000), random(-1000, 2000), random(-1000, 2000) + 500)
            let y = floor + height / 2 + random(0, 3200)
            blobs.append(Blob(kind: .model("A_SPLAT\(i % 5 + 1).3DI"), type: 18, position: SIMD3(x, y, z), velocity: SIMD3(vx, vup, vz), life: 50))
            for name in ["A_BLUT1.3DI", "A_BLUT1.3DI", "A_BLUT2.3DI", "A_BLUT3.3DI"] {
                blobs.append(Blob(kind: .model(name), type: 18, position: SIMD3(x, y, z), velocity: SIMD3(vx, vup, vz), life: 30))
            }
        }
        for i in 0..<5 {
            let (vx, vz, vup) = (random(-250, 500), random(-250, 500), random(0, 500) + 500)
            blobs.append(Blob(kind: .model("A_SPLAT\(i + 1).3DI"), type: 18, position: SIMD3(x, floor + height / 2 + random(0, 3200), z), velocity: SIMD3(vx, vup, vz), life: 30))
        }
    }

    /// The big splat of `0x421c50` for the unit types 50, 51 and 56 (read at `0x421e77`...`0x42241a`), made six times in ten instead of `bloodFlood` mode 1 and `unitDebris`, at half the unit's height:
    /// two `A_SPLAT5` chunks of type 18 (life 30) with sideways speeds `rand(500, 1000)` and `rand(500, 1000) + 500` upward; two red flashes of row 7 (type 51, life 16, 25 and 30 x 160 across, the second 500 higher);
    /// then four times (the model of the type's `A`, `B`, `C`, `C`: `A_50A`...`A_56C`) a body piece of type 18 (life 50) at a random height up to 1,600 above that, with sideways speeds `rand(-600, 1200) / 2` and
    /// rising `rand(500, 700)`, and with it four pieces (`A_BLUT1`, `A_BLUT1`, `A_BLUT2`, `A_BLUT3`, life 30) at the same speeds.
    public mutating func rayTherSplat(x: Float, z: Float, floor: Float, height: Float, type: Int) {
        let half = floor + height / 2
        for _ in 0..<2 {
            let (vx, vz, vup) = (random(500, 1000), random(500, 1000), random(500, 1000) + 500)
            blobs.append(Blob(kind: .model("A_SPLAT5.3DI"), type: 18, position: SIMD3(x, half, z), velocity: SIMD3(vx, vup, vz), life: 30))
        }
        blobs.append(Blob(kind: .sprite, type: 51, position: SIMD3(x, half, z), velocity: .zero, row: 7, size: 25 * 160, life: 16))
        blobs.append(Blob(kind: .sprite, type: 51, position: SIMD3(x, half + 500, z), velocity: .zero, row: 7, size: 30 * 160, life: 16))
        let names: [String]
        switch type { case 50: names = ["A_50A.3DI", "A_50B.3DI", "A_50C.3DI", "A_50C.3DI"]
                      case 51: names = ["A_51A.3DI", "A_51B.3DI", "A_51C.3DI", "A_51C.3DI"]
                      default: names = ["A_56A.3DI", "A_56B.3DI", "A_56C.3DI", "A_56C.3DI"] }
        for name in names {
            let (vx, vz, vup) = (random(-600, 1200) / 2, random(-600, 1200) / 2, random(500, 700))
            let y = half + random(0, 1600)
            blobs.append(Blob(kind: .model(name), type: 18, position: SIMD3(x, y, z), velocity: SIMD3(vx, vup, vz), life: 50))
            for piece in ["A_BLUT1.3DI", "A_BLUT1.3DI", "A_BLUT2.3DI", "A_BLUT3.3DI"] {
                blobs.append(Blob(kind: .model(piece), type: 18, position: SIMD3(x, y, z), velocity: SIMD3(vx, vup, vz), life: 30))
            }
        }
    }

    /// The die of the splat: `rand(0, 10) <= 6` (`0x421dfb`, six in ten).
    public mutating func splatRoll() -> Bool { random(0, 10) <= 6 }

    /// What `0x429700` makes of a barrel that blows up (read): a blob of the barrel's own model, type 3, life 10, rising at 800 a tick (80 less each tick) and turning (the type-3 tick, `0x42004d`: +300 on its vertical angle a tick).
    public mutating func barrelFlight(model: String, x: Float, z: Float, floor: Float) {
        blobs.append(Blob(kind: .model(model), type: 3, position: SIMD3(x, floor, z), velocity: SIMD3(0, 800, 0), life: 10))
    }

    /// What `0x4298d0` makes of a case that is destroyed (read, emulated): ten pieces, alternately `A_BDEBI1.3DI` and `A_BDEBI0.3DI` (type 5, life 100, the tick of `Explosion2`: -90 rising), from the cell's floor, sideways speeds `rand(-500, 1000)` both ways,
    /// rising `rand(500, 500)`, turning from a random angle (the angles are not drawn).
    public mutating func caseDebris(x: Float, z: Float, floor: Float) {
        for index in 0..<10 {
            var piece = Blob(kind: .model(index % 2 == 0 ? "A_BDEBI1.3DI" : "A_BDEBI0.3DI"), type: 5, position: SIMD3(x, floor, z),
                             velocity: SIMD3(random(-500, 1000), random(500, 500), random(-500, 1000)), life: 100)
            piece.tumble = SIMD3(random(0, 4096), random(0, 4096), random(0, 4096)) * 2 * .pi / 4096
            blobs.append(piece)
        }
    }

    /// The Bea'Coo's death (`0x423ad0`, special 16, called by the kill dispatcher `0x40dcd4` instead of any blood; read, emulated): ten orange puffs (row 0, type 10, life 20, size 20 x 160) within `rand(-800, 1600)` of the cell's centre on all three axes
    /// (the height from the floor), sideways speeds `rand(-48, 96)`, rising `rand(320, 160)`, `rand(0, 3)` ticks late.
    public mutating func beaCooDeath(x: Float, z: Float, floor: Float) {
        for _ in 0..<10 {
            let position = SIMD3(x + random(-800, 1600), floor + random(-800, 1600), z + random(-800, 1600))
            let velocity = SIMD3(random(-48, 96), random(320, 160), random(-48, 96))
            blobs.append(Blob(kind: .sprite, type: 10, position: position, velocity: velocity, row: 0, size: 20 * 160, life: 20, delay: Int(random(0, 3))))
        }
    }

    /// `Blob_CreateTracerBullet` (`0x4247c0`; every number below was read except where marked): `count` bullets, the i-th `i * spacing` ticks late (the rifles' call has spacing 1), each a model `A_LINE5.3DI`
    /// (a rod 1600 long, type 15) that leaves at **2240 world units a tick**: the direction comes from `0x46d400`, which divides the horizontal parts by the larger of them (so the longer axis is 1 and the
    /// other the ratio) and gives the height part as the height difference over the horizontal distance; each velocity part is `2240 * direction + rand`, the sideways ones from -160 to 320 and the vertical one from
    /// -80 to 160 (three `rand` calls). Its life is the larger horizontal difference / 2240 less one, at least one tick. On its last tick the rod makes a ring flash where it ends (`0x423720`, the type-15 tick at
    /// `0x420734`: row 1 of `anim`, size 5...15 x 160, 8 ticks). At the muzzle each bullet makes an orange puff (row 0, size 10, 8 ticks) a fifth of a velocity ahead, and a spent case `A_CASE.3DI` (type 11, life 20: moves by
    /// its velocity, falls 100 a tick, turns 10 units a tick) a third of a velocity behind, thrown sideways at 128 and up at 320 plus 0...160. Returns the ticks the first bullet takes to arrive.
    /// The side the cases fly to is read (emulated for four directions): sideways velocity `(direction.depth, -direction.x) * 128`, i.e. to the shooter's right, as `side` below. The line runs from the node "M" to the target's whole body height (`0x47ad30`) over its cell; a shot at an empty cell takes the shooter's height.
    @discardableResult
    public mutating func tracerBullets(from start: SIMD3<Float>, to end: SIMD3<Float>, count: Int, spacing: Int = 1) -> Int {
        let line = end - start
        let dominant = max(abs(line.x), abs(line.z))
        let direction = SIMD3(dominant > 0 ? line.x / dominant : 0, dominant > 0 ? line.y / dominant : 0, dominant > 0 ? line.z / dominant : 0)
        let steps = max(Int(dominant / 2240) - 1, 1)
        let side = SIMD3(direction.z, 0, -direction.x)
        for i in 0..<count {
            let velocity = direction * 2240 + SIMD3(random(-160, 320), random(-80, 160), random(-160, 320))
            blobs.append(Blob(kind: .model("A_LINE5.3DI"), type: 15, position: start, velocity: velocity, life: steps, delay: i * spacing))
            let eject = side * 128 + SIMD3(0, 320 + random(0, 160), 0)
            blobs.append(Blob(kind: .model("A_CASE.3DI"), type: 11, position: start - velocity / 3, velocity: eject, life: 20, delay: i * spacing))
            blobs.append(Blob(kind: .sprite, type: 50, position: start + velocity / 5, velocity: .zero, row: 0, size: 10 * 160, life: 8))
        }
        return steps
    }

    /// `Blob_CreateFlashCircle` (`0x423030`): crosses (`A_CROSS3`, `A_CROSS2`, `A_CROSS1`, `A_CROSS`, one pair each) ring a healed unit: eight in all, a pair on opposite sides at every 30 degrees from the first, 1600 from him
    /// (6400 for a large unit) with their foot at half his body height, facing away from him, type 37, life 40: each tick they turn about him by 102 angle units (4096 to the turn, so once round in the 40 ticks), clockwise seen from above (the user's observation of the skulls, which share the tick).
    /// The models are red pluses 1,800 wide and high: `A_CROSS` solid and leading, `A_CROSS1`...`A_CROSS3` see-through (added to the picture) and ever darker behind it.
    public mutating func healCircle(x: Float, z: Float, floor: Float, height: Float, large: Bool) {
        let radius: Float = large ? 6400 : 1600
        let centre = SIMD3(x, floor + height / 2, z)
        for (i, model) in ["A_CROSS3.3DI", "A_CROSS2.3DI", "A_CROSS1.3DI", "A_CROSS.3DI"].enumerated() {
            let angle = Float(i + 1) * 341 / 4096 * 2 * .pi
            let offset = SIMD3(sin(angle) * radius, 0, cos(angle) * radius)
            for sign: Float in [1, -1] {
                var cross = Blob(kind: .model(model), type: 37, position: centre + offset * sign, velocity: .zero, life: 40, pivot: centre)
                cross.spin = Self.outward(offset * sign)
                blobs.append(cross)
            }
        }
    }

    /// The way a model standing at `offset` from its centre faces so its y axis points away from the centre (what `0x403aa0` gives from the centre to the model); with the mapping of `appendBlobModels` the y axis goes to (-sin, cos).
    private static func outward(_ offset: SIMD3<Float>) -> Float { atan2(-offset.x, offset.z) }

    /// The poison skulls (`0x4232e0`, made by `0x40f8f0` when a soldier stands on a poison cell): four `A_SKULL.3DI` cards (a green skull on black, 1,920 wide and 2,400 high, from the picture
    /// `fx_4`) round the soldier, 1,600 from him (6,400 for a large unit), a quarter turn apart, with their foot at half his body height, facing away from him; type 37 (`0x41ef0e`), life 40: each tick they turn about him
    /// by 102 angle units (once round in the 40 ticks), clockwise seen from above (the user's observation).
    public mutating func skullCircle(x: Float, z: Float, floor: Float, height: Float, large: Bool) {
        let radius: Float = large ? 6400 : 1600
        let centre = SIMD3(x, floor + height / 2, z)
        for i in 0..<4 {
            let angle = Float(i) * .pi / 2
            let offset = SIMD3(sin(angle) * radius, 0, cos(angle) * radius)
            var skull = Blob(kind: .model("A_SKULL.3DI"), type: 37, position: centre + offset, velocity: .zero, life: 40, pivot: centre)
            skull.spin = Self.outward(offset)
            blobs.append(skull)
        }
    }

    /// The ring of arrows (`0x422d40`, made for the alerts of a weapon, a level gained and the script's `RotatingCamera`): four `A_ARROW.3DI` (a small red and yellow arrow of `fx_4` lying a little above the floor, its tip toward
    /// the soldier) 4,800 from his cell (9,600 for a large unit), a quarter turn apart, type 14 (`0x41ed5a`), life 15: see the tick. The tip is the model's +y end (the user saw the arrows point away from the soldier when it was taken to be the -y end), turned to face him.
    public mutating func arrowCircle(x: Float, z: Float, floor: Float, large: Bool) {
        let radius: Float = large ? 9600 : 4800
        let centre = SIMD3(x, floor, z)
        for i in 0..<4 {
            let angle = Float(i) * .pi / 2
            let offset = SIMD3(sin(angle) * radius, 0, cos(angle) * radius)
            var arrow = Blob(kind: .model("A_ARROW.3DI"), type: 14, position: centre + offset, velocity: .zero, life: 15, pivot: centre)
            arrow.spin = Self.outward(offset) + .pi   // the user: they pointed away from the soldier, so the model's tip is its +y end
            blobs.append(arrow)
        }
    }

    /// `Blob_CreateGrenade` (`0x425ca0`; the Mine Thrower, weapons 8 and 42): one `A_MINE1.3DI` (a small bar with a picture of the effect sheet) lobbed from the muzzle at the target's whole body height. The direction is
    /// `0x46d400`'s (the longer horizontal axis is 1, the height part is the height difference over the horizontal distance), the speed **800 a tick** (the double `0x4b12c8`), the life `distance / 800 - 2` ticks
    /// (the creator makes nothing when that is 0 or less), the rising speed the direction's height part times 800 **plus 40 times half the life**, so that gravity (40 a tick, in the type-6 tick `0x41f8b6`) brings it
    /// down on the aim; it starts one step on. Each tick it leaves a puff of grey smoke (row 4, size 10, 8 ticks), moves, turns by 100, 200 and 300 angle units about its three axes and falls 40 faster.
    /// Returns the life: the ticks the flight takes. The muzzle is the model's node "M" (`0x42c660`).
    @discardableResult
    public mutating func grenade(from start: SIMD3<Float>, to end: SIMD3<Float>, spidy: Bool = false) -> Int {
        let line = end - start
        let dominant = max(abs(line.x), abs(line.z))
        guard dominant > 0 else { return 0 }
        let direction = SIMD3(line.x / dominant, dominant > 0 ? line.y / dominant : 0, line.z / dominant)
        let steps = Int(dominant / 800) - 2
        guard steps > 0 else { return 0 }
        let velocity = SIMD3(direction.x * 800, direction.y * 800 + 40 * Float(steps / 2), direction.z * 800)
        let first = start + direction * 800
        blobs.append(Blob(kind: .model(spidy ? "A_MINE2.3DI" : "A_MINE1.3DI"), type: spidy ? 77 : 6, position: first, velocity: velocity, life: steps))
        return steps
    }

    /// `Blob_CreateDoubleFire` (`0x424d20`; the Double Fire, weapon 4; emulated): **five pairs** of rods and cases, a tick apart, at 2,400 a tick (the double `0x4b1278`; the life is the larger horizontal difference / 2,397). The two rods of a
    /// pair start 800 along the line, 200 to each side, and share their scatter (-200...400 along the ground on both axes, -100...200 up); each has a case 800 / 3 of the pair's speed behind the muzzle, thrown 80 to its side and up at 320 plus 0...160.
    /// The pair shares one puff a fifth of a velocity ahead (row 0, size 10), whose life is the pair's number: the first is gone at once.
    @discardableResult
    public mutating func doubleFire(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Int {
        let line = end - start
        let dominant = max(abs(line.x), abs(line.z))
        let direction = SIMD3(dominant > 0 ? line.x / dominant : 0, dominant > 0 ? line.y / dominant : 0, dominant > 0 ? line.z / dominant : 0)
        let steps = max(Int(dominant / 2397), 1)
        let side = SIMD3(direction.z, 0, -direction.x)
        for i in 0..<5 {
            let velocity = direction * 2400 + SIMD3(random(-200, 400), random(-100, 200), random(-200, 400))
            for sign: Float in [-1, 1] {
                blobs.append(Blob(kind: .model("A_LINE5.3DI"), type: 15, position: start + SIMD3(direction.x, 0, direction.z) * 640 + side * (200 * sign), velocity: velocity, life: steps, delay: i))
            }
            for sign: Float in [1, -1] {
                blobs.append(Blob(kind: .model("A_CASE.3DI"), type: 11, position: start - velocity / 3, velocity: side * (80 * sign) + SIMD3(0, 320 + random(0, 160), 0), life: 20, delay: i))
            }
            blobs.append(Blob(kind: .sprite, type: 50, position: start + velocity / 5, velocity: .zero, row: 0, size: 10 * 160, life: i, delay: 0))
        }
        return steps
    }

    // The four lasers, one creator each (the shot switch: 10 `0x426f90`, 45 `0x427410`, 47 `0x428200`, 14 `0x428570`; run in an emulator). `distance` is the longer sideways difference of the shooter's and the target's cells.

    /// The High Energy Laser (weapon 10, `0x426f90`): `LaserHit2` on the target at once, 800 over his body height (`0x42723b`), and `A_LASERG.3DI` rods (3,200 long, type 1, life 4, standing still) from the muzzle every 2,400 towards his body
    /// height: `q + 1` of them for `q = (distance - 3,200) / 2,400` above 0, none otherwise (`0x4272a0`...`0x4272bb`). Returns 1 (the beam is there at once).
    @discardableResult
    public mutating func laserBeam(from muzzle: SIMD3<Float>, to body: SIMD3<Float>, distance: Float) -> Int {
        laserHit2(x: body.x, z: body.z, height: body.y + 800)
        let (direction, _) = Self.direction(from: muzzle, to: body)
        let whole = Int((distance - 3200) / 2400)
        guard whole > 0 else { return 1 }
        for i in 0...whole {
            var rod = Blob(kind: .model("A_LASERG.3DI"), type: 1, position: muzzle + direction * (2400 * Float(i)), velocity: .zero, life: 4)
            rod.tumble = Self.flightWords(direction)
            blobs.append(rod)
        }
        return 1
    }

    /// The High Energy Laser's second mode, which paralyses (weapon 45, `0x427410`): `LaserHit2` at once at a point up to 600 off the target's body height on each axis (`rand(-600, 1200)` three times), and `A_BLASER.3DI` squares (1,200 across,
    /// type 38, life 5) every 2,400 from the shooter's body towards that point, the first one 2,400 out: `(distance - 3,200) / 2,400 + 1` of them. They drift 80 a tick along the line. Returns 1.
    @discardableResult
    public mutating func paralysisBeam(from shooter: SIMD3<Float>, to body: SIMD3<Float>, distance: Float) -> Int {
        let point = body + SIMD3(random(-600, 1200), random(-600, 1200), random(-600, 1200))
        laserHit2(x: point.x, z: point.z, height: point.y)
        let (direction, _) = Self.direction(from: shooter, to: point)
        let last = Int((distance - 3200) / 2400) + 1
        guard last >= 1 else { return 1 }
        for i in 1...last {
            var square = Blob(kind: .model("A_BLASER.3DI"), type: 38, position: shooter + direction * (2400 * Float(i)), velocity: (direction * 80).rounded(.towardZero), life: 5)
            square.tumble = Self.flightWords(direction)
            blobs.append(square)
        }
        return 1
    }

    /// The Enhanced Laser Gun (weapon 14, `0x428570`): a flash at the muzzle (`0x423720`: row 5, size 10, 8 ticks) and a bolt of seven sprites of row 5 (size 8), 480 apart from the muzzle, flying 3,200 a tick towards 800 over the target's
    /// floor for `distance / 3,200 - 1` ticks, at least 1 (six of type 63, the last of type 64; both only move). `distance` is from the muzzle here. The hit (`LaserHit2`) is the impact switch's, when the last piece's life runs out. Returns those ticks.
    @discardableResult
    public mutating func enhancedLaserBolt(from muzzle: SIMD3<Float>, to floor: SIMD3<Float>) -> Int {
        let (direction, distance) = Self.direction(from: muzzle, to: floor + SIMD3(0, 800, 0))
        let life = max(Int(distance / 3200) - 1, 1)
        blobs.append(Blob(kind: .sprite, type: 50, position: muzzle, velocity: .zero, row: 5, size: 10 * 160, life: 8))
        for i in 0..<7 {
            blobs.append(Blob(kind: .sprite, type: i < 6 ? 63 : 64, position: muzzle + direction * (480 * Float(i)), velocity: direction * 3200, row: 5, size: 8 * 160, life: life))
        }
        return life
    }

    /// The Enhanced Laser Gun's second mode (weapon 47, `0x428200`): a trail of sprites of row 5 (type 70, 20 ticks, a new size `rand(3, 10)` every tick), 320 apart from the muzzle towards 800 over the target's floor, `distance / 320 - 1`
    /// of them, the i-th `i / 5` ticks late, and one of type 71 at its end, which sets off `LaserHit2` 1,600 over itself **on every one of its 20 ticks** (`0x41f448`). Returns the ticks until that one starts (the shot waits for its first tick).
    @discardableResult
    public mutating func takeoverBeam(from muzzle: SIMD3<Float>, to floor: SIMD3<Float>) -> Int {
        let (direction, distance) = Self.direction(from: muzzle, to: floor + SIMD3(0, 800, 0))
        let count = max(Int(distance / 320) - 1, 0)
        let step = (direction * 320).rounded(.towardZero)
        for i in 0..<count {
            blobs.append(Blob(kind: .sprite, type: 70, position: muzzle + step * Float(i), velocity: .zero, row: 5, size: 8 * 160, life: 20, delay: i / 5))
        }
        blobs.append(Blob(kind: .sprite, type: 71, position: muzzle + step * Float(count), velocity: .zero, row: 5, size: 8 * 160, life: 20, delay: count / 5))
        return count / 5 + 1
    }

    /// The angle words of a model laid along a flight (`0x403aa0`): x the pitch (negative nose up), y the turn about the depth axis (0 here), z the heading. The engine turns by the heading first and then about the **fixed** x axis
    /// (`FigureStage.engineTurn`), so a climb shows on a shot along the depth axis and not on one along x.
    static func flightWords(_ direction: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(-atan2(direction.y, (direction.x * direction.x + direction.z * direction.z).squareRoot()), 0, atan2(direction.x, direction.z))
    }

    /// `Blob_CreateFlameStream` (`0x427c80`; the Flame Thrower, weapon 7 with 4 groups, 40 with 10; emulated): sprite blobs of type 49 that fly from the muzzle towards 800 over the target's floor at 1,600 a tick (the double `0x4b12b8`; the longer
    /// horizontal axis; the life is that difference / 1,600, at least 1), growing by a size step a tick (`0x41e7fc` adds 1 to the size byte), showing columns 1 to 4 of row 0 (orange puffs) as their life runs down. Each group is five sprites
    /// 1,600 / 6 apart, the k-th group k ticks late; all but the first start 960 along the line. The n-th sprite, counted from 2, has the size byte `(int) rand(0, 5) + n / 3`.
    /// The second mode (more than 5 groups) sweeps the stream: each group turns it about the vertical by -30, -20, -10, 0, 10, 20, 30, 40, 30, 20 of 4,096, one after the other.
    @discardableResult
    public mutating func flameStream(from start: SIMD3<Float>, to floor: SIMD3<Float>, count: Int) -> Int {
        var line = floor + SIMD3(0, 800, 0) - start
        let dominant = max(abs(line.x), abs(line.z))
        guard dominant > 0 else { return 1 }
        var direction = line / dominant
        let steps = max(Int(dominant / 1600), 1)
        var previous = direction, turn = -30, rising = true, number = 2
        for group in 0..<count {
            if count > 5 {
                let angle = Float(turn) * 2 * .pi / 4096
                let (sine, cosine) = (sin(angle), cos(angle))
                line = SIMD3(line.x * cosine + line.z * sine, line.y, line.z * cosine - line.x * sine)
                direction = line / max(abs(line.x), abs(line.z))   // the longer axis is 1 again (`0x46d400`)
                turn += rising ? 10 : -10
                if turn > 30 { rising = false } else if turn < -30 { rising = true }
            }
            let origin = group == 0 ? start : start + previous * 960
            for j in 0..<5 {
                let size = (Float(number / 3) + random(0, 5).rounded(.down)) * 160
                blobs.append(Blob(kind: .sprite, type: 49, position: origin + direction * (1600 / 6 * Float(j)), velocity: direction * 1600, row: 0, size: size, life: steps, delay: group))
                number += 1
            }
            previous = direction
        }
        return steps
    }

    /// `Blob_CreateFireExplosion` (`0x429a80`; the Mine Thrower's impact, a machine's death): for nine steps (counter 0, 2 ... 16) three puffs of row 0 (orange) in the first five steps and row 2 (dark red) after,
    /// type 50, 8 ticks, within -1600...3200 of the cell centre both ways, 960 higher with every step plus 0...1600, **size (5...15 + counter) x 160** (the last argument of the creator `0x420950` is the size byte +0x54, settled when `SporeExplosion` was read:
    /// it passes the same expression).
    public mutating func fireExplosion(x: Float, z: Float, floor: Float) {
        for step in 0..<9 {
            let counter = step * 2
            for _ in 0..<3 {
                let position = SIMD3(x + random(-1600, 3200), floor + Float(960 * step) + random(0, 1600), z + random(-1600, 3200))
                blobs.append(Blob(kind: .sprite, type: 50, position: position, velocity: .zero, row: step < 5 ? 0 : 2, size: (random(5, 15) + Float(counter)) * 160, life: 8))
            }
        }
    }

    /// `Explosion2` (`0x4295d0`, read): fifteen `A_DEBRIS.3DI` pieces (type 5, life 100) from the prop on the cell, with sideways speeds `rand(-300, 600)` twice and a rising speed `rand(600, 700)`, and each of the three angle words
    /// `rand(0, 0x1000)`; the tick (`0x4202c8`) moves them by their speed, takes 90 off the rising speed (gravity) and turns them 100 of 4096 a tick on all three axes.
    public mutating func explosion2(x: Float, z: Float, floor: Float) {
        for _ in 0..<15 {
            let velocity = SIMD3<Float>(random(-300, 600), random(600, 700), random(-300, 600))
            var piece = Blob(kind: .model("A_DEBRIS.3DI"), type: 5, position: SIMD3(x, floor, z), velocity: velocity, life: 100)
            piece.tumble = SIMD3(random(0, 4096), random(0, 4096), random(0, 4096)) * 2 * .pi / 4096
            blobs.append(piece)
        }
    }

    /// `SparkingPlug` (`0x42acf0`, read): thirty `A_FUNKE.3DI` sparks (type 20, life 30) from 2,400 above the prop, sideways speeds `rand(-10, 20)` x 16 twice and a rising speed `rand(5, 10)` x 32; the tick (`0x41fd7f`)
    /// moves them and takes 40 off the rising speed.
    public mutating func sparkingPlug(x: Float, z: Float, floor: Float) {
        for _ in 0..<30 {
            blobs.append(Blob(kind: .model("A_FUNKE.3DI"), type: 20, position: SIMD3(x, floor + 2400, z),
                              velocity: SIMD3((random(-10, 20)).rounded(.towardZero) * 16, (random(5, 10)).rounded(.towardZero) * 32, (random(-10, 20)).rounded(.towardZero) * 16), life: 30))
        }
    }

    /// The dirt `GroundUnit` throws up from its hole (`0x422610(x, y, z)`, read): twenty `A_DEBRIS.3DI` and then four `A_SPLAT1.3DI`, each a type-29 blob of 50 ticks at the hole cell's place, `height` up (the cell the alien lands on, 1,600 above its floor),
    /// sideways speeds `rand(-200, 300)` on both axes and a rising speed of 300 (the `rand(40, 140)` and `rand(0, 4)` that the loop also rolls are not used by the picture).
    public mutating func groundBurst(x: Float, z: Float, height: Float) {
        for index in 0..<24 {
            let vx = random(-200, 300), vz = random(-200, 300)
            _ = random(40, 100)
            blobs.append(Blob(kind: .model(index < 20 ? "A_DEBRIS.3DI" : "A_SPLAT1.3DI"), type: 29, position: SIMD3(x, height, z), velocity: SIMD3(vx, 300, vz), life: 50, delay: Int(random(0, 4))))
        }
    }

    /// What breaks from the roof over a `RoofUnit` (`0x422460(x, y, z)`, read): twenty `A_DEBRIS.3DI` and four `A_SPLAT1.3DI`, each a type-0 blob of 50 ticks at the cell, `height` up, sideways speeds `rand(-200, 300)` on both axes
    /// and a rising speed of `rand(40, -100)`, `rand(0, 4)` ticks late.
    public mutating func roofBurst(x: Float, z: Float, height: Float) {
        for index in 0..<24 {
            let vx = random(-200, 300).rounded(.towardZero), vz = random(-200, 300).rounded(.towardZero), rise = random(40, -100).rounded(.towardZero)
            blobs.append(Blob(kind: .model(index < 20 ? "A_DEBRIS.3DI" : "A_SPLAT1.3DI"), type: 0, position: SIMD3(x, height, z), velocity: SIMD3(vx, rise, vz), life: 50, delay: Int(random(0, 4))))
        }
    }

    /// What `CrushWall` throws up from each cell the wall covers (`0x4238c0`; numbers from `creator_emulator.py`): thirty sprite blobs of `anim` row 4 (grey smoke), type 10, life 20, size 30 x 160, `rand(0, 3)` ticks late, within
    /// -1,600...3,200 of the cell's place on all three axes, sideways speeds `rand(-48, 96)` and rising at `rand(320, 160)` (320...479); then five `A_DEBRIS.3DI` (type 5, life 100) from the cell, sideways `rand(-300, 600)`, rising `rand(100, 500)`,
    /// with random angle words.
    public mutating func wallBurst(x: Float, z: Float, floor: Float) {
        for _ in 0..<30 {
            let delay = Int(random(0, 3))
            let velocity = SIMD3<Float>(random(-48, 96), random(320, 160), random(-48, 96))
            let at = SIMD3<Float>(x + random(-1600, 3200), floor + random(-1600, 3200), z + random(-1600, 3200))
            blobs.append(Blob(kind: .sprite, type: 10, position: at, velocity: velocity, row: 4, size: 30 * 160, life: 20, delay: delay))
        }
        for _ in 0..<5 {
            let velocity = SIMD3<Float>(random(-300, 600), random(100, 500), random(-300, 600))
            var piece = Blob(kind: .model("A_DEBRIS.3DI"), type: 5, position: SIMD3(x, floor, z), velocity: velocity, life: 100)
            piece.tumble = SIMD3(random(0, 4096), random(0, 4096), random(0, 4096)) * 2 * .pi / 4096
            blobs.append(piece)
        }
    }

    /// `FireDeath` (`0x42b1d0(x, y)`, read; the kill of a flame weapon, kind 2 of the dispatcher, and the crush of a toppling statue): twenty puffs of `anim` row 4 (grey smoke), type 60, life 8, one every 20 units up the column from the unit's cell
    /// (the creator's height argument is the floor plus 20 times the number), sideways speeds `rand(-480, 960)` on both axes, rising `rand(160, 1600)`, starting `rand(5, 20)` ticks late and growing with the number (the last argument, the size byte, is the loop's count 0...19).
    public mutating func fireDeath(x: Float, z: Float, floor: Float) {
        for index in 0..<20 {
            let vx = random(-480, 960), vz = random(-480, 960), rise = random(160, 1600)
            blobs.append(Blob(kind: .sprite, type: 60, position: SIMD3(x, floor + Float(index) * 20, z), velocity: SIMD3(vx, rise, vz), row: 4, size: Float(index) * 160, life: 8, delay: Int(random(5, 20))))
        }
    }

    /// `LandingDust` (`0x4227c0`, read; the impact of weapons 42 and 46): twenty sprite blobs of `anim` row 4 (grey smoke), type 9, life 10, size 10, rising at 800 and flung out in a ring: the vector (3,200, 0) is turned 204 units of 4096
    /// (about 18 degrees) a puff, cumulatively, and a third of it is the sideways speed. The type-9 tick (`0x41e9b6`) moves it, takes 320 off the rising speed and shows frame 7 - life / 2.
    public mutating func landingDust(x: Float, z: Float, floor: Float) {
        let turn = -204 * 2 * Float.pi / 4096   // clockwise, as `0x4039a0` turns
        var angle: Float = 0
        for _ in 0..<20 {
            angle += turn
            blobs.append(Blob(kind: .sprite, type: 9, position: SIMD3(x, floor, z),
                              velocity: SIMD3(3200 * cos(angle) / 3, 800, 3200 * sin(angle) / 3), row: 4, size: 10 * 160, life: 10))
        }
    }

    /// The jet pack's trail (`0x423670`, read and run in `creator_emulator.py`; the flight `0x411460` makes it **every draw for a unit that is not the computer's**, owner byte +0x45 not 0xff, at the unit's x, y and 1,600 above the height
    /// the flight has reached): one fire puff (type 50, row 4, life 3, size 10, standing still) and four sprite blobs of `anim` row 4 (grey smoke), type 10, life 11, size 11, delays 0...3, each with its own roll: sideways `rand(-48, 96)`
    /// on both axes and **down** at `rand(0, 48) - 640` a tick (the type-10 tick moves it by its speed and shows frame 7 - life / 2 once the life is under 9).
    public mutating func jetTrail(x: Float, z: Float, height: Float) {
        let at = SIMD3(x, height, z)
        blobs.append(Blob(kind: .sprite, type: 50, position: at, velocity: .zero, row: 4, size: 10 * 160, life: 3))
        for index in 0..<4 {
            let down = random(0, 48) - 640
            let sideways = SIMD2(random(-48, 96), random(-48, 96))
            blobs.append(Blob(kind: .sprite, type: 10, position: at, velocity: SIMD3(sideways.x, down, sideways.y), row: 4, size: 11 * 160, life: 11, delay: index))
        }
    }

    /// The smoke a tube lets out as it opens (`0x423770`, read; `OpenTube` calls it at the tenth draw of the swing): for each of 15 numbers (the delay in ticks) **two** sprite blobs of `anim` row 4 (grey smoke), type 10, **life 20**,
    /// size 10 x 160 (1,600 across), 30 in all, each with its own roll (the routine rolls the three numbers, makes one, rolls them again, makes the second): sideways speeds `rand(-48, 96)` on both axes and rising at `rand(320, 160)` a tick;
    /// the type-10 tick (`0x41f08c`) moves it and shows frame 7 - life / 2 once the life is under 9. The user's screenshots of `_C_110` agree.
    public mutating func tubeSmoke(x: Float, z: Float, floor: Float) {
        for index in 0..<15 {
            for _ in 0..<2 {
                let sideways = SIMD2(random(-48, 96), random(-48, 96))
                blobs.append(Blob(kind: .sprite, type: 10, position: SIMD3(x, floor, z), velocity: SIMD3(sideways.x, random(320, 160), sideways.y), row: 4, size: 10 * 160, life: 20, delay: index))
            }
        }
    }

    /// The turned vectors of `ShockWave`'s three rings (30, 50 and 60 pieces), from the creator run in the emulator with the DLL's rotation (`tools/reverse/creator_emulator.py 0x422b80 5 5 <mode>`). As the fire wheel does, it starts with the
    /// vector (160, 0) and turns **the result of the last turn** by 4096 / count units with `0x4039a0`; the integer matrix and the cut after each turn leave the rings a little off a circle (157...171).
    static let shockWaveRings: [[(Float, Float)]] = [
        [(156, -34), (145, -66), (128, -95), (105, -120), (77, -140), (46, -153), (13, -160), (-21, -160), (-54, -153), (-85, -139), (-112, -119), (-135, -94), (-152, -64), (-162, -32),
         (-166, 2), (-162, 36), (-152, 68), (-135, 98), (-112, 123), (-85, 143), (-54, 157), (-21, 164), (13, 164), (46, 157), (77, 144), (105, 124), (128, 99), (145, 70), (156, 38), (160,
         4)],
        [(158, -20), (154, -40), (147, -59), (138, -77), (127, -94), (114, -110), (99, -124), (82, -136), (64, -146), (45, -153), (25, -158), (5, -160), (-15, -160), (-35, -157), (-55,
         -152), (-74, -144), (-92, -134), (-108, -122), (-123, -108), (-136, -92), (-147, -75), (-156, -57), (-162, -38), (-166, -18), (-167, 2), (-166, 22), (-162, 42), (-156, 61), (-148,
         79), (-138, 96), (-126, 112), (-112, 126), (-96, 138), (-79, 148), (-61, 156), (-42, 162), (-22, 165), (-2, 166), (18, 164), (38, 160), (57, 154), (75, 145), (92, 134), (107, 121),
         (121, 106), (133, 90), (143, 72), (150, 53), (155, 33), (157, 13)],
        [(159, -17), (156, -34), (151, -51), (144, -67), (136, -82), (126, -96), (115, -109), (103, -121), (89, -132), (74, -141), (58, -148), (42, -154), (25, -158), (8, -160), (-9, -160),
         (-26, -159), (-43, -156), (-60, -151), (-76, -144), (-91, -136), (-105, -126), (-118, -115), (-130, -103), (-140, -89), (-149, -74), (-156, -59), (-162, -43), (-166, -26), (-168,
         -9), (-168, 8), (-167, 25), (-164, 42), (-159, 58), (-153, 74), (-145, 89), (-135, 103), (-124, 116), (-112, 128), (-99, 138), (-85, 147), (-70, 155), (-54, 161), (-37, 165), (-20,
         167), (-3, 168), (14, 167), (31, 164), (47, 159), (63, 153), (78, 145), (92, 136), (105, 125), (117, 113), (128, 100), (137, 86), (145, 71), (151, 55), (155, 38), (158, 21), (159,
         4)]
    ]

    /// `ShockWave` (`0x422b80`, read; the ParaBomb's blast is mode 2): a ring of `A_EXPL05.3DI` pieces (a flat card 1,900 across), type 13, flung out from the cell: mode 0 makes 30 for 5 ticks at ten times the turned vector, mode 1 50 for 60 ticks at ten times, mode 2 **60 for 20
    /// ticks at six times**. A card's long axis points the way it flies (`0x403aa0` from the cell to the cell plus the vector), and the type-13 tick (`0x41f117`) moves a piece and takes a twentieth of its speed off every tick.
    public mutating func shockWave(x: Float, z: Float, floor: Float, mode: Int) {
        let which = min(max(mode, 0), 2)
        let (life, speed) = [(5, 10), (60, 10), (20, 6)][which]
        for (across, along) in Self.shockWaveRings[which] {
            var blob = Blob(kind: .model("A_EXPL05.3DI"), type: 13, position: SIMD3(x, floor, z), velocity: SIMD3(across, 0, along) * Float(speed), life: life)
            blob.spin = atan2(-across, along)
            blobs.append(blob)
        }
    }

    /// `0x429d40` (`PlayDestroyMineSequence`'s effect, read): three rounds, each one fire puff (type 50, life 8, the row 0, 2, 4 of the round: orange, dark red, grey) within -1,600...3,200 of the cell and eight grey puffs (row 4, type 10, life 12, size 10) within -800...1,600
    /// rising at 800; each round 960 higher than the last.
    public mutating func mineDefuse(x: Float, z: Float, floor: Float) {
        for round in 0..<3 {
            let lift = Float(round * 960)
            blobs.append(Blob(kind: .sprite, type: 50, position: SIMD3(x + random(-1600, 3200), floor + lift + random(0, 1600), z + random(-1600, 3200)), velocity: .zero, row: round * 2, size: random(5, 15) * 160, life: 8))
            for _ in 0..<8 {
                blobs.append(Blob(kind: .sprite, type: 10, position: SIMD3(x + random(-800, 1600), floor + lift + random(0, 800) + 320, z + random(-800, 1600)),
                                  velocity: SIMD3(0, 800, 0), row: 4, size: 10 * 160, life: 12))
            }
        }
    }

    /// `PlasmaExplosion2` (`0x42af10`, read; the Plasma Gun's impact on each unit hit): at the unit's body height one `A_PLSMA1.3DI` card (type 8, life 10) and two `A_BLIZ01.3DI` cards (type 8, life 20) with random turns. The type-8 tick (`0x4204f4`) shakes a card
    /// every tick: -100...200 along each axis and a new random turn about all three axes (one here), so the cards flicker.
    public mutating func plasmaExplosion2(x: Float, z: Float, height: Float) {
        blobs.append(Blob(kind: .model("A_PLSMA1.3DI"), type: 8, position: SIMD3(x, height, z), velocity: .zero, life: 10))
        for _ in 0..<2 {
            var card = Blob(kind: .model("A_BLIZ01.3DI"), type: 8, position: SIMD3(x, height, z), velocity: .zero, life: 20)
            card.spin = random(0, 4095) * 2 * .pi / 4096
            blobs.append(card)
        }
    }

    /// `LaserHit2` (`0x42a9d0`; the lasers' hit): a white star flare (row 5, type 51, life 16, size 40: 6,400) and fifty `A_SPARK.3DI` sparks (type 34, life `rand(4, 15)`) from the same point, flying to random points
    /// `rand(-12800, 25600)` away sideways in both directions and `rand(-3200, 9600)` up: the direction (the longer of the two sideways differences is 1, the climb the height over the distance, as `0x46d400` gives it) times 1,600 a tick. The type-51 tick
    /// (`0x41efd9`) only shows frame 7 - life / 2; the type-34 tick (`0x41f37c`) moves a spark and takes 1 off its rising speed.
    public mutating func laserHit2(x: Float, z: Float, height: Float) {
        blobs.append(Blob(kind: .sprite, type: 51, position: SIMD3(x, height, z), velocity: .zero, row: 5, size: 40 * 160, life: 16))
        sparkBurst(50, at: SIMD3(x, height, z))
    }

    /// The sparks a laser barrier's victim bursts into from its cell's floor (`0x42ab40(cell x, cell y, 0)`, run in an emulator): a hundred, made as `LaserHit2`'s are.
    public mutating func deathSparks(x: Float, z: Float, floor: Float) {
        sparkBurst(100, at: SIMD3(x, floor, z))
    }

    /// `count` sparks (`A_SPARK.3DI`, type 34, 1,600 a tick towards a random point, life `rand(4, 15)`).
    private mutating func sparkBurst(_ count: Int, at start: SIMD3<Float>) {
        for _ in 0..<count {
            let dx = random(-12800, 25600), dz = random(-12800, 25600), dy = random(-3200, 9600)
            let longest = max(abs(dx), abs(dz), 1)
            let direction = SIMD3(dx / longest, dy / longest, dz / longest)
            var spark = Blob(kind: .model("A_SPARK.3DI"), type: 34, position: start, velocity: direction * 1600, life: Int(random(4, 15)))
            spark.spin = atan2(dx, dz)
            blobs.append(spark)
        }
    }

    /// `FireWheel` (`0x4228f0`, read with the creator emulator; the impact of weapon 44 on a cell): thirty `anim` sprites (type 44, row 0, size 10, life 16; the delay is half the number, so two a tick) fly up from the
    /// cell's floor at `rand(400, 800)` with sideways speeds `rand(-100, 200)` in both directions, fall at 60 a tick and, when their life ends, burst into ten `A_FUNKE.3DI` sparks (`0x428ed0`: speeds -100...200 sideways
    /// and 100...300 up, life 10). Ten ticks in, a ring of thirty fire cards (`A_EXPL03.3DI`, every fourth `A_EXPL04.3DI`: a hexagon 4,100 wide with a picture of the effect sheet, type 36, life 15) spreads from the
    /// cell's centre, 3,200 up, at 640 a tick, sinking 160 a tick and leaving a small fire card (`0x42a480`: `A_EXPL04.3DI`, type 16, life 4, five ticks late, rising 100 a tick) at every step.
    public mutating func fireWheel(x: Float, z: Float, floor: Float) {
        for i in 0..<30 {
            blobs.append(Blob(kind: .sprite, type: 44, position: SIMD3(x, floor, z), velocity: SIMD3(random(-100, 200), random(400, 800), random(-100, 200)), row: 0, size: 10 * 160, life: 16, delay: i / 2))
        }
        for i in 0..<30 {
            let (vx, vz) = Self.fireWheelRing[i]
            blobs.append(Blob(kind: .model(i % 4 == 3 ? "A_EXPL04.3DI" : "A_EXPL03.3DI"), type: 36, position: SIMD3(x, floor + 3200, z), velocity: SIMD3(vx, 0, vz), life: 15, delay: 10))
        }
    }

    /// The ring's thirty velocities, from the creator run in the emulator with the DLL's rotation (`0x4228f0`, `tools/reverse/creator_emulator.py 0x4228f0 5 5`). The creator starts with the vector (160, 0) and turns **the result of the last
    /// turn** by 136 angle units each time with `0x4039a0` (the engine's integer matrix, clockwise seen from above), then multiplies by 4. The sine table and the cut after the shift leave the ring a little off a circle (637...667).
    static let fireWheelRing: [(Float, Float)] = [
        (624, -136), (580, -264), (512, -380), (420, -480), (308, -560), (184, -612), (52, -640), (-84, -640), (-216, -612), (-340, -556), (-448, -476), (-540, -376), (-608, -256), (-648, -128), (-664, 8),
        (-648, 144), (-608, 272), (-540, 392), (-448, 492), (-340, 572), (-216, 628), (-84, 656), (52, 656), (184, 628), (308, 576), (420, 496), (512, 396), (580, 280), (624, 152), (640, 16)]

    /// The direction `0x46d400` gives (the longer horizontal axis is 1, the height over it) from a point to another, and the number of the longer axis's units.
    private static func direction(from start: SIMD3<Float>, to end: SIMD3<Float>) -> (SIMD3<Float>, Float) {
        let line = end - start
        let dominant = max(abs(line.x), abs(line.z))
        return dominant > 0 ? (SIMD3(line.x / dominant, line.y / dominant, line.z / dominant), dominant) : (.zero, 0)
    }

    /// The distance in cells between two places, as the creators measure it (`0x44ae10`: Euclidean, truncated).
    private static func cellDistance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Int {
        let x = ((b.x - a.x) / 3200).rounded(), z = ((b.z - a.z) / 3200).rounded()
        return Int((x * x + z * z).squareRoot())
    }

    /// The end of a needle group's head (`0x420634`, then `0x428f70` with a count of twenty): twenty `A_SPARK.3DI` rods (type 72, life `rand(10, 15)`, `rand(0, 4)` ticks late) thrown towards a random point `rand(-12800, 25600)` off along both
    /// axes and `rand(12800, 12800)` above (the aim of each shaken by `rand(-160, 320)` along the ground and `rand(-160, 480)` in height), at `rand(480, 320)` along the two horizontal parts and `rand(160, 160)` times the height part.
    private mutating func needleSparks(at position: SIMD3<Float>, into spawned: inout [Blob]) {
        let target = SIMD3(random(-12800, 25600), random(12800, 12800), random(-12800, 25600))
        for _ in 0..<20 {
            let line = target + SIMD3(random(-160, 320), random(-160, 480), random(-160, 320))
            let longest = max(abs(line.x), abs(line.z), 1)
            let velocity = SIMD3((random(480, 320) * line.x / longest).rounded(.towardZero), (random(160, 160) * line.y / longest).rounded(.towardZero), (random(480, 320) * line.z / longest).rounded(.towardZero))
            spawned.append(Blob(kind: .model("A_SPARK.3DI"), type: 72, position: position, velocity: velocity, life: Int(random(10, 15)), delay: Int(random(0, 4))))
        }
    }

    /// The Light Plasma Gun's needles (`0x424250`, weapon 16, called with 3 groups and 2 ticks apart and the muzzle "M"; read with the creator emulator): each group is **nine `anim` sprites** (row 1, life 8) strung along the line
    /// of fire a step (a eighth of the velocity) apart from the muzzle, growing from size 2 to 10 towards the head (the head is type 73, the rest type 74: `0x4206d1` moves a sprite by its velocity), the whole group flying at
    /// 2,400 a tick along the direction plus `rand(-80, 160)` along the ground and `rand(-40, 80)` in height: a comet of rings. The head's end is a flash and twenty sparks (`needleSparks`, see `step`). Returns the ticks the first group needs.
    @discardableResult
    public mutating func needles(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Int {
        let (direction, dominant) = Self.direction(from: start, to: end)
        guard dominant > 0 else { return 0 }
        for group in 0..<3 {
            let velocity = direction * 2400 + SIMD3(random(-80, 160), random(-40, 80), random(-80, 160))
            for index in 0..<9 {
                blobs.append(Blob(kind: .sprite, type: index == 8 ? 73 : 74, position: start + velocity * (Float(index + 1) / 8), velocity: velocity, row: 1, size: Float(index + 2) * 160, life: 8, delay: group * 2))
            }
        }
        return max(Int(dominant / 2400), 1)
    }

    /// The Sting Thrower (`0x425400`, weapon 23; read with the creator emulator): five bursts of two `anim` sprites (row 3, green; type 32, life = distance / 1,600 - 1) at 1,600 a tick along the line, the bursts five ticks apart and
    /// the pair a tick apart; the type-32 tick (`0x41f52b`) moves a sprite and gives it a random column (1...10) and a random size (5...40) each tick: a flickering green stream.
    @discardableResult
    public mutating func stingStream(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Int {
        let (direction, dominant) = Self.direction(from: start, to: end)
        let life = Int(dominant / 1600) - 1
        guard life > 0 else { return 0 }
        for burst in 0..<5 {
            for pair in 0..<2 {
                blobs.append(Blob(kind: .sprite, type: 32, position: start + direction * 1600, velocity: direction * 1600, row: 3, size: 40 * 160, life: life, delay: burst * 5 + pair))
            }
        }
        return life + 21
    }

    /// The Spike Gun (`0x425810`, weapon 26; read with the creator emulator): from the shooter's body towards the target's body, a line of points 960 apart (the steps `(the larger horizontal difference - 3,200) / 960` and two more),
    /// six `anim` sprites of row 6 (size 5, type 46, life 8) at each, each with one `rand(-320, 640)` per axis that both shifts its place and is its speed; the delay is the point's number / 4, so the stream runs out four points a tick. The type-46
    /// tick (`0x41f66b`) moves a sprite by a quarter of its speed and shows frame `7 - life`.
    @discardableResult
    public mutating func spikeStream(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Int {
        let (direction, dominant) = Self.direction(from: start, to: end)
        let steps = Int((dominant - 3200) / 960) + 1
        guard steps >= 0 else { return 0 }
        for point in 0...steps {
            for _ in 0..<6 {
                let spread = SIMD3(random(-320, 640), random(-320, 640), random(-320, 640))
                blobs.append(Blob(kind: .sprite, type: 46, position: start + direction * (960 * Float(point)) + spread, velocity: spread, row: 6, size: 5 * 160, life: 8, delay: point / 4))
            }
        }
        return steps / 4 + 9
    }

    /// The Shock Weapon (`0x423d80`, weapon 29): five `anim` sprites (row 6, a column of `rand(0, 7)` each; type 69, life = distance / 1,600 - 1) five ticks apart at 1,600 a tick along the line, each with its own `rand(-80, 160)` along the ground and
    /// `rand(-40, 80)` in height on the speed; the type-69 tick (`0x42059a`) moves a sprite and gives it a random size (1...10); where it ends a flash (`0x423720`, row 6, size `rand(5, 15)`, life 8).
    @discardableResult
    public mutating func shockBolts(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Int {
        let (direction, dominant) = Self.direction(from: start, to: end)
        let life = Int(dominant / 1600) - 1
        guard life > 0 else { return 0 }
        for index in 0..<5 {
            let velocity = direction * 1600 + SIMD3(random(-80, 160), random(-40, 80), random(-80, 160))
            blobs.append(Blob(kind: .sprite, type: 69, position: start + velocity, velocity: velocity, row: 6, frame: Int(random(0, 7)), size: 5 * 160, life: life, delay: index * 5))
        }
        return life + 20
    }

    /// The Spore Cannon (`0x4268b0`, weapon 25): one `anim` sprite (row 3, size 15; type 22, life = distance / 800 - 2) lobbed like the grenade at 800 a tick with a rising speed of the direction's plus **80 x half the life**; the
    /// type-22 tick (`0x41f6ec`) moves it, takes 80 off the rising speed and steps its column 0...8; it leaves a trail by `0x428e30` (ten sprites of row 6, type 23, each tick: see `step`).
    @discardableResult
    public mutating func sporeShot(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Int {
        let (direction, dominant) = Self.direction(from: start, to: end)
        let life = Int(dominant / 800) - 2
        guard life > 0 else { return 0 }
        let velocity = SIMD3(direction.x * 800, direction.y * 800 + 80 * Float(life / 2), direction.z * 800)
        blobs.append(Blob(kind: .sprite, type: 22, position: start + direction * 800, velocity: velocity, row: 3, size: 15 * 160, life: life))
        return life
    }

    /// The Multi-target Destroyer's salvo (`0x426070`, weapons 11 and 44; read with `tools/reverse/creator_emulator.py`): six `A_LASER.3DI` rockets (a rod 3,200 long) leave the shooter's body one tick after
    /// each other, at 1,920 a tick towards a point in the air near the target (`variant` 0...5 picks one of six, from 12,800 away and 3,200...12,800 up; a target within 6 cells gets the point on the target's floor;
    /// `random` (weapon 44, type 27) takes -4,800...9,600 away in both directions and 0...16,000 up) and then turn home (the type-26 and type-27 tick): see `step`. Returns the ticks until the last rocket lands.
    @discardableResult
    public mutating func rockets(from shooter: SIMD3<Float>, to target: SIMD3<Float>, aim: SIMD3<Float>, variant: Int, random isRandom: Bool, near: Bool) -> Int {
        var offset = SIMD3<Float>.zero   // x, height, depth
        if isRandom { offset = SIMD3(random(-4800, 9600), random(0, 16000), random(-4800, 9600)) }
        else if !near {
            let table: [SIMD3<Float>] = [SIMD3(-12800, 6400, -9600), SIMD3(6400, 12800, 3200), SIMD3(-8000, 4800, -11200), SIMD3(6400, 8000, 4800), SIMD3(3200, 9600, 3200), SIMD3(-12800, 12800, -11200)]
            offset = table[variant % 6]
        }
        let line = target + offset - shooter
        let dominant = max(abs(line.x), abs(line.z), 1)
        let velocity = SIMD3(line.x / dominant, line.y / dominant, line.z / dominant) * 1920
        for index in 0..<6 {
            blobs.append(Blob(kind: .model("A_LASER.3DI"), type: isRandom ? 27 : 26, position: shooter + velocity, velocity: velocity, life: 100, delay: index, pivot: aim))
        }
        var probe = BlobSystem(seed: 1)
        probe.blobs = blobs.suffix(6).map { $0 }
        var ticks = 0
        while probe.blobs.contains(where: { $0.type == 26 || $0.type == 27 }) && ticks < 200 { probe.step(floor: 0); ticks += 1 }
        return ticks
    }

    /// `Blob_CreatePlasma` (`0x4264a0`, the Plasma Gun 9): two bolts of one model, `A_BLIZ02.3DI` or `A_BLIZ03.3DI` as `rand(0, 10)` falls above or below 5 (a card 1,280 wide and 3,200 long with a plasma streak of the effect sheet; type 61,
    /// life 100), the second a tick after the first, from the shooter's body at 1,920 a tick. They leave towards the target's floor, which from six cells on (the truncated distance, `0x44ae10`) is taken `rand(-3200, 3200)` off in x and
    /// `rand(-8000, 8000)` in depth (both ranges lie wholly on the negative side); the type-61 tick (`0x42030a`) is the rockets' homing (a sixth of the velocity lost, 240 gained towards the target unit, landing within 1,600), which turns them in.
    /// Returns the ticks until the last lands.
    @discardableResult
    public mutating func plasmaBolts(from shooter: SIMD3<Float>, to floor: SIMD3<Float>, aim: SIMD3<Float>, delay: Int = 0) -> Int {
        let off = SIMD3(random(-3200, 3200), 0, random(-8000, 8000))
        let line = floor + (Self.cellDistance(shooter, floor) >= 6 ? off : .zero) - shooter
        let dominant = max(abs(line.x), abs(line.z), 1)
        let velocity = SIMD3(line.x / dominant, line.y / dominant, line.z / dominant) * 1920
        let name = random(0, 10) >= 5 ? "A_BLIZ02.3DI" : "A_BLIZ03.3DI"
        for index in 0..<2 { blobs.append(Blob(kind: .model(name), type: 61, position: shooter, velocity: velocity, life: 100, delay: delay + index, pivot: aim)) }
        var probe = BlobSystem(seed: 1)
        probe.blobs = blobs.suffix(2).map { $0 }
        var ticks = 0
        while probe.blobs.contains(where: { $0.type == 61 }) && ticks < 200 { probe.step(floor: 0); ticks += 1 }
        return ticks
    }

    /// The Plasma Gun's second mode (`0x427810`, weapon 43; read with the creator emulator): three `A_PLSMA1.3DI` bolts (type 1, life `(the larger horizontal difference - 2,400) / 4,800`, delays 0, 5 and 10) set 2,400 from the shooter's
    /// body and flying along the line at 4,800 a tick, and `(difference / 2,400)` pairs of `A_BLIZ02.3DI` and `A_BLIZ03.3DI` cards (type 12, life 10) at 2,400, 4,800 ... along it. Bolts and cards are turned by the line's heading and pitch (`0x403aa0`) and a random second angle word (`rand(0, 4096)`, a roll about the depth axis).
    /// The type-1 tick (`0x41f5cb`) moves a bolt by its velocity; the type-12 tick (`0x41f0fb`) only adds another `rand(0, 4096)` to a card's second word.
    @discardableResult
    public mutating func plasmaStream(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Int {
        let (direction, dominant) = Self.direction(from: start, to: end)
        let life = max(Int((dominant - 2400) / 4800), 0)
        for index in 0..<3 {
            var bolt = Blob(kind: .model("A_PLSMA1.3DI"), type: 1, position: start + direction * 2400, velocity: direction * 4800, life: life, delay: index * 5)
            bolt.tumble = Self.flightWords(direction) + SIMD3(0, random(0, 4096) * 2 * .pi / 4096, 0)
            blobs.append(bolt)
        }
        let pairs = Int(dominant / 2400)
        for index in 1...max(pairs, 1) where index <= pairs {
            for name in ["A_BLIZ02.3DI", "A_BLIZ03.3DI"] {
                var card = Blob(kind: .model(name), type: 12, position: start + direction * (2400 * Float(index)), velocity: .zero, life: 10)
                card.tumble = Self.flightWords(direction) + SIMD3(0, random(0, 4096) * 2 * .pi / 4096, 0)
                blobs.append(card)
            }
        }
        return max(life, 10) + 10
    }

    /// The rockets' burst (`0x42a7a0`, called where one lands): a hundred `A_LINE2.3DI` rods (type 19, life 9) thrown from the spot towards random points (`rand(-12800, 25600)` both ways, `rand(-3200, 25600)` up;
    /// the direction as in `laserHit2`) at 1,600 a tick.
    private mutating func rocketBurst(at position: SIMD3<Float>, into spawned: inout [Blob]) {
        for _ in 0..<100 {
            let dx = random(-12800, 25600), dz = random(-12800, 25600), dy = random(-3200, 25600)
            let longest = max(abs(dx), abs(dz), 1)
            spawned.append(Blob(kind: .model("A_LINE2.3DI"), type: 19, position: position, velocity: SIMD3(dx / longest, dy / longest, dz / longest) * 1600, life: 9))
        }
    }

    /// `SporeExplosion` (`0x429f40`, read and run in the emulator; the impact switch `0x40d4fa`...`0x40d55e` calls it with **mode 1 for weapons 23 and 25 and mode 0 for 26**): the fire explosion in green: nine rounds (mode 0; three for mode 1) of three puffs of `anim` row 3, type 50, life 8, within -1,600...3,200 of the cell, 960 higher a round plus 0...1,600, size
    /// (5...15 + twice the round) x 160 (the creator's column argument, 0 or 4, is overwritten by the type-50 tick).
    public mutating func sporeExplosion(x: Float, z: Float, floor: Float, mode: Int = 0) {
        let rounds = mode == 0 ? 9 : 3
        for round in 0..<rounds {
            let counter = round * 2
            for _ in 0..<3 {
                let position = SIMD3(x + random(-1600, 3200), floor + Float(960 * round) + random(0, 1600), z + random(-1600, 3200))
                blobs.append(Blob(kind: .sprite, type: 50, position: position, velocity: .zero, row: 3, size: (random(5, 15) + Float(counter)) * 160, life: 8))
            }
        }
    }

    /// The impact of the Mine Thrower's shell and of a mine (`0x40e5d4`: weapons 8 and 37): a fire explosion, the sparking plug and `Explosion2`, all at once.
    public mutating func mineBurst(x: Float, z: Float, floor: Float) {
        fireExplosion(x: x, z: z, floor: floor)
        sparkingPlug(x: x, z: z, floor: floor)
        explosion2(x: x, z: z, floor: floor)
    }

    /// `0x423c20` (a glow's burst): fifty `A_EXPL03.3DI` / `A_EXPL04.3DI` pieces (the odd ones the first, `0x4c23d4`), type 31, life 5, from the cell object's position (`[prop + 0x10, 0x14, 0x18]`, the floor under the cell, not the glow's offset place), with sideways speeds `rand(-48, 96)` and a rising speed `rand(320, 1600)`, the model size `i / 6`;
    /// the tick (`0x41efa6`) moves them by their speed and **adds** 400 to the rising speed, so they speed up as they climb.
    public mutating func glowBurst(x: Float, z: Float, floor: Float) {
        for index in 0..<50 {
            blobs.append(Blob(kind: .model(index % 2 == 1 ? "A_EXPL03.3DI" : "A_EXPL04.3DI"), type: 31, position: SIMD3(x, floor, z),
                              velocity: SIMD3(random(-48, 96), random(320, 1600), random(-48, 96)), size: Float(index / 6), life: 5))
        }
    }

    /// `0x4294e0` (the Plasma Gun's second mode, after the shield is put up): forty `A_FUNKE.3DI` sparks (a model blob, type 24, life 60) from the cell, with a rising speed `rand(200, 300)` and sideways speeds `rand(-300, 600)`
    /// (the double rand `0x4638e0` takes the two either way round); the tick (`0x420260`) moves them by their speed and takes 50 off the rising speed, so they arc and fall.
    public mutating func plasmaSparks(x: Float, z: Float, height: Float) {
        for _ in 0..<40 {
            blobs.append(Blob(kind: .model("A_FUNKE.3DI"), type: 24, position: SIMD3(x, height, z),
                              velocity: SIMD3(random(-300, 600), random(200, 300), random(-300, 600)), life: 60))
        }
    }

    /// What a sliding platform lets out each draw (`0x4234c0(x, y, z)`, run in an emulator): four puffs (row 4, type 10, size 10 x 160, life 12) at its four corners (4,800 either way from its middle), 1,600 above its floor, drifting `rand(-48, 96)`
    /// sideways and rising `320 + rand(0, 48)` a tick.
    public mutating func platformDust(x: Float, z: Float, height: Float) {
        for (dx, dz) in [(-4800, -4800), (-4800, 4800), (4800, 4800), (4800, -4800)] as [(Float, Float)] {
            let rise = 320 + random(0, 48)
            let sideways = SIMD2(random(-48, 96), random(-48, 96))
            blobs.append(Blob(kind: .sprite, type: 10, position: SIMD3(x + dx, height, z + dz), velocity: SIMD3(sideways.x, rise, sideways.y), row: 4, size: 10 * 160, life: 12))
        }
    }

    /// What a pushed barrel lets out each draw (`0x42a6e0(x, depth, height)`, run in an emulator): one puff (row 4, type 10, size 10 x 160, life 20) drifting `rand(-48, 96)` sideways in both ways and rising `rand(320, 160)` a tick.
    public mutating func pushDust(x: Float, z: Float, height: Float) {
        let sideways = SIMD2(random(-48, 96), random(-48, 96))
        blobs.append(Blob(kind: .sprite, type: 10, position: SIMD3(x, height, z), velocity: SIMD3(sideways.x, random(320, 160), sideways.y), row: 4, size: 10 * 160, life: 20))
    }

    /// The laser barrier's beam (`0x428990(cell x, cell y, direction, count)`, called by `0x413560` once the cells it crosses are counted; run in an emulator): from the tower's floor less 2,400, three flares (row 5, type 51, size 10 x 160, life 16) stacked 800 apart
    /// half a cell along the beam, and for each of the `count` cells along it, a cell further from the tower each, three beam pieces (`A_LASERG.3DI`, type 1, life 9) stacked the same way. `step` is the cell step of the direction (`0x428bd4`: 0 +depth, 1 -x, 2 -depth, 3 +x).
    public mutating func barrierBeam(x: Float, z: Float, floor: Float, step: SIMD2<Int>, count: Int) {
        let along = SIMD3(Float(step.x), 0, Float(step.y))
        for k in 0..<3 {
            let height = floor - 2400 + 800 * Float(k)
            blobs.append(Blob(kind: .sprite, type: 51, position: SIMD3(x, height, z) + along * 1600, velocity: .zero, row: 5, size: 10 * 160, life: 16))
        }
        guard count > 0 else { return }
        for cell in 1...count {
            for k in 0..<3 {
                var piece = Blob(kind: .model("A_LASERG.3DI"), type: 1, position: SIMD3(x, floor - 2400 + 800 * Float(k), z) + along * (3200 * Float(cell)), velocity: .zero, life: 9)
                piece.tumble = Self.flightWords(along)
                blobs.append(piece)
            }
        }
    }

    /// `Blob_CreateParaBomb` (`0x42b070(x, y, delay)`, run in an emulator, `creator_emulator.py`): one `A_PARAB1.3DI` (type 25) over the cell at **48,000**, falling 800 a tick, tilted 64 units and turned `rand(0, 4096)`; its life is the ticks the fall takes
    /// to stand 12,800 over the cell's floor (`(35,200 - floor) / 800`: 44 on level ground, computed as `0x42b0d3`...`0x42b0f7` does); it starts `delay` ticks late (the script's loop gives each bomb `rand(0, 200)`).
    ///
    /// `lowestStart` raises the start by whole ticks of the fall (the speed and the landing place stay, the landing comes later): not the executable's, see `FigureStage.heightAboveView`.
    public mutating func paraBomb(x: Float, z: Float, floor: Float, delay: Int, lowestStart: Float = 48000) {
        let product = Int64(35200 - Int(floor)) * -1_374_389_535
        let life = abs(Int((product >> 32) / 256))
        let extra = max(0, Int(((lowestStart - 48000) / 800).rounded(.up)))
        var bomb = Blob(kind: .model("A_PARAB1.3DI"), type: 25, position: SIMD3(x, 48000 + 800 * Float(extra), z), velocity: SIMD3(0, -800, 0), life: life + extra, delay: delay)
        bomb.spin = random(0, 4096) * 2 * .pi / 4096
        blobs.append(bomb)
    }

    /// `Blob_CreateBomber` (`0x42a8e0(-320,000, -320,000, 320,000, 48,000, 48,000, 320,000)`, run in an emulator): the model `L069EE00.3DI` (a world model of E00) of type 52 at that place (x, depth, height), moving 3,200 a tick along x and depth
    /// at the same height, its life 150 ticks. `ParaBombs` (`0x415e90`) makes it, with `bomber.wav` looping, and watches it until its life is out (`flightOver`).
    public mutating func bomber() {
        flightOver = false
        var plane = Blob(kind: .model("L069EE00.3DI"), type: 52, position: SIMD3(-320_000, 320_000, -320_000), velocity: SIMD3(3200, 0, 3200), life: 150)
        plane.spin = -.pi / 4   // the third angle word is 512 (`0x403aa0` over the two points: yaw = `atan2(dx, dy)` in 4096ths, run in the emulator): the nose, the model's +y (the exhaust glow lies at y = -16,284), turns to (sin, cos) of it; the project's spin is the negative
        blobs.append(plane)
    }

    /// Set when the bomber's life is out (`0x4204dd`: `[0x4fe63c]` = 1), which ends the flight sequence of `ParaBombs`.
    public private(set) var flightOver = false

    /// What the bomber drops (`0x42b150`, run in an emulator): an `A_PARAB1.3DI` of type 25 at its place, tilted 256 and turned `rand(0, 4096)`, drifting `rand(-500, 1000)` sideways both ways, falling 800 a tick, life 200.
    private mutating func bomberDrop(at position: SIMD3<Float>, into spawned: inout [Blob]) {
        guard blobs.count + spawned.count < Self.recordLimit else { return }
        let (a, b) = (random(-500, 1000), random(-500, 1000))
        var bomb = Blob(kind: .model("A_PARAB1.3DI"), type: 25, position: position, velocity: SIMD3(a, -800, b), life: 200)
        bomb.spin = random(0, 4096) * 2 * .pi / 4096
        spawned.append(bomb)
    }

    /// `0x42b300(x, y, z)`, the bomb's landing (its tick, `0x41e725`, calls it with the height less 12,800 when the life ends): twenty `A_DEBRIS.3DI` pieces (type 39, life 50), each `rand(0, 6)` ticks late, thrown sideways `rand(-600, 1200)`
    /// in both directions and up `rand(40, 1400)` (the same three numbers are also the piece's three first angle words); the tick (`0x41fe6c`) moves a piece, turns it about all three axes (+128, +102 and +128 of 4096 a tick on the words +0x24, +0x26, +0x28), and takes 100 off its rising speed.
    private mutating func paraBombLanding(at position: SIMD3<Float>, into spawned: inout [Blob]) {
        for _ in 0..<20 where blobs.count + spawned.count < Self.recordLimit {
            let (a, b, c) = (random(-600, 1200), random(-600, 1200), random(40, 1400))
            var piece = Blob(kind: .model("A_DEBRIS.3DI"), type: 39, position: position, velocity: SIMD3(a, c, b), life: 50, delay: Int(random(0, 6)))
            piece.tumble = SIMD3(a, b, c) * 2 * .pi / 4096
            spawned.append(piece)
        }
    }

    /// How many bombs have landed so far (the executable's flag `[0x4fe63c]`, which the script's camera loop reads).
    public private(set) var landings = 0

    /// `0x41e370`, which `ParaBombs` calls when the bomber's flight is over: every blob is freed (the bomber's own bombs, 200 ticks of life against the flight's 150, have not burst yet and vanish unburst).
    public mutating func removeAll() {
        blobs.removeAll()
    }

    // MARK: Time

    /// Runs the ticks that have passed up to `seconds` (the clock the caller uses throughout).
    public mutating func advance(to seconds: Double) {
        if blobs.isEmpty && creators.isEmpty { elapsed = seconds; return }
        var clock = elapsed ?? seconds
        // A long pause (the window was hidden) does not run its ticks one after the other.
        if seconds - clock > 5 { clock = seconds - 5 }
        while seconds - clock >= tickLength {
            clock += tickLength
            step(floor: 0)
        }
        elapsed = clock
    }

    public mutating func clear() { blobs = []; creators = []; elapsed = nil }

    /// `0x41e1a0` for every creator, then the blobs move (`0x41e3d0`).
    private mutating func runCreators() {
        for index in creators.indices {
            var creator = creators[index]
            if creator.counter == 0 || creator.counter == 0xff {
                if creator.random != 0 {
                    // `(int) rand(0, range)` truncates: only a value under 1 (one chance in `range`) lights the creator.
                    guard Int(Float(next() % 1_000_000) / 1_000_000 * Float(creator.random)) & 0xff == 0 else { continue }
                }
                creator.counter = creator.live
            }
            if creator.counter != 0xff { creator.counter -= 1 }
            creators[index] = creator
            // `Blob_CreateMainMapFire` (`0x42a660`): kind 3, row 0 and column 0 of `anim`, type 58, 12 ticks, size 5; sideways speeds rand(-48, 96) twice, rising speed rand(320, 160): 320...479
            // (`0x42a692`; the second number is a width).
            blobs.append(Blob(kind: .sprite, type: 58, position: creator.position,
                              velocity: SIMD3(random(-48, 96), random(320, 160), random(-48, 96)), row: 0, size: 5 * 160, life: 12, counts: false))
        }
    }

    private var ticks = 0
    private mutating func step(floor: Float) {
        ticks += 1
        runCreators()
        var kept: [Blob] = []
        var spawned: [Blob] = []
        // The records' slots (`0x420950` takes the lowest free one): a new blob gets the lowest number no live blob has.
        var usedSlots = Set(blobs.compactMap { $0.slot >= 0 ? $0.slot : nil })
        for index in blobs.indices where blobs[index].slot < 0 {
            var slot = 0
            while usedSlots.contains(slot) { slot += 1 }
            blobs[index].slot = slot
            usedSlots.insert(slot)
        }
        for var blob in blobs {
            if blob.delay > 0 { blob.delay -= 1; kept.append(blob); continue }
            if blob.life == 0 || blob.position.y < 0 { continue }   // the height test is `0x41e531`
            blob.life -= 1
            switch blob.type {
            case 52:
                // `0x41e631`: the bomber rolls (the third angle word +3), moves by its velocity (which grows 50 a tick along x and depth), and one tick in eight (`rand(0, 8)` is 0) drops a bomb (`0x42b150`);
                // with its life out the flag is set (`0x4204dd`) and the next tick removes it.
                blob.position += blob.velocity
                blob.tumble.z += 3 * 2 * .pi / 4096
                blob.velocity.x += 50; blob.velocity.z += 50
                if Int(random(0, 8)) == 0 { bomberDrop(at: blob.position, into: &spawned) }
                if blob.life == 0 { flightOver = true }
            case 25:
                // `0x41e725`: moves by its velocity and turns its heading 85 units a tick (`add word [+0x28], +-0x55`), the way by the parity of the record's slot (the dispatcher's first argument, `test al, 1`): an odd slot
                // turns one way, an even one the other, every tick, so a parachute spins round (it does not swing to and fro); when the life ends it has landed: the flag is set and the debris flies from the floor under it.
                blob.position += blob.velocity
                blob.spin += (blob.slot & 1 == 1 ? 85 : -85) * 2 * .pi / 4096
                if blob.life == 0 {
                    landings += 1
                    paraBombLanding(at: SIMD3(blob.position.x, blob.position.y - 12800, blob.position.z), into: &spawned)
                }
            case 0:
                // `0x41feaf`: as type 29, but it loses 100 of its rising speed.
                blob.position += blob.velocity
                blob.tumble = SIMD3(random(0, 4096), random(0, 4096), random(0, 4096)) * 2 * .pi / 4096
                blob.velocity.y -= 100
            case 29:
                // `0x41fdb0` (`GroundUnit`'s clods): the three turn words are rolled again every tick (`rand(0, 0x1000)` each), it moves by its velocity and loses 10 of its rising speed.
                blob.position += blob.velocity
                blob.tumble = SIMD3(random(0, 4096), random(0, 4096), random(0, 4096)) * 2 * .pi / 4096
                blob.velocity.y -= 10
            case 39:
                // `0x41fe6c`: moves, turns about all three axes (+128, +102, +128 on the words +0x24, +0x26, +0x28), and loses 100 of its rising speed.
                blob.position += blob.velocity
                blob.tumble += SIMD3(128, 102, 128) * 2 * .pi / 4096
                blob.velocity.y -= 100
            case 60:
                blob.frame = 7 - blob.life
                blob.position += blob.velocity
                blob.velocity -= SIMD3(blob.velocity.x / 3, blob.velocity.y / 3, blob.velocity.z / 3)
            case 72:
                // `0x41f3ab`: moves by its velocity, loses 144 of its rising speed; the picture lays the rod along the flight.
                blob.position += blob.velocity
                blob.velocity.y -= 144
            case 75:
                // `0x41e9f8`.
                blob.position += blob.velocity
                blob.velocity.y -= 32
                blob.frame += 1
                if blob.life == 0 {
                    let units = Int(blob.size / 160)
                    if units > 2 {
                        let child = Float(units - units / 3)
                        for _ in 0..<4 where blobs.count + spawned.count < Self.recordLimit {
                            spawned.append(Blob(kind: .sprite, type: 75, position: blob.position, velocity: SIMD3(random(-320, 640), blob.velocity.y + random(-160, 320), random(-320, 640)), row: 0, size: child * 160, life: Int(random(3, 10))))
                        }
                    }
                }
            case 59:
                // `0x4200c7`: up 600 a tick; a sprite of row 1 and type 60 (life 8) with sideways speeds -100...200, 5...10 x 160 across and 5...10 ticks late at the high graphics detail (`0x461e80() == 3`, the one taken),
                // and always one with speeds -1000...2000, 5...20 x 160 across, 5...20 ticks late.
                blob.position.y += 600
                spawned.append(Blob(kind: .sprite, type: 60, position: blob.position, velocity: SIMD3(random(-100, 200), 0, random(-100, 200)), row: 1, size: random(5, 10) * 160, life: 8, delay: Int(random(5, 10))))
                spawned.append(Blob(kind: .sprite, type: 60, position: blob.position, velocity: SIMD3(random(-1000, 2000), 0, random(-1000, 2000)), row: 1, size: random(5, 20) * 160, life: 8, delay: Int(random(5, 20))))
            case 50:
                blob.frame = 7 - blob.life
            case 49:
                blob.position += blob.velocity
                blob.size += 160
                blob.frame = min(7 - blob.life / 2, 4)
            case 3:
                blob.position += blob.velocity
                blob.velocity.y -= 80
                blob.spin += 300 * 2 * .pi / 4096
            case 24:
                blob.position += blob.velocity
                blob.velocity.y -= 50
            case 31:
                blob.position += blob.velocity
                blob.velocity.y += 400
            case 51:
                blob.frame = 7 - blob.life / 2
            case 34:
                blob.position += blob.velocity
                blob.velocity.y -= 1
            case 8:
                blob.position += SIMD3(random(-100, 200), random(-100, 200), random(-100, 200))
                blob.spin = random(0, 4095) * 2 * .pi / 4096
            case 13:
                blob.position += blob.velocity
                blob.velocity.x -= (blob.velocity.x / 20).rounded(.towardZero)
                blob.velocity.z -= (blob.velocity.z / 20).rounded(.towardZero)
            case 10:
                blob.position += blob.velocity
                if blob.life < 9 { blob.frame = 7 - blob.life / 2 }
            case 9:
                blob.position += blob.velocity
                blob.velocity.y -= 320
                blob.frame = 7 - blob.life / 2
            case 20:
                blob.position += blob.velocity
                blob.velocity.y -= 40
            case 5:
                blob.position += blob.velocity
                blob.velocity.y -= 90
                blob.tumble += SIMD3(100, 100, 100) * 2 * .pi / 4096
            case 58:
                // `0x41f0ac`: moves by its velocity, grows one size step (160) a tick, and shows frame 7 - life / 2 once its life is under 9 (frame 0 before).
                blob.position += blob.velocity
                blob.size += 160
                if blob.life < 9 { blob.frame = 7 - blob.life / 2 }
            case 1, 63, 64:
                // `0x41f5cb`, `0x41f495`, `0x41f4c0`: moves by its velocity (a beam piece's is zero).
                blob.position += blob.velocity
            case 38:
                // `0x41f6c4`: moves, and turns 102 units a tick about the depth axis (the second angle word).
                blob.position += blob.velocity
                blob.tumble.y += 102 * 2 * .pi / 4096
            case 70:
                // `0x41f427`: a new size every tick.
                blob.size = random(3, 10) * 160
            case 71:
                // `0x41f448`: the whole hit again on every tick, 1,600 over the piece, as far as the records last.
                let at = blob.position + SIMD3(0, 1600, 0)
                let before = blobs.count   // the loop goes over a copy: what the hit appends here moves on to `spawned`
                laserHit2(x: at.x, z: at.z, height: at.y)
                let made = Array(blobs[before...])
                blobs.removeSubrange(before...)
                spawned += made.prefix(max(0, Self.recordLimit - before - spawned.count))
            case 12:
                // `0x41f0fb`: only a random turn, added to the second angle word.
                blob.tumble.y += random(0, 4096) * 2 * .pi / 4096
            case 18:
                blob.spin += 140 * 2 * .pi / 4096
                blob.position += blob.velocity
                blob.velocity.y -= 100
            case 17:
                blob.position += blob.velocity
                blob.velocity.y -= 50
            case 37:
                // Clockwise seen from above (the user's observation of the skulls; north is up the screen, so a positive angle here would be counter-clockwise).
                let turn = -102 * 2 * Float.pi / 4096
                let (c, s) = (cos(turn), sin(turn))
                let offset = blob.position - blob.pivot
                blob.position = blob.pivot + SIMD3(offset.x * c - offset.z * s, offset.y, offset.x * s + offset.z * c)
                blob.spin += turn
            case 26, 27, 61:
                // `0x41f92f`: each tick the rocket's velocity loses a sixth of itself and gains 240 towards the target (the direction as `0x46d400`: the longer horizontal part 1); within 1,600 of it on every axis, or when
                // its life runs out, it lands: a flash (row 0, size 30, 16 ticks, `0x423720`) and the burst `0x42a7a0`.
                let toTarget = blob.pivot - blob.position
                let dominant = max(abs(toTarget.x), abs(toTarget.z), 1)
                let direction = SIMD3(toTarget.x / dominant, toTarget.y / dominant, toTarget.z / dominant)
                func sixth(_ v: Float) -> Float { (v / 6).rounded(.towardZero) }
                blob.velocity = SIMD3(blob.velocity.x - sixth(blob.velocity.x), blob.velocity.y - sixth(blob.velocity.y), blob.velocity.z - sixth(blob.velocity.z)) + (direction * 240).rounded(.towardZero)
                blob.position += blob.velocity
                let left = blob.pivot - blob.position
                if abs(left.x) < 1600 && abs(left.y) < 1600 && abs(left.z) < 1600 { blob.life = 0 }
                if blob.life == 0 {
                    // the plasma bolt (type 61, `0x42030a`) is the same tick without the landing; its impact is the unit's own (`PlasmaExplosion2`)
                    if blob.type != 61 {
                        spawned.append(Blob(kind: .sprite, type: 50, position: blob.position, velocity: .zero, row: 0, size: 30 * 160, life: 16))
                        rocketBurst(at: blob.position, into: &spawned)
                    }
                    continue
                }
            case 19:
                blob.position += blob.velocity
                blob.velocity -= SIMD3((blob.velocity.x / 10).rounded(.towardZero), (blob.velocity.y / 10).rounded(.towardZero), (blob.velocity.z / 10).rounded(.towardZero))
                if blob.life == 0 {
                    // `0x42a410` at the end: one spark (`0x42add0`, mode 1: `A_FUNKE.3DI`, type 20, life 5) and the hit card `A_HIT1.3DI` (type 16, life 4, a tick late, rising 100 a tick).
                    spawned.append(Blob(kind: .model("A_FUNKE.3DI"), type: 20, position: blob.position, velocity: SIMD3(random(-10, 20) * 32, random(5, 10) * 32, random(-10, 20) * 32), life: 5))
                    spawned.append(Blob(kind: .model("A_HIT1.3DI"), type: 16, position: blob.position, velocity: .zero, life: 4, delay: 1))
                }
            case 6, 77:
                // `0x41f8b6`: a puff of smoke where it is, then it moves, turns and falls. The spidy mine's tick (`0x41f75d`, `Blob_CreateSpidyMines` `0x426b70`, the Enhanced Mine Thrower 13 and 46) is the same flight with a puff of
                // size rand(5, 10) at most 40 off its place each tick, **row 0 (orange fire, the trail of fire: the call passes the switch's `ebp`, which is 0; the grenade's own puff passes 4, grey smoke)**, and the creator is the grenade's (life, speed, rising speed as read with the emulator).
                if blob.type == 77 {
                    let jitter = SIMD3(random(-20, 40), random(-20, 40), random(-20, 40))
                    spawned.append(Blob(kind: .sprite, type: 50, position: blob.position + jitter, velocity: .zero, row: 0, size: random(5, 10) * 160, life: 8))
                } else {
                    spawned.append(Blob(kind: .sprite, type: 50, position: blob.position, velocity: .zero, row: 4, size: 10 * 160, life: 8))
                }
                blob.position += blob.velocity
                blob.tumble += SIMD3(100, 200, 300) * 2 * .pi / 4096
                blob.velocity.y -= 40
            case 44:
                // `0x41f166`: moves, falls 60 a tick faster, shows frame 7 - life / 2; at the end the ground flame `0x428ed0`: ten sparks.
                blob.position += blob.velocity
                blob.velocity.y -= 60
                blob.frame = 7 - blob.life / 2
                if blob.life == 0 {
                    for _ in 0..<10 {
                        spawned.append(Blob(kind: .model("A_FUNKE.3DI"), type: 24, position: blob.position, velocity: SIMD3(random(-100, 200), random(100, 300), random(-100, 200)), life: 10))
                    }
                }
            case 36:
                // `0x41f1ea`: moves along the ring, sinks 160 a tick and leaves a fire card where it is (`0x42a480`).
                blob.position += SIMD3(blob.velocity.x, 0, blob.velocity.z)
                blob.position.y -= 160
                spawned.append(Blob(kind: .model("A_EXPL04.3DI"), type: 16, position: blob.position, velocity: .zero, life: 4, delay: 5))
            case 16:
                // `0x420291`: rises 100 a tick.
                blob.position.y += 100
            case 73:
                // `0x420634`: moves; where it ends, a flash (`0x423720`, row 1, size `rand(5, 15)`, life 8) and the sparks.
                blob.position += blob.velocity
                if blob.life == 0 {
                    spawned.append(Blob(kind: .sprite, type: 50, position: blob.position, velocity: .zero, row: 1, size: random(5, 15) * 160, life: 8))
                    needleSparks(at: blob.position, into: &spawned)
                }
            case 74:
                blob.position += blob.velocity
            case 46:
                // `0x41f66b`: moves by a quarter of its speed (a signed divide) and shows frame 7 - life.
                blob.position += SIMD3((blob.velocity.x / 4).rounded(.towardZero), (blob.velocity.y / 4).rounded(.towardZero), (blob.velocity.z / 4).rounded(.towardZero))
                blob.frame = max(0, min(7, 7 - blob.life))
            case 32:
                blob.position += blob.velocity
                blob.frame = Int(random(1, 10)) % 8
                blob.size = random(5, 40) * 160
                // `0x41f597` calls `0x429430` with its point and its sideways velocity: two sparks (row 3, size 5, type 33, life 8, delay 1) thrown to either side of the flight at a fifth of the speed.
                let side = SIMD3(-blob.velocity.z / 5, 0, blob.velocity.x / 5)
                for sign: Float in [1, -1] {
                    spawned.append(Blob(kind: .sprite, type: 33, position: blob.position, velocity: side * sign, row: 3, size: 5 * 160, life: 8, delay: 1))
                }
            case 33:
                // `0x41f4e3`: moves by its velocity and shows frame 7 - life / 2.
                blob.position += blob.velocity
                blob.frame = max(0, min(7, 7 - blob.life / 2))
            case 69:
                blob.position += blob.velocity
                blob.size = random(1, 10) * 160
                if blob.life == 0 { spawned.append(Blob(kind: .sprite, type: 50, position: blob.position, velocity: .zero, row: 6, size: random(5, 15) * 160, life: 8)) }
            case 22:
                blob.position += blob.velocity
                blob.velocity.y -= 80
                blob.frame = blob.frame < 8 ? blob.frame + 1 : 0
                // `0x41f731` calls `0x428e30` with (its point, 10, 16): ten `anim` sprites of row 6 (type 23, size 3, life 16, delay 2) thrown sideways -100...200 and up 100...300.
                for _ in 0..<10 {
                    spawned.append(Blob(kind: .sprite, type: 23, position: blob.position, velocity: SIMD3(random(-100, 200), random(100, 300), random(-100, 200)), row: 6, size: 3 * 160, life: 16, delay: 2))
                }
            case 23:
                // `0x41f870`: moves by its velocity, falls 50 a tick and shows frame 7 - life / 2.
                blob.position += blob.velocity
                blob.velocity.y -= 50
                blob.frame = max(0, min(7, 7 - blob.life / 2))
            case 14:
                // `0x41ed5a`: the vector from the arrow to the centre loses a tenth of itself a tick while more than 3 ticks are left, is turned by 20 angle units for every tick left and is laid from the centre
                // again: the arrow lands on the far side of the centre each time, a little nearer and a little turned. The last tick (life 1) clears the record's model.
                var toCentre = SIMD2(blob.pivot.x - blob.position.x, blob.pivot.z - blob.position.z)
                if blob.life > 3 { toCentre -= SIMD2((toCentre.x / 10).rounded(.towardZero), (toCentre.y / 10).rounded(.towardZero)) }
                let turn = -Float(blob.life * 20) * 2 * .pi / 4096   // clockwise: `0x4039a0` with a positive angle
                let (c, s) = (cos(turn), sin(turn))
                let rotated = SIMD2(toCentre.x * c - toCentre.y * s, toCentre.x * s + toCentre.y * c)
                blob.position = SIMD3(blob.pivot.x + rotated.x, blob.position.y, blob.pivot.z + rotated.y)
                blob.spin = atan2(-rotated.x, rotated.y) + .pi   // facing the centre (the user: the arrows pointed away from the soldier)
                if blob.life == 1 { continue }
            case 15:
                blob.position += blob.velocity
                // On its last tick (the life byte, +0x45, has run down to 0) it makes the ring flash of its arrival (`0x42075d`).
                if blob.life == 0 { spawned.append(Blob(kind: .sprite, type: 50, position: blob.position, velocity: .zero, row: 1, size: random(5, 15) * 160, life: 8)) }
            case 11:
                blob.spin += 10 * 2 * .pi / 4096
                blob.position += blob.velocity
                blob.velocity.y -= 100
            case 43:
                blob.position += blob.velocity
                blob.velocity.y -= blob.life > 10 ? 640 : 32
                if blob.life == 10 { blob.velocity.x = random(-160, 320); blob.velocity.z = random(-160, 320) }
            default: break
            }
            kept.append(blob)
        }
        blobs = kept + spawned
    }
}
