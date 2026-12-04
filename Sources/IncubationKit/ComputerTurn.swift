import Foundation

extension GameState {
    /// The computer's side, as `AISystemControl` (`0x409940`) plays it: two passes (the first only for units whose weapon reaches farther than one cell, the second for every unit that has
    /// action points left), each running the *range classes* 0...5 in turn; in each class every living unit of the computer with action points left runs a short sequence for its order
    /// (`runOrder`), and the sweep repeats while some unit has used up its points (an order can change the others' chances).
    ///
    /// The orders are read from the executable (the jump table at `0x40a37c` and its class tables); the *steps* they are made of are `aiAttack` (`0x40a440`), `aiMove` (`0x40a750`),
    /// `aiDefend` (`0x40a710`) and ending the unit's turn (`0x40b380`). What is **not** exact: the move map (`0x430a40`) is the cheapest-path field of `AIGrid` (units block it, heights and
    /// large units are not weighed), the walk is stopped where the unit's own points run out, and a unit that is already beside its target ends its
    /// turn (its action points go to 0) as the executable does.
    mutating func runComputerTurn<G: RandomNumberGenerator>(using generator: inout G) {
        for index in units.indices where units[index].owner == .computer { units[index].orders.acted = false }
        let grid = AIGrid(self)
        for pass in 0..<2 {
            for rangeClass in 0...5 {
                var again = true
                var sweeps = 0
                while again && sweeps < 40 {
                    again = false
                    sweeps += 1
                    for index in units.indices {
                        guard units[index].isAlive, units[index].owner == .computer, units[index].position != nil, units[index].actionPoints > 0 else { continue }
                        // The first pass is for the units that shoot from afar (the maximum range byte of the weapon, `0x51b2ef`, above 1).
                        if pass == 0, (rules.weapons[units[index].weaponID]?.rangeMax ?? 0) <= 1 { continue }
                        runOrder(index, rangeClass: rangeClass, grid: grid, using: &generator)
                        if units[index].isAlive, units[index].actionPoints == 0 { again = true }
                    }
                }
            }
        }
    }

    /// The jump table of `0x409940` on the order byte. `c` is the range class; the argument (`+0x48`) is a group, a range or a count of turns by the order.
    private mutating func runOrder<G: RandomNumberGenerator>(_ i: Int, rangeClass c: Int, grid: AIGrid, using g: inout G) {
        let o = units[i].orders
        func attackAll(group: Int? = nil) { var count = 0; while count < 30, aiAttack(i, group: group, using: &g) { count += 1 } }
        func finishIfActed() { if units[i].orders.acted { units[i].actionPoints = 0 } }   // `0x40b380`: the unit's turn ends
        switch o.order {
        case 0:        // hunts: shoots, goes for the nearest enemy (goal 2); in class 3 for a friend (goal 3), in class 5 for a friend as well (goal 1)
            attackAll()
            switch c {
            case 0, 1, 2: aiMove(i, goal: 2, arg: 0, rangeClass: c, grid: grid, using: &g); attackAll()
            case 3: aiMove(i, goal: 3, arg: 0, rangeClass: 3, grid: grid, using: &g)
            case 4: aiMove(i, goal: 2, arg: 0, rangeClass: 4, grid: grid, using: &g)
            default: aiMove(i, goal: 1, arg: 0, rangeClass: 5, grid: grid, using: &g)
            }
            finishIfActed()
        case 10:       // the same, always after an enemy
            attackAll()
            aiMove(i, goal: 2, arg: 0, rangeClass: c, grid: grid, using: &g)
            if c < 3 { attackAll() }
            finishIfActed()
        case 9:        // seeks cover: see `runCoverOrder`
            runCoverOrder(i, rangeClass: c, grid: grid, using: &g)
        case 1, 2:     // goes to the cell whose code is the argument (goal 6), then shoots
            aiMove(i, goal: 6, arg: o.arg, rangeClass: c, grid: grid, using: &g)
            attackAll()
            finishIfActed()
        case 3:        // shoots, goes to a unit of the group named by the argument (goal 7)
            attackAll()
            aiMove(i, goal: 7, arg: o.arg, rangeClass: c, grid: grid, using: &g)
            finishIfActed()
        case 4:        // attacks the group's units until none is left, then takes the alert order
            guard units.contains(where: { $0.isAlive && $0.group == o.arg }) else {
                units[i].orders.order = o.alertOrder; units[i].orders.arg = o.alertArg
                return
            }
            if c <= 4 {
                attackAll(group: o.arg)
                aiMove(i, goal: 7, arg: o.arg, rangeClass: c, grid: grid, using: &g)
                attackAll(group: o.arg)
            } else {
                attackAll()
                aiMove(i, goal: 1, arg: o.arg, rangeClass: 5, grid: grid, using: &g)
            }
            finishIfActed()
        case 5:        // waits a number of turns (the argument), but fights what comes within its points
            if c == 0 { attackAll(); aiMove(i, goal: 2, arg: o.arg, rangeClass: 0, grid: grid, using: &g); attackAll() }
            else if c == 1 {
                if o.arg == 0 { units[i].orders.order = o.alertOrder; units[i].orders.arg = o.alertArg }
                else { units[i].orders.arg -= 1; units[i].actionPoints = 0 }
            }
        case 6:        // waits until an enemy is within the argument's range (`0x40b250`), and fights what comes within its points
            if c == 0 { attackAll(); aiMove(i, goal: 2, arg: o.arg, rangeClass: 0, grid: grid, using: &g); attackAll() }
            else if c == 1, let here = units[i].position,
                    units.contains(where: { $0.isAlive && $0.owner != units[i].owner && ($0.position.map { Self.truncatedDistance($0, here) <= o.arg } ?? false) }) {
                wake(group: units[i].group)
            }
        case 7:        // holds its ground: shoots, and in the last class takes up its defence
            if c <= 4 { attackAll() } else { aiDefend(i) }
            if units[i].orders.acted { units[i].actionPoints = 0 }
        default:       // 8 and the unknown ones wait
            break
        }
    }

    /// Order 9 (`0x409a1b`): the unit that stands in an enemy's line of fire (a hit chance on its cell from a unit of the other side, those with the weapons 8, 13, 42 and 46 left out) either flees or fights; the others open a door beside them, shoot,
    /// and by a coin (`rnd(0, 20)` above 10) hold in defence or (when they are melee units, `maximum range 1`) go for the enemy, or go for it from 50 points away (the ranged ones) / flee (the melee ones). Everything ends the unit's turn.
    /// Only the classes 0...3 do anything.
    private mutating func runCoverOrder<G: RandomNumberGenerator>(_ i: Int, rangeClass c: Int, grid: AIGrid, using g: inout G) {
        guard c <= 3 else { return }
        let melee = (rules.weapons[units[i].weaponID]?.rangeMax ?? 0) == 1
        let special: Set<Int> = [8, 13, 42, 46]
        let exposed = units.contains { $0.isAlive && $0.owner != units[i].owner && !special.contains($0.weaponID) && (attackPreview(attacker: $0.id, target: i)?.hitChance ?? 0) > 0 }
        func attackAll() { var count = 0; while count < 30, aiAttack(i, group: nil, using: &g) { count += 1 } }
        func attackOnceThenAll() -> Bool { guard aiAttack(i, group: nil, using: &g) else { return false }; attackAll(); return true }
        func defendIfCanThenEnd() { if units[i].actionPoints >= 2 { aiDefend(i) }; units[i].actionPoints = 0 }
        if melee, units[i].actionPoints >= 2 {
            units[i].actionPoints -= 2
            aiMove(i, goal: 2, arg: 0, rangeClass: 0, grid: grid, using: &g)
            units[i].actionPoints += 2
            attackAll()
            units[i].actionPoints = 0
        }
        if exposed {
            if units[i].hitPoints < 3 {
                aiMove(i, goal: 10, arg: 0, rangeClass: 2, grid: grid, using: &g)
                attackAll()
                defendIfCanThenEnd()
            } else {
                attackAll()
                aiMove(i, goal: 10, arg: 0, rangeClass: 3, grid: grid, using: &g)
                _ = attackOnceThenAll()
                defendIfCanThenEnd()
            }
            return
        }
        aiMove(i, goal: 11, arg: 0, rangeClass: 0, grid: grid, using: &g)
        aiOpenDoor(i)
        attackAll()
        aiOpenDoor(i)
        if Int.random(in: 0...20, using: &g) > 10 {
            if !melee { defendIfCanThenEnd() }
            else { aiMove(i, goal: 10, arg: 0, rangeClass: 2, grid: grid, using: &g); _ = attackOnceThenAll(); units[i].actionPoints = 0 }
        } else {
            _ = aiAttack(i, group: nil, using: &g)
            if !melee {
                if units[i].actionPoints >= 2 { units[i].actionPoints -= 2 }
                aiMove(i, goal: 2, arg: 0, rangeClass: 3, grid: grid, using: &g)
                units[i].actionPoints += 2   // the executable adds the two back whether or not they were taken (`0x409d99`)
            } else {
                aiMove(i, goal: 10, arg: 0, rangeClass: 2, grid: grid, using: &g)
            }
            attackAll()
            if !melee { defendIfCanThenEnd() }
            else { aiMove(i, goal: 10, arg: 0, rangeClass: 2, grid: grid, using: &g); _ = attackOnceThenAll(); units[i].actionPoints = 0 }
        }
    }

    /// The open-door step (`0x40a600`): with 2 points a unit turns to a closed door (code 31) beside it and uses it (the script's handler opens it) for one point.
    private mutating func aiOpenDoor(_ index: Int) {
        guard units[index].isAlive, units[index].actionPoints >= 2, let here = units[index].position else { return }
        for direction in Self.neighbourOrder {
            let near = here &+ direction.delta
            guard contains(near), cellPoints[near.y * width + near.x] == 31 else { continue }
            units[index].facing = direction
            units[index].actionPoints -= 1
            units[index].orders.acted = true
            fire(.use(x: near.x, y: near.y, cellPoints: 31))
            return
        }
    }

    /// The class the attack map gives a target by the chance to hit it (`0x42ff30`, the default case, which writes the kind 0x1e...0x22 on the target's cell): up to 20, up to 50, up to 70, up to 90, above.
    static func chanceClass(_ chance: Int) -> Int { chance <= 20 ? 0 : chance <= 50 ? 1 : chance <= 70 ? 2 : chance <= 90 ? 3 : 4 }

    /// The attack step (`0x40a440`): fires at the target the executable picks: of the humans it can hit (a chance above 0) the one in the highest class of chance, and among equals the *last* one in
    /// the unit list (the scan replaces its choice on every entry that is not lower); with a group (mode 9) only that group's units count. True if it shot.
    private mutating func aiAttack<G: RandomNumberGenerator>(_ index: Int, group: Int?, using generator: inout G) -> Bool {
        guard units[index].isAlive, units[index].ammunition > 0 else { return false }
        var best: (id: Int, rank: Int)?
        for human in units where human.isAlive && human.isHuman {
            if let group, human.group != group { continue }
            guard let preview = attackPreview(attacker: index, target: human.id), units[index].actionPoints >= preview.actionPointCost,
                  preview.hitChance > 0 else { continue }
            let rank = Self.chanceClass(preview.hitChance)
            if best == nil || rank >= best!.rank { best = (human.id, rank) }
        }
        guard let best, let result = try? shoot(index, at: best.id, using: &generator) else { return false }
        units[index].orders.acted = true
        let name = units[index].name, target = units[best.id].name
        eventLog.append(result.hit
            ? "\(name) hits \(target) for \(result.damage)\(result.defenderKilled ? " and kills them" : "") (\(result.hitChance)%)"
            : "\(name) misses \(target) (\(result.hitChance)%)")
        return true
    }

    /// The defend step (`0x40a710`): a unit whose weapon is a projectile one (type 1) or steel (4) takes up its defence, which counts as having acted.
    private mutating func aiDefend(_ index: Int) {
        guard let type = rules.weapons[units[index].weaponID]?.type, type == 1 || type == 4 else { return }
        units[index].orders.acted = true
    }

    /// The exe's order of the eight neighbours (`0x4308c0`): 0 north, 1 west, 2 south, 3 east, 4 south-east, 5 north-west, 6 north-east, 7 south-west.
    private static let neighbourOrder: [Facing] = [.north, .west, .south, .east, .southEast, .northWest, .northEast, .southWest]

    /// The move step (`0x40a750(unit, goal, argument, class)`): builds the move map with the class's budget (the unit's points, twice them, 30, 50, 100 or 250), scans the cells in order for the
    /// goal, takes the one that leaves the most of the budget, and walks there as far as the unit's own points take it. A unit already beside its target stays and loses its points.
    ///
    /// Goals: 10 the flight (the cell that scores best, below); 2 a unit of the other side that is not unorganic; 1 and 3 another living alien of its own side; 7 a unit of the group named by the argument; 6 a free cell whose code is the argument; 11 a closed door.
    private mutating func aiMove<G: RandomNumberGenerator>(_ index: Int, goal: Int, arg: Int, rangeClass: Int, grid: AIGrid, using generator: inout G) {
        guard units[index].isAlive, units[index].actionPoints > 0, let start = units[index].position, units[index].maxActionPoints > 0,
              (rules.unitTypes[units[index].typeID]?.special ?? 0) != 14 else { return }
        let points = units[index].actionPoints
        let budget = [points, min(points * 2, 255), 30, 50, 100, 250][rangeClass]
        var occupant = [Int](repeating: -1, count: width * height)
        for unit in units where unit.isAlive { if let p = unit.position, contains(p) { occupant[p.y * width + p.x] = unit.id } }
        let field = grid.field(from: start, budget: budget, occupied: occupant, ignoring: index)

        func qualifies(_ unit: Combatant) -> Bool {
            let species = rules.unitTypes[unit.typeID]?.species ?? 0
            switch goal {
            case 2, 12: return unit.owner != units[index].owner && species != 2
            case 1, 3: return unit.id != index && unit.owner == units[index].owner && species == 1
            case 7: return unit.id != index && unit.group == arg
            default: return false
            }
        }
        let enemies = units.filter { $0.isAlive && $0.owner != units[index].owner }.compactMap(\.position)
        var best: (cell: GridPoint, remaining: Int)?
        func offer(_ cell: GridPoint, remaining: Int) { if best == nil || remaining > best!.remaining { best = (cell, remaining) } }
        for y in 0..<height {
            for x in 0..<width {
                let here = GridPoint(x, y), slot = y * width + x
                if goal == 6 {
                    guard Int(cellPoints[slot]) == arg, occupant[slot] < 0 || occupant[slot] == index, field.cost[slot] != Int.max else { continue }
                    offer(here, remaining: budget - field.cost[slot])
                    continue
                }
                if goal == 10 {
                    // `0x40b0d0`: the cells of the map score by how far the farthest enemy is (1.5 times the truncated distance), the walls beside them and a bonus for leaving the unit's row or column (5, or 10 for both).
                    guard field.cost[slot] != Int.max else { continue }
                    let farthest = enemies.map { Int(Double((($0.x - x) * ($0.x - x)) + (($0.y - y) * ($0.y - y))).squareRoot()) }.max() ?? 0
                    var score = Int(Double(farthest) * 1.5)
                    for direction in Facing.allCases {
                        let near = here &+ direction.delta
                        if contains(near), terrain[near.y * width + near.x] == 2 { score += 1 }
                    }
                    let differX = x != start.x, differY = y != start.y
                    score += differX && differY ? 10 : (differX || differY ? 5 : 0)
                    if score > (best?.remaining ?? 0) { best = (here, score) }
                    continue
                }
                if goal == 11 { guard cellPoints[slot] == 31 else { continue } }
                else { guard occupant[slot] >= 0, qualifies(units[occupant[slot]]) else { continue } }
                for direction in Self.neighbourOrder {
                    let near = here &+ direction.delta
                    guard contains(near) else { continue }
                    if near == start { offer(near, remaining: budget); continue }
                    let nearSlot = near.y * width + near.x
                    if field.cost[nearSlot] != Int.max, occupant[nearSlot] < 0 { offer(near, remaining: budget - field.cost[nearSlot]) }
                }
            }
        }
        guard let best else { return }
        units[index].orders.acted = true
        if best.cell == start { units[index].actionPoints = 0; return }   // already beside it: the executable pays all the points (`0x40ac97`)

        // The path back through the parents, walked as far as the unit's own points allow.
        var path: [GridPoint] = []
        var slot = best.cell.y * width + best.cell.x
        while slot >= 0, slot != start.y * width + start.x {
            path.insert(GridPoint(slot % width, slot / width), at: 0)
            slot = field.parent[slot]
        }
        var here = start
        var walked: [GridPoint] = []
        for next in path {
            guard let price = grid.stepCost(from: here, to: next), units[index].actionPoints >= price else { units[index].actionPoints = 0; break }
            units[index].actionPoints -= price
            units[index].facing = Facing(delta: next &- here) ?? units[index].facing
            units[index].position = next
            walked.append(next)
            here = next
        }
        if !walked.isEmpty { happenings.append(.moved(unit: index, path: walked)) }
        if here != best.cell { units[index].actionPoints = 0 }
        defendAgainst(index, using: &generator)
    }
}

/// The terrain of the field for the computer's move steps, in flat arrays (the move map is built many times in a turn).
struct AIGrid {
    let width: Int, height: Int
    let passable: [Bool], delay: [Int]

    init(_ state: GameState) {
        width = state.width; height = state.height
        var passable = [Bool](), delay = [Int]()
        for y in 0..<state.height {
            for x in 0..<state.width {
                let p = GridPoint(x, y)
                let ok = state.isPassableTerrain(p)
                passable.append(ok)
                delay.append(ok ? state.delay(at: p) : 0)
            }
        }
        self.passable = passable; self.delay = delay
    }

    /// The price of one step (a diagonal one costs 2, a delay is added; not past an impassable corner), nil when it cannot be made.
    func stepCost(from: GridPoint, to: GridPoint) -> Int? {
        let step = to &- from
        guard abs(step.x) <= 1, abs(step.y) <= 1, step != .zero, to.x >= 0, to.y >= 0, to.x < width, to.y < height, passable[to.y * width + to.x] else { return nil }
        let diagonal = step.x != 0 && step.y != 0
        if diagonal, !(passable[from.y * width + from.x + step.x] && passable[(from.y + step.y) * width + from.x]) { return nil }
        return (diagonal ? 2 : 1) + delay[to.y * width + to.x]
    }

    /// The cheapest cost to every cell within `budget` (Int.max for the others) with the cell each is entered from; other units' cells block.
    func field(from start: GridPoint, budget: Int, occupied: [Int], ignoring id: Int) -> (cost: [Int], parent: [Int]) {
        var cost = [Int](repeating: .max, count: width * height)
        var parent = [Int](repeating: -1, count: width * height)
        var buckets = [[Int]](repeating: [], count: budget + 1)
        let origin = start.y * width + start.x
        cost[origin] = 0
        buckets[0] = [origin]
        for level in 0...budget {
            var k = 0
            while k < buckets[level].count {
                let cell = buckets[level][k]
                k += 1
                guard cost[cell] == level else { continue }
                let here = GridPoint(cell % width, cell / width)
                for dy in -1...1 {
                    for dx in -1...1 where dx != 0 || dy != 0 {
                        let next = GridPoint(here.x + dx, here.y + dy)
                        guard let price = stepCost(from: here, to: next) else { continue }
                        let slot = next.y * width + next.x
                        if occupied[slot] >= 0, occupied[slot] != id { continue }
                        let total = level + price
                        if total <= budget, total < cost[slot] { cost[slot] = total; parent[slot] = cell; buckets[total].append(slot) }
                    }
                }
            }
        }
        return (cost, parent)
    }
}
