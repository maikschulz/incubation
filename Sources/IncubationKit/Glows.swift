import Foundation

/// The ground's turn-start update (read in `0x470ab0`, `0x42ed60`, `0x4157b0`, `0x42fcb0`, `0x442730`): the *glows* the script's `SetGroundFire` scatters, the fires and the shields that wear off.
///
/// **From the executable.** At the beginning of every turn (`0x47d600` with 0, called by the turn loop `0x47dc60`; the same pair of calls is in the start-up `0x454c2a`) the game first runs `0x470ab0`, then `0x42ed60`:
/// * `0x470ab0` walks the cells in the order of the map's list; each cell whose glow marker (+0x13) is 4 and whose glow kind (+0x12) is **1** (the model `GLOW2.3DI`) loses the glow and **bursts** (`0x4157b0`, see `burst`).
/// * `0x42ed60` walks them again: a glow of kind **2** (`GLOW1.3DI`, what `SetGroundFire` makes, `0x442730`) is replaced by one of kind 1 on the same cell (`0x42fcb0 (x, y, 1)`); a cell with a **fire** (ground object state 1) whose phase (+0xe) is 1 or
///   less loses it, any other has it made again one phase lower (`0x42f840`); a cell with a **shield** (state 3, phase 2 when `0x42fb90` makes it) loses it at phase 1 and counts down otherwise.
/// So a glow bursts at the second turn start after the script made it ("a red glow that explodes after two moves", the user's old report), a flame thrower's fire (phase 4 at the aim, 3 round it) burns for 4 (3) turn starts and a shield stands for 2.
/// **Once a round, confirmed:** both calls are in `0x47d600 (0)`, the turn change, which also raises the turn counter (`0x43b2a0`, byte `0x509e1d`) and fires the script's turn events (`0x4402a0 (0x42, turn)`: `NextTurn`, `_B` is the counter). The turn loop `0x47dc60` calls it
/// (with its busy flag `0x5229d0` set) right after the computer's turn has run inside `0x47d600 (1)`, so the update happens between the computer's turn and the player's next one, before the `NextTurn` rules.
extension GameState {
    /// A glow on a cell (`0x42fcb0`): kind 2 is the model `GLOW1.3DI`, kind 1 `GLOW2.3DI`; its place within the cell is `rand (-300, 600)` (-299...299) either way (kept so a kind change does not move it far: the executable rolls it again).
    public struct Glow: Sendable, Equatable, Codable {
        public var cell: GridPoint
        public var kind: Int
        public var offset: SIMD2<Float>
        public var model: String { kind == 1 ? "GLOW2.3DI" : "GLOW1.3DI" }
    }

    /// `SetGroundFire (x, y, z, w, h, count)` (`0x442730`): `count` tries at `rand (x, w)`, `rand (y, h)`, i.e. `x + r x w` and `y + r x h`, **an area of w x h cells from (x, y)** (`EngineRandom`: the second number is a width); a cell with no glow,
    /// of terrain class 0 or 1 and a height of `z` x 160 gets a glow of kind 2. (Units do not matter.) `_C_116`'s (12, 29, 0, 1, 1, 255) is one cell tried 255 times, its (19, 31, 0, 2, 2, 1) a 2 x 2 area tried once.
    public mutating func setGroundFire<G: RandomNumberGenerator>(x: Int, y: Int, z: Int, w: Int, h: Int, count: Int, using generator: inout G) {
        for _ in 0..<max(count, 0) {
            let cell = GridPoint(EngineRandom.value(x, w, using: &generator), EngineRandom.value(y, h, using: &generator))
            guard contains(cell), !glows.contains(where: { $0.cell == cell }) else { continue }
            let slot = cell.y * width + cell.x
            guard [0, 1].contains(Int(terrain[slot])), (objectHeights.indices.contains(slot) ? objectHeights[slot] : 0) == z * 160 else { continue }
            glows.append(Glow(cell: cell, kind: 2, offset: Self.glowOffset(using: &generator)))
        }
    }

    private static func glowOffset<G: RandomNumberGenerator>(using generator: inout G) -> SIMD2<Float> {
        SIMD2(Float(EngineRandom.value(-300, 600, using: &generator)), Float(EngineRandom.value(-300, 600, using: &generator)))
    }

    /// The turn start's two calls, `0x470ab0` then `0x42ed60`.
    mutating func advanceGround<G: RandomNumberGenerator>(using generator: inout G) {
        var first = true
        for glow in glows.filter({ $0.kind == 1 }).sorted(by: { $0.cell.y * width + $0.cell.x < $1.cell.y * width + $1.cell.x }) {
            glows.removeAll { $0.cell == glow.cell }
            burst(at: glow.cell, first: first, offset: glow.offset)
            first = false
        }
        for index in glows.indices where glows[index].kind == 2 {
            glows[index].kind = 1
            glows[index].offset = Self.glowOffset(using: &generator)
        }
        fires = fires.compactMap { $0.phase <= 1 ? nil : Fire(cell: $0.cell, phase: $0.phase - 1) }
        fields = fields.compactMap { field in
            guard field.phase > 1 else { return nil }
            var older = field
            older.phase -= 1
            return older
        }
    }

    /// A glow's burst (`0x4157b0`): the units on the cell and its eight neighbours (the neighbours in the executable's direction order, the cell last; a cell with a shield is left out) **die** (`0x405320 (model, 5)`, blood, then `0x4779c0` takes
    /// them off the map), whatever side they are on; the fire's sparks (`0x423c20`) and `gfire.wav` play. No kill or loss is counted (the routine does not call the counters). `first` is the executable's flag for the first burst of a
    /// turn start (its camera turns the eye about the cell until it sees it, the wall test `0x453510` of the user view).
    private mutating func burst(at cell: GridPoint, first: Bool, offset: SIMD2<Float>) {
        let ring = Facing.engineOrder.map { cell &+ $0.delta } + [cell]
        let shielded = Set(fields.map(\.cell))
        var victims: [Int] = []
        for near in ring where contains(near) && !shielded.contains(near) {
            if let index = units.firstIndex(where: { $0.isAlive && $0.position == near }) { victims.append(index) }
        }
        happenings.append(.glowBurst(cell: cell, victims: victims, first: first, offset: offset))
        for index in victims {
            units[index].hitPoints = 0
            countedDeaths.insert(index)
            happenings.append(.hurt(unit: index, killed: true, weapon: -1))
        }
    }
}
