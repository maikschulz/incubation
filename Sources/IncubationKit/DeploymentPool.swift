/// The soldiers still to be put on the map, and the one the deployment has in hand: the next click on a free red cell places that one.
/// The rules are the executable's (the pool records and the selection `[0x514064]`).
public struct DeploymentPool: Equatable, Sendable {
    public private(set) var units: [Int]
    /// The place of the soldier in hand in `units`, nil when nobody is left to place (`0x4632e0`: the first, at the start).
    public private(set) var index: Int?

    public init(_ units: [Int]) {
        self.units = units
        index = units.isEmpty ? nil : 0
    }

    public var current: Int? { index.map { units[$0] } }

    /// A soldier taken back off the map goes to the end (`0x478c10`); the one in hand stays in hand, unless there was none.
    public mutating func add(_ unit: Int) {
        units.append(unit)
        if index == nil { index = 0 }
    }

    /// The soldier in hand has been put on the map: the rest close up (`0x478b70`) and the one now in his place is in hand, the last when he was the last (`0x4635d8`).
    public mutating func removeCurrent() {
        guard let held = index else { return }
        units.remove(at: held)
        index = units.isEmpty ? nil : min(held, units.count - 1)
    }

    /// The soldier before (`0x46363d`) and after (`0x4636b7`) the one in hand, round the ends.
    public mutating func previous() { step(-1) }
    public mutating func next() { step(1) }

    private mutating func step(_ by: Int) {
        guard let held = index else { return }
        index = (held + by + units.count) % units.count
    }

    /// Takes a particular soldier in hand, if he is still to be placed.
    public mutating func select(_ unit: Int) {
        if let at = units.firstIndex(of: unit) { index = at }
    }
}
