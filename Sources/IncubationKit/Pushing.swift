import Foundation

/// The Use button on what stands in front of the soldier (`ExecuteUse` `0x46dc60`, which tests the cell in front before it looks at the cell's action points): a barrel, a case or a block is pushed along (`0x46d530`), and a mine is
/// taken away (`0x46db80`, the same sequence as a shot at a mine).
extension GameState {
    /// The unit types `0x47b250` lets be pushed: 30, 32, 33, 34 and 35 (the barrels, the case, the concrete block; not the ParaBomb, 31).
    public static let pushableTypes: Set<Int> = [30, 32, 33, 34, 35]
    /// The most cells a push rolls the thing (`0x46d530`: the counter at `[esp+0x30]` starts at 4).
    static let pushLength = 4

    /// Whether the thing standing on `cell` can be pushed one cell in the direction `facing` (`0x47b250`): it is a pushable type; the cell beyond it is on the map, not a wall (class 2), no higher than the cell it
    /// stands on and has no unit; and for a diagonal direction (the executable's codes 4...7) the two cells beside the way are free in the same sense, so no corner is cut. Holes (classes 3 and 4) can be rolled into.
    public func canPush(from cell: GridPoint, facing: Facing) -> Bool {
        guard let thing = unit(at: cell), Self.pushableTypes.contains(thing.typeID), contains(cell) else { return false }
        let ahead = cell &+ facing.delta
        guard contains(ahead) else { return false }
        var cells = [ahead]
        if !Facing.engineOrder.prefix(4).contains(facing) { cells += [GridPoint(cell.x + facing.delta.x, cell.y), GridPoint(cell.x, cell.y + facing.delta.y)] }
        for target in cells where contains(target) {
            let slot = target.y * width + target.x
            if terrain[slot] == 2 { return false }
            if objectHeights.indices.contains(slot), objectHeights.indices.contains(cell.y * width + cell.x), objectHeights[cell.y * width + cell.x] < objectHeights[slot] { return false }
            if unit(at: target) != nil { return false }
        }
        return true
    }

    /// The push itself (`0x46d530`): the thing in front of the soldier moves a cell at a time in the soldier's direction, at most four, and stops where the way ends. A cell with a mine sets it off (`0x4702c0`, `ExecuteBomb`:
    /// the blast of weapon 36 on the cell and its neighbours) and ends the roll; a hole (class 3 or 4) takes it, it falls and is taken off the map (`0x4779c0`). The soldier does not move and spends nothing here (the use button's point is spent by the caller).
    mutating func pushThing<G: RandomNumberGenerator>(by id: Int, using generator: inout G) {
        guard let from = units[id].position else { return }
        var current = from &+ units[id].facing.delta
        guard let thing = unit(at: current)?.id else { return }
        let start = current
        var path: [GridPoint] = []
        var fell = false
        var setOff: GridPoint?
        for _ in 0..<Self.pushLength {
            guard canPush(from: current, facing: units[id].facing) else { break }
            current = current &+ units[id].facing.delta
            units[thing].position = current
            path.append(current)
            if mines.contains(where: { $0.cell == current }) { mines.removeAll { $0.cell == current }; setOff = current; break }
            let slot = current.y * width + current.x
            if terrain[slot] == 3 || terrain[slot] == 4 { fell = true; break }
        }
        guard !path.isEmpty else { return }
        happenings.append(.pushed(unit: thing, pusher: id, from: start, path: path, fell: fell))
        if fell {
            units[thing].hitPoints = 0
            units[thing].position = nil
            countedDeaths.insert(thing)
        } else if let cell = setOff {
            detonate(at: cell, by: id, using: &generator)
        }
    }
}
