/// The list of the load and save window: the slot in the top row and where the scroll thumb stands (`[0x50c760]`, `[0x50c768]`; both start at 0, `0x4494a0`).
public struct SlotScroll: Sendable, Equatable {
    public static let rows = 10
    static let rowHeight: Float = 15
    /// The furthest the list goes: slot 29 in the bottom row.
    static let last = SaveStore.slots - rows

    public private(set) var first = 0
    public private(set) var thumb = 0
    /// What a trackpad has scrolled towards the next row, in canvas pixels.
    private var carried: Float = 0

    public init() {}

    /// The thumb follows the pointer on the scroll bar (`0x449420`); the first slot is 21/160 of the thumb's offset.
    public mutating func drag(toY y: Int) {
        thumb = y - 120
        first = min(21 * thumb / 160, Self.last)
    }

    /// The mouse wheel or a two-finger scroll, which the executable does not have. `delta` is positive towards the first slot: from a trackpad (`precise`) in canvas pixels, a row for every row's
    /// height; from a wheel in lines, a row a step at the least. The thumb goes to where a drag would show the same slots.
    public mutating func wheel(_ delta: Float, precise: Bool) {
        guard delta != 0 else { return }
        let steps: Int
        if precise {
            carried += delta
            steps = Int(carried / Self.rowHeight)
            carried -= Float(steps) * Self.rowHeight
        } else {
            carried = 0
            steps = max(1, Int(abs(delta).rounded())) * (delta > 0 ? 1 : -1)
        }
        let target = min(max(first - steps, 0), Self.last)
        if target != first - steps { carried = 0 }
        guard target != first else { return }
        first = target
        thumb = (160 * target + 20) / 21
    }
}
