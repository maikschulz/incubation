import Foundation

/// The executable's move map (`0x430a40`), the one the player's move numbers and the computer's move steps both use.
///
/// It is **not** a cheapest-path search. It is a wave: the unit's cell holds the unit's points, and each wave takes every cell the last wave reached and offers its four orthogonal neighbours
/// (`0x4308c0` with its diagonal flag off, in the order south-ish `(x, y+1)`, `(x-1, y)`, `(x, y-1)`, `(x+1, y)`). A neighbour that is still unvisited (the byte at +0xc is 0) is entered when the cell it
/// comes from has more points than the neighbour's terrain delay (`Info.lcl`); it then holds *points - delay - 1* and joins the next wave. A diagonal cell is therefore two steps away, which is the manual's
/// "a diagonal costs 2". Because the first wave to reach a cell keeps it, a cell reached by fewer steps over debris is not improved by a longer way round; a cell left with 0 points counts as unvisited again.
///
/// Cells with another unit on them block, unless the map is made for the 30-point class (`passFriends`), where a unit of the same owner does not. A large unit (size 1) covers nine cells, its own and the
/// eight round it, which block the others; to step on a cell it needs that one and its eight neighbours
/// free, of terrain class 0 or 1 and of the same height (`0x47a410`). Two cells whose heights differ by 2 x 1600 or more are not connected; a ladder cell next to a ladder cell adds the unit's movement allowance less one
/// (`0x475160`, the same number as its maximum action points: a climb takes all of them). The jump targets that `0x430ee0` adds for the bouncing alien (special 15) and the jet pack are `GameState.jumpTargets`.
struct MoveMap {
    let width: Int, height: Int
    let origin: GridPoint
    /// The budget the wave started with.
    let points: Int
    /// The points left on arriving at each cell (the byte at +0xc); 0 for cells not reached and for cells reached with nothing left.
    var left: [Int]
    /// The cells the wave reached, the origin included (the record type 10 of the executable).
    var reached: [Bool]
    /// The height of every cell (the object word), empty when the map has no table.
    let heights: [Int]
    let delay: [Int]
    let occupant: [Int]

    static let order: [GridPoint] = [GridPoint(0, 1), GridPoint(-1, 0), GridPoint(0, -1), GridPoint(1, 0)]
    /// All eight, in the executable's numbering (`0x4308c0`): the four above, then south-east, north-west, north-east, south-west.
    static let eight: [GridPoint] = order + [GridPoint(1, -1), GridPoint(-1, 1), GridPoint(1, 1), GridPoint(-1, -1)]

    func slot(_ p: GridPoint) -> Int { p.y * width + p.x }
    func contains(_ p: GridPoint) -> Bool { p.x >= 0 && p.y >= 0 && p.x < width && p.y < height }
    func isReached(_ p: GridPoint) -> Bool { contains(p) && reached[slot(p)] }

    /// Whether two neighbouring cells are connected by their heights: a difference of 2 x 1600 or more is a wall (`|difference| / 1600 > 1`).
    func levelStep(_ a: GridPoint, _ b: GridPoint) -> Bool {
        guard heights.count == width * height else { return true }
        return abs(heights[slot(a)] - heights[slot(b)]) / 1600 <= 1
    }

    /// The cells `0x479c60` accepts as a corner of a diagonal step: in the map, free (of any unit), not a wall.
    func corner(_ p: GridPoint) -> Bool { contains(p) && occupant[slot(p)] < 0 && delay[slot(p)] < 255 }

    /// The path back from `goal` to the origin (`0x4305e0`): each step goes to the neighbour with the most points left (16 times them, a diagonal one less one), later directions winning ties, a diagonal
    /// only past two free corners. The result is the cells to walk in order, the goal last; `blocked` counts the cells on it that hold another unit. nil when no path of at most 300 steps exists.
    func trace(to goal: GridPoint) -> (path: [GridPoint], blocked: Int)? {
        guard contains(goal) else { return nil }
        var path: [GridPoint] = [], blocked = 0
        var here = goal
        let own = occupant[slot(origin)]
        var guardSteps = 300
        while here != origin {
            guard guardSteps > 0 else { return nil }
            guardSteps -= 1
            var best = left[slot(here)] * 16
            var pick: GridPoint?
            for (dir, delta) in Self.eight.enumerated() {
                let near = here &+ delta
                guard contains(near), levelStep(here, near) else { continue }
                if dir >= 4, !(corner(GridPoint(here.x + delta.x, here.y)) && corner(GridPoint(here.x, here.y + delta.y))) { continue }
                var value = left[slot(near)] * 16
                if dir >= 4 { value = value > 1 ? value - 1 : 0 }
                if value >= best { best = value; pick = near }
            }
            guard let next = pick else { return nil }
            path.append(here)
            if next != origin, occupant[slot(next)] >= 0, occupant[slot(next)] != own { blocked += 1 }
            here = next
        }
        return (path.reversed(), blocked)
    }

    /// The price of walking `path` from the origin with `points` (`0x46e220`): each step costs 1 (2 for a diagonal one) plus the delay of the cell entered; a step is made only while the points left are at
    /// least its weight, and the walk ends when they are used up. Returns the cells entered and the total price (which can exceed the points by a delay).
    func walk(_ path: [GridPoint], points: Int) -> (cells: [GridPoint], price: Int) {
        var here = origin, left = points, price = 0
        var cells: [GridPoint] = []
        for next in path {
            let weight = next.x != here.x && next.y != here.y ? 2 : 1
            guard left >= weight, left > 0 else { break }
            let cost = weight + delay[slot(next)]
            left -= cost
            price += cost
            cells.append(next)
            here = next
            if left <= 0 { break }
        }
        return (cells, price)
    }
}

extension GameState {
    /// Builds the move map of a unit (`0x430a40`) with `budget` (default: its action points, as a byte). nil for a unit that cannot move (special 1 or 14), is dead or is off the map.
    func moveMap(for id: Int, budget limit: Int? = nil, passFriends: Bool = false) -> MoveMap? {
        guard units.indices.contains(id), let start = units[id].position, units[id].isAlive, contains(start) else { return nil }
        let unit = units[id]
        let type = rules.unitTypes[unit.typeID]
        if let special = type?.special, special == 1 || special == 14 { return nil }
        let large = type?.size == 1
        let count = width * height
        var delays = [Int](repeating: 255, count: count)
        var occupant = [Int](repeating: -1, count: count)
        for y in 0..<height { for x in 0..<width { delays[y * width + x] = delay(at: GridPoint(x, y)) } }
        for other in units where other.isAlive { if let p = other.position, contains(p) { occupant[p.y * width + p.x] = other.id } }
        // A large unit stands on nine cells: `0x47a240` writes its number into its eight neighbours too.
        for other in units where other.isAlive && rules.unitTypes[other.typeID]?.size == 1 {
            guard let p = other.position else { continue }
            for delta in MoveMap.eight {
                let near = p &+ delta
                if contains(near), occupant[near.y * width + near.x] < 0 { occupant[near.y * width + near.x] = other.id }
            }
        }
        // `0x430ceb`: a mine cell is closed to every unit but the computer's (the move map of a soldier does not reach it; the aliens walk onto mines).
        if unit.owner != .computer { for mine in mines where contains(mine.cell) { delays[mine.cell.y * width + mine.cell.x] = 255 } }
        // `0x430cd5`: a cell on fire (ground object state 1) is closed to every unit.
        for fire in fires where contains(fire.cell) { delays[fire.cell.y * width + fire.cell.x] = 255 }
        let heights = objectHeights.count == count ? objectHeights : []
        let budget = (limit ?? unit.actionPoints) & 0xff
        let ladderExtra = max(0, movementAllowance(of: id) - 1)
        var map = MoveMap(width: width, height: height, origin: start, points: budget, left: [Int](repeating: 0, count: count), reached: [Bool](repeating: false, count: count),
                          heights: heights, delay: delays, occupant: occupant)
        let originSlot = map.slot(start)
        map.left[originSlot] = budget
        map.reached[originSlot] = true
        var wave: [(GridPoint, Int)] = [(start, budget)]
        var total = 1
        var step = 0
        while step < budget, !wave.isEmpty {
            var next: [(GridPoint, Int)] = []
            for (cell, points) in wave {
                for delta in MoveMap.order {
                    let near = cell &+ delta
                    guard map.contains(near) else { continue }
                    let s = map.slot(near)
                    guard map.left[s] == 0 else { continue }
                    if let other = map.occupant[s] >= 0 && map.occupant[s] != id ? units[map.occupant[s]] : nil {   // a large unit's own cells are free to it (`0x430c84`)
                        guard passFriends, other.owner == unit.owner else { continue }
                    }
                    if large, !fits(large: id, at: near, map: map) { continue }
                    var cost = map.delay[s]
                    guard cost != 255 else { continue }
                    let ladder = terrain[s] == 8 && terrain[map.slot(cell)] == 8
                    if !ladder, !map.levelStep(cell, near) { continue }
                    // A ladder cell beside a ladder cell adds the unit's movement allowance less one (`0x430d22`, the allowance is `0x475160`, the project's `maxActionPoints`): a climb costs all of it. A byte, as in the executable.
                    if ladder { cost = (cost + ladderExtra) & 0xff; guard cost != 255 else { continue } }
                    guard points > cost else { continue }
                    let remaining = points - cost - 1
                    map.left[s] = remaining
                    map.reached[s] = true
                    next.append((near, remaining))
                    total += 1
                    if total > 2000 { return map }
                }
            }
            wave = next
            step += 1
        }
        return map
    }

    /// `0x47a410`: a large unit may stand on a cell when it and its eight neighbours are inside the map, free of other units, terrain class 0 or 1, of the cell's own height.
    func fits(large id: Int, at center: GridPoint, map: MoveMap) -> Bool {
        for delta in [GridPoint(0, 0)] + MoveMap.eight {
            let p = center &+ delta
            guard map.contains(p) else { return false }
            let s = map.slot(p)
            if map.occupant[s] >= 0, map.occupant[s] != id { return false }
            guard terrain[s] <= 1 else { return false }
            if !map.heights.isEmpty, map.heights[s] != map.heights[map.slot(center)] { return false }
        }
        return true
    }
}
