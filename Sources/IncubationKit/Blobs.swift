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
    }

    /// A tick of the blob engine in seconds (*a guess*: one per frame at 25 frames a second).
    public static let tick = 1.0 / 25

    public private(set) var blobs: [Blob] = []
    private var seed: UInt64
    private var elapsed: Double?
    public init(seed: UInt64 = 1) { self.seed = seed | 1 }
    public var isEmpty: Bool { blobs.isEmpty }

    // MARK: Random

    private mutating func next() -> UInt64 {
        seed &+= 0x9E3779B97F4A7C15
        var z = seed
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    /// A whole number in `low...high` (either way round, as the engine's `rand(a, b)` takes them).
    private mutating func random(_ a: Int, _ b: Int) -> Float {
        let (low, high) = (min(a, b), max(a, b))
        return Float(low) + Float(next() % UInt64(high - low + 1))
    }

    // MARK: Effects

    /// `Blob_CreateBloodFlood` (`0x420d80`): a spray of sprite blobs (row 5, type 60, size 5-10 x 160) from a unit. Mode 0 gives 12 of them within 800 of the unit, mode 1 15 on the
    /// spot, mode 2 35 within 4800; they start at a random height up to the unit's and fly with sideways speeds -200...400 and a rising speed 100...(20, 400, 400).
    public mutating func bloodFlood(x: Float, z: Float, floor: Float, height: Float, mode: Int) {
        let (count, rise, spread): (Int, Int, Int) = switch mode { case 0: (12, 20, 800); case 1: (15, 400, 0); default: (35, 400, 4800) }
        for _ in 0..<count {
            var px = x, pz = z
            if spread > 0 { px += random(-spread, spread); pz += random(-spread, spread) }
            blobs.append(Blob(kind: .sprite, type: 60, position: SIMD3(px, floor + random(0, Int(height)), pz),
                              velocity: SIMD3(random(-200, 400), random(100, rise), random(-200, 400)), row: 5, size: random(5, 10) * 160, life: 8))
        }
    }

    /// `Blob_CreateFlyingDebris` (`0x4216d0`): flashes (row 1, type 50, size 10 x 160) that stand still where they are made, each one tick later than the one before
    /// (mode 0: 4 of them, mode 1: 15, mode 2: 35 within 4800 of the unit, up to height 6400).
    public mutating func flyingDebris(x: Float, z: Float, floor: Float, mode: Int) {
        let (count, top, spread): (Int, Int, Int) = switch mode { case 0: (4, 160, 0); case 1: (15, 2400, 0); default: (35, 6400, 4800) }
        for index in 0..<count {
            var px = x, pz = z
            if spread > 0 { px += random(-spread, spread); pz += random(-spread, spread) }
            blobs.append(Blob(kind: .sprite, type: 50, position: SIMD3(px, floor + random(0, top), pz), velocity: .zero, row: 1, size: 10 * 160, life: 8, delay: index))
        }
    }

    /// The death of a small unit by a projectile (`0x420b80`): 15 times two pieces of `A_BLUT4.3DI` (type 17 and type 43, 15 ticks, the second 1600 higher), each a tick after the one before,
    /// at a random height up to 2400 with sideways speeds 0...100 and a rising speed of about 500.
    public mutating func smallKill(x: Float, z: Float, floor: Float) {
        for index in 0..<15 {
            for (type, lift) in [(17, Float(0)), (43, Float(1600))] {
                blobs.append(Blob(kind: .model("A_BLUT4.3DI"), type: type, position: SIMD3(x, floor + random(0, 2400) + lift, z),
                                  velocity: SIMD3(random(0, 100), random(450, 550), random(0, 100)), life: 15, delay: index))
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

    /// `Blob_CreateTracerBullet` (`0x4247c0`; every number below was read except where marked): `count` bullets, the i-th `i * spacing` ticks late (the rifles' call has spacing 1), each a model `A_LINE5.3DI`
    /// (a rod 1600 long, type 15) that leaves at **2240 world units a tick**: the direction comes from `0x46d400`, which divides the horizontal parts by the larger of them (so the longer axis is 1 and the
    /// other the ratio) and gives the height part as the height difference over the horizontal distance; each velocity part is `2240 * direction + rand`, the sideways ones from -160 to 320 and the vertical one from
    /// -80 to 160 (three `rand` calls). Its life is the larger horizontal difference / 2240 less one, at least one tick. On its last tick the rod makes a ring flash where it ends (`0x423720`, the type-15 tick at
    /// `0x420734`: row 1 of `anim`, size 5...15 x 160, 8 ticks). At the muzzle each bullet makes an orange puff (row 0, size 10, 8 ticks) a fifth of a velocity ahead, and a spent case `A_CASE.3DI` (type 11, life 20: moves by
    /// its velocity, falls 100 a tick, turns 10 units a tick) a third of a velocity behind, thrown sideways at 128 and up at 320 plus 0...160. Returns the ticks the first bullet takes to arrive.
    /// *Not read:* the muzzle and aim heights (`0x42c660` places the muzzle from the model's attachment point), and which side the cases fly to.
    @discardableResult
    public mutating func tracerBullets(from start: SIMD3<Float>, to end: SIMD3<Float>, count: Int, spacing: Int = 1) -> Int {
        let line = end - start
        let dominant = max(abs(line.x), abs(line.z))
        let reach = (line.x * line.x + line.z * line.z).squareRoot()
        let direction = SIMD3(dominant > 0 ? line.x / dominant : 0, reach > 0 ? line.y / reach : 0, dominant > 0 ? line.z / dominant : 0)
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
    /// (6400 for a large unit) at half his body height, type 37, life 40: each tick it turns 102 angle units about him (4096 to the turn, so once round in the 40 ticks). *Assumed:* the direction it turns.
    public mutating func healCircle(x: Float, z: Float, floor: Float, height: Float, large: Bool) {
        let radius: Float = large ? 6400 : 1600
        let centre = SIMD3(x, floor + height / 2, z)
        for (i, model) in ["A_CROSS3.3DI", "A_CROSS2.3DI", "A_CROSS1.3DI", "A_CROSS.3DI"].enumerated() {
            let angle = Float(i + 1) * 341 / 4096 * 2 * .pi
            let offset = SIMD3(sin(angle) * radius, 0, cos(angle) * radius)
            for sign: Float in [1, -1] {
                blobs.append(Blob(kind: .model(model), type: 37, position: centre + offset * sign, velocity: .zero, life: 40, pivot: centre))
            }
        }
    }

    // MARK: Time

    /// Runs the ticks that have passed up to `seconds` (the clock the caller uses throughout).
    public mutating func advance(to seconds: Double) {
        if blobs.isEmpty { elapsed = seconds; return }
        var clock = elapsed ?? seconds
        while seconds - clock >= Self.tick {
            clock += Self.tick
            step(floor: 0)
        }
        elapsed = clock
    }

    public mutating func clear() { blobs = []; elapsed = nil }

    private mutating func step(floor: Float) {
        var kept: [Blob] = []
        var spawned: [Blob] = []
        for var blob in blobs {
            if blob.delay > 0 { blob.delay -= 1; kept.append(blob); continue }
            if blob.life == 0 || blob.position.y < 0 { continue }
            blob.life -= 1
            switch blob.type {
            case 60:
                blob.frame = 7 - blob.life
                blob.position += blob.velocity
                blob.velocity -= SIMD3(blob.velocity.x / 3, blob.velocity.y / 3, blob.velocity.z / 3)
            case 50:
                blob.frame = 7 - blob.life
            case 18:
                blob.spin += 140 * 2 * .pi / 4096
                blob.position += blob.velocity
                blob.velocity.y -= 100
            case 17:
                blob.position += blob.velocity
                blob.velocity.y -= 50
            case 37:
                let turn = 102 * 2 * Float.pi / 4096
                let (c, s) = (cos(turn), sin(turn))
                let offset = blob.position - blob.pivot
                blob.position = blob.pivot + SIMD3(offset.x * c - offset.z * s, offset.y, offset.x * s + offset.z * c)
                blob.spin += turn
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
