/// The battle's stand animations. The executable's draw `0x406fc0` calls `0x4060b0` for the animation slots 1, 2, 4 and 5 (slot 3 is the walk's and the attack's), so **at most four units fidget at a time**; the others stand still.
///
/// A slot whose countdown is over lets its unit go and draws one of the 200 unit records (`rand(0, 200)`). A unit that is on the field, shown (its visible state 0) and has no slot plays its stand animation (`S0`) once, at speed 1.5
/// frames to a draw, and holds its last frame; the slot counts down as many draws as the animation has frames. A record that names no such unit leaves the slot empty until the next draw. At a battle's start each countdown is
/// `rand(0, 200)` (`0x405f70`). On The Nest (`_C_118`) the first slot is kept for record 0, the Norc'Yn.
///
/// A unit in no slot shows frame 0, which is the model's rest pose.
struct StandSlots {
    static let framesPerDraw: Float = 1.5
    static let records = 200

    private struct Slot {
        var countdown: Int
        var unit: Int?
        var frame: Float = 0
        var length: Float = 0
    }
    private var slots: [Slot]
    /// The record the first slot takes every time, when the mission has one.
    var favourite: Int?

    /// `random (n)` gives 0 ..< n.
    init(random: (Int) -> Int = { Int.random(in: 0..<$0) }) {
        slots = (0..<4).map { _ in Slot(countdown: random(Self.records)) }
    }

    /// One draw of the battle. `length` gives the frames of a unit's stand animation when the unit can fidget (shown, not walking or fighting), nil for any other record.
    mutating func draw(length: (Int) -> Float?, random: (Int) -> Int = { Int.random(in: 0..<$0) }) {
        for index in slots.indices {
            // A walk or an attack takes the unit out of its slot (`0x405611`); the slot's countdown runs on.
            if let unit = slots[index].unit, length(unit) == nil { slots[index].unit = nil }
            if slots[index].countdown > 0 {
                slots[index].countdown -= 1
                continue
            }
            slots[index].unit = nil
            let record = (index == 0 ? favourite : nil) ?? random(Self.records)
            guard !slots.contains(where: { $0.unit == record }), let frames = length(record), frames > 0 else { continue }
            slots[index] = Slot(countdown: Int(frames), unit: record, length: frames)
        }
        // The picture that follows moves every animation on by its speed.
        for index in slots.indices where slots[index].unit != nil {
            slots[index].frame = min(slots[index].frame + Self.framesPerDraw, slots[index].length)
        }
    }

    /// The frame of its stand animation a unit shows.
    func frame(of unit: Int) -> Float {
        slots.first { $0.unit == unit }?.frame ?? 0
    }
}
