import Foundation

extension GameState {
    /// The computer's side, as `AISystemControl` (`0x409940`) plays it: two passes (the first only for units whose weapon reaches farther than one cell, the second for every unit that has
    /// action points left), each running the *range classes* 0...5 in turn; in each class every living unit of the computer with action points left runs a short sequence for its order
    /// (`runOrder`), and the sweep repeats while some unit has used up its points (an order can change the others' chances).
    ///
    /// The orders are read from the executable (the jump table at `0x40a37c` and its class tables); the *steps* they are made of are `aiAttack` (`0x40a440`), `aiMove` (`0x40a750`),
    /// `aiDefend` (`0x40a710`) and ending the unit's turn (`0x40b380`). The move map and the walk are the executable's (`MoveMap`); what is not read is the
    /// sounds and camera of an enemy move (the bouncing alien's jump is offered to the AI as in the executable, see `docs/reference/rules.md`).
    mutating func runComputerTurn<G: RandomNumberGenerator>(using generator: inout G) {
        for index in units.indices where units[index].owner == .computer { units[index].orders.acted = false; units[index].defending = false; units[index].defenceOrder = 0 }
        for index in units.indices where units[index].owner == .computer { units[index].weaponStatus = Self.nextWeaponStatus(units[index].weaponStatus) }
        // A unit of the computer that was paralysed on the soldiers' turn gets its points back as its own turn starts (`0x4759b0` refreshes them, `0x47830d` clears the state): the paralysis only holds for a unit hit on its own turn.
        for index in units.indices where units[index].owner == .computer && units[index].paralysed {
            units[index].paralysed = false
            if units[index].isAlive { units[index].actionPoints = movementAllowance(of: index) }
        }
        // The bar counts the units whose points differ from what they began the turn with. The executable compares with the allowance (`0x475160`), which is what every unit begins a turn with; the map's records start the
        // aliens of the first turn with the type's full number (one more than the allowance at difficulty 0), so against the allowance the bar began full and never moved.
        progressBaseline = units.map(\.actionPoints)
        reportProgress()   // `0x40996f`: the interface's callback is called once before the first unit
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
                        runOrder(index, rangeClass: rangeClass, using: &generator)
                        if units[index].isAlive, units[index].actionPoints == 0 { again = true; reportProgress() }   // `0x409bc8`: a unit left without points calls the callback
                    }
                }
            }
        }
        // `0x409c56`: the units that still have points end their turns (`0x40b380`), each calling the callback; the bar is full when the last one has.
        for index in units.indices where units[index].isAlive && units[index].owner == .computer && units[index].position != nil && units[index].actionPoints > 0 {
            units[index].actionPoints = 0
            reportProgress()
        }
    }

    /// The callback the executable's AI calls (`0x47da00`): the units of the computer that have used points (`0x477fb0`) of all that live (`0x477bf0`).
    private mutating func reportProgress() {
        let living = units.indices.filter { units[$0].isAlive && units[$0].owner == .computer }
        guard !living.isEmpty else { return }
        let done = living.filter { units[$0].actionPoints != (progressBaseline.indices.contains($0) ? progressBaseline[$0] : movementAllowance(of: $0)) }.count
        happenings.append(.progress(done: done, total: living.count))
    }

    /// The jump table of `0x409940` on the order byte. `c` is the range class; the argument (`+0x48`) is a group, a range or a count of turns by the order.
    private mutating func runOrder<G: RandomNumberGenerator>(_ i: Int, rangeClass c: Int, using g: inout G) {
        let o = units[i].orders
        func attackAll(group: Int? = nil) { var count = 0; while count < 30, aiAttack(i, group: group, using: &g) { count += 1 } }
        func finishIfActed() { if units[i].orders.acted { units[i].actionPoints = 0 } }   // `0x40b380`: the unit's turn ends
        switch o.order {
        case 0:        // hunts: shoots, goes for the nearest enemy (goal 2); in class 3 for a friend (goal 3), in class 5 for a friend as well (goal 1)
            attackAll()
            switch c {
            case 0, 1, 2: aiMove(i, goal: 2, arg: 0, rangeClass: c, using: &g); attackAll()
            case 3: aiMove(i, goal: 3, arg: 0, rangeClass: 3, using: &g)
            case 4: aiMove(i, goal: 2, arg: 0, rangeClass: 4, using: &g)
            default: aiMove(i, goal: 1, arg: 0, rangeClass: 5, using: &g)
            }
            finishIfActed()
        case 10:       // the same, always after an enemy
            attackAll()
            aiMove(i, goal: 2, arg: 0, rangeClass: c, using: &g)
            if c < 3 { attackAll() }
            finishIfActed()
        case 9:        // seeks cover: see `runCoverOrder`
            runCoverOrder(i, rangeClass: c, using: &g)
        case 1, 2:     // goes to the cell whose code is the argument (goal 6), then shoots
            aiMove(i, goal: 6, arg: o.arg, rangeClass: c, using: &g)
            attackAll()
            finishIfActed()
        case 3:        // shoots, goes to a unit of the group named by the argument (goal 7)
            attackAll()
            aiMove(i, goal: 7, arg: o.arg, rangeClass: c, using: &g)
            finishIfActed()
        case 4:        // attacks the group's units until none is left, then takes the alert order
            guard units.contains(where: { $0.isAlive && $0.group == o.arg }) else {
                units[i].orders.order = o.alertOrder; units[i].orders.arg = o.alertArg
                return
            }
            if c <= 4 {
                attackAll(group: o.arg)
                aiMove(i, goal: 7, arg: o.arg, rangeClass: c, using: &g)
                attackAll(group: o.arg)
            } else {
                attackAll()
                aiMove(i, goal: 1, arg: o.arg, rangeClass: 5, using: &g)
            }
            finishIfActed()
        case 5:        // waits a number of turns (the argument), but fights what comes within its points
            if c == 0 { attackAll(); aiMove(i, goal: 2, arg: o.arg, rangeClass: 0, using: &g); attackAll() }
            else if c == 1 {
                if o.arg == 0 { units[i].orders.order = o.alertOrder; units[i].orders.arg = o.alertArg }
                else { units[i].orders.arg -= 1; units[i].actionPoints = 0 }
            }
        case 6:        // waits until an enemy is within the argument's range (`0x40b250`), and fights what comes within its points
            if c == 0 { attackAll(); aiMove(i, goal: 2, arg: o.arg, rangeClass: 0, using: &g); attackAll() }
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
    private mutating func runCoverOrder<G: RandomNumberGenerator>(_ i: Int, rangeClass c: Int, using g: inout G) {
        guard c <= 3 else { return }
        let melee = (rules.weapons[units[i].weaponID]?.rangeMax ?? 0) == 1
        let special: Set<Int> = [8, 13, 42, 46]
        let exposed = units.contains { $0.isAlive && $0.owner != units[i].owner && !special.contains($0.weaponID) && (attackPreview(attacker: $0.id, target: i)?.hitChance ?? 0) > 0 }
        func attackAll() { var count = 0; while count < 30, aiAttack(i, group: nil, using: &g) { count += 1 } }
        func attackOnceThenAll() -> Bool { guard aiAttack(i, group: nil, using: &g) else { return false }; attackAll(); return true }
        func defendIfCanThenEnd() { if units[i].actionPoints >= 2 { aiDefend(i) }; units[i].actionPoints = 0 }
        if melee, units[i].actionPoints >= 2 {
            units[i].actionPoints -= 2
            aiMove(i, goal: 2, arg: 0, rangeClass: 0, using: &g)
            units[i].actionPoints += 2
            attackAll()
            units[i].actionPoints = 0
        }
        if exposed {
            if units[i].hitPoints < 3 {
                aiMove(i, goal: 10, arg: 0, rangeClass: 2, using: &g)
                attackAll()
                defendIfCanThenEnd()
            } else {
                attackAll()
                aiMove(i, goal: 10, arg: 0, rangeClass: 3, using: &g)
                _ = attackOnceThenAll()
                defendIfCanThenEnd()
            }
            return
        }
        aiMove(i, goal: 11, arg: 0, rangeClass: 0, using: &g)
        aiOpenDoor(i)
        attackAll()
        aiOpenDoor(i)
        if EngineRandom.value(0, 20, using: &g) > 10 {   // `0x409d00`: `rand (0, 20)` (the first number is the register `ebx`, 0 in the lines before: not checked) is 0...19
            if !melee { defendIfCanThenEnd() }
            else { aiMove(i, goal: 10, arg: 0, rangeClass: 2, using: &g); _ = attackOnceThenAll(); units[i].actionPoints = 0 }
        } else {
            _ = aiAttack(i, group: nil, using: &g)
            if !melee {
                if units[i].actionPoints >= 2 { units[i].actionPoints -= 2 }
                aiMove(i, goal: 2, arg: 0, rangeClass: 3, using: &g)
                units[i].actionPoints += 2   // the executable adds the two back whether or not they were taken (`0x409d99`)
            } else {
                aiMove(i, goal: 10, arg: 0, rangeClass: 2, using: &g)
            }
            attackAll()
            if !melee { defendIfCanThenEnd() }
            else { aiMove(i, goal: 10, arg: 0, rangeClass: 2, using: &g); _ = attackOnceThenAll(); units[i].actionPoints = 0 }
        }
    }

    /// The open-door step (`0x40a600`): with 2 points a unit turns to a closed door (code 31) beside it and opens it (the door sequence `0x410a20`, not the script) for one point.
    private mutating func aiOpenDoor(_ index: Int) {
        guard units[index].isAlive, units[index].actionPoints >= 2, let here = units[index].position else { return }
        for direction in Self.neighbourOrder {
            let near = here &+ direction.delta
            guard contains(near), cellPoints[near.y * width + near.x] == 31 else { continue }
            units[index].facing = direction
            units[index].actionPoints -= 1
            units[index].orders.acted = true
            toggleDoor(at: near)   // the step calls the door sequence `0x410a20` itself, not the script's `Use` handler (`0x40a6b5`)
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
        defer {
            reactionFire(against: index, using: &generator)   // `0x40a5ac`: the soldiers in defence answer an alien's shot
            // The step ends by setting the armour bytes back to the unit type's (`0x40a5b5`...`0x40a5c6`: `0x475490` and `0x4754f0` read the type's front and rear armour, `0x51c024`/`0x51c025`; 255 stands for the worn armour, left as it is):
            // the Cy'Coo, which opened its armour for the shot, is armoured again once the soldiers' answer is over.
            if let type = rules.unitTypes[units[index].typeID], type.frontArmour != 255, type.rearArmour != 255 {
                units[index].frontArmour = type.frontArmour
                units[index].rearArmour = type.rearArmour
            }
        }
        eventLog.append(result.hit
            ? "\(name) hits \(target) for \(result.damage)\(result.defenderKilled ? " and kills them" : "") (\(result.hitChance)%)"
            : "\(name) misses \(target) (\(result.hitChance)%)")
        return true
    }

    /// The defend step (`0x40a710`): a unit whose weapon is a projectile one (type 1) or steel (4) tries to take up its defence (`0x478500`, which `0x4753e0` allows only with 2 action points, ammunition and a weapon of an odd type, so a projectile weapon: the steel ones fail); where it does the unit's state is defence and its
    /// points go to 0, which ends its turn. A defending alien fires once at a soldier who then moves or jumps into its sight (`reactToMove`) until its next turn starts. Either way the step counts as having acted.
    private mutating func aiDefend(_ index: Int) {
        guard let weapon = rules.weapons[units[index].weaponID], weapon.type == 1 || weapon.type == 4 else { return }
        units[index].orders.acted = true
        guard weapon.allowsDefence, units[index].actionPoints >= 2, units[index].ammunition > 0, units[index].weaponStatus == 0, !units[index].defending else { return }
        enterDefence(index)
    }

    /// The exe's order of the eight neighbours (`0x4308c0`).
    private static let neighbourOrder = Facing.engineOrder

    /// The move step (`0x40a750(unit, goal, argument, class)`): builds the move map with the class's budget (the unit's points, twice them as a byte, 30, 50, 100 or 250; the 30 class lets the unit pass its own
    /// side's units), scans the cells in order for the goal, takes the standing cell that leaves the most of the budget, traces the path back (`MoveMap.trace`) and walks it as far as the unit's own points take it.
    /// A path across another unit is not walked; a unit already on the best cell (beside its target) stays and keeps its points.
    ///
    /// Goals: 10 the flight (the cell that scores best, below); 2 a unit of the other side that is not unorganic; 1 and 3 another living alien of its own side; 7 a unit of the group named by the argument; 6 a free cell whose code is the argument; 11 a closed door.
    private mutating func aiMove<G: RandomNumberGenerator>(_ index: Int, goal: Int, arg: Int, rangeClass: Int, using generator: inout G) {
        guard units[index].isAlive, units[index].actionPoints > 0, let start = units[index].position, units[index].maxActionPoints > 0 else { return }
        let points = units[index].actionPoints
        let budget = [points, points * 2, 30, 50, 100, 250][rangeClass]
        guard let map = moveMap(for: index, budget: budget, passFriends: rangeClass == 2) else { return }
        let occupant = map.occupant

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
        // The cell picker beside a target (`0x40adc0`) starts with 0 points as the best: a small unit takes a cell that leaves **at least** as many (`jl`, so the last of equals wins, and a jump cell, which leaves none, can be taken), a large one
        // only a cell that leaves more (`jle`, the first of equals). The flight (goal 10) and a free cell (6) have their own scoring and keep the strict rule.
        let large = rules.unitTypes[units[index].typeID]?.size == 1
        let tieTaken = goal != 6 && goal != 10 && !large
        func offer(_ cell: GridPoint, remaining: Int) {
            if tieTaken ? (best == nil || remaining >= best!.remaining) : (best == nil || remaining > best!.remaining) { best = (cell, remaining) }
        }
        // The jump cells (`0x430ee0`, type 0x3c, no points left) of a unit that can jump: the bouncing alien (special 15) jumps up to 7 cells.
        let jumps: Set<GridPoint> = goal == 6 || goal == 10 ? [] : jumpTargets(for: index, avoiding: map)
        for y in 0..<height {
            for x in 0..<width {
                let here = GridPoint(x, y), slot = y * width + x
                if goal == 6 {
                    guard Int(cellPoints[slot]) == arg, occupant[slot] < 0 || occupant[slot] == index, map.reached[slot] else { continue }
                    offer(here, remaining: map.left[slot])
                    continue
                }
                if goal == 10 {
                    // `0x40b0d0`: the cells of the map score by how far the farthest enemy is (1.5 times the truncated distance), the walls beside them and a bonus for leaving the unit's row or column (5, or 10 for both).
                    guard map.reached[slot] else { continue }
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
                else { guard occupant[slot] >= 0, occupant[slot] != index, qualifies(units[occupant[slot]]) else { continue } }
                // The standing cell is no more than two levels above or below the target's (`0x40aedb`: the height difference / 1600).
                func level(_ cell: GridPoint) -> Bool { map.heights.isEmpty || abs(map.heights[map.slot(cell)] - map.heights[slot]) / 1600 <= 2 }
                if large {
                    // A large unit covers a cell each way round its own, so the picker looks **two** steps from the target (`0x40ae72`...: the eight neighbours of each of the eight neighbours). One of the unit's own nine
                    // cells among them means it has arrived: that cell is taken at once, above every other (`0x40afcb`: 10,000 points).
                    ring: for first in Self.neighbourOrder {
                        for second in Self.neighbourOrder {
                            let near = here &+ first.delta &+ second.delta
                            guard contains(near) else { continue }
                            let nearSlot = near.y * width + near.x
                            if occupant[nearSlot] == index { offer(near, remaining: 10_000); break ring }
                            if map.reached[nearSlot], occupant[nearSlot] < 0, level(near) { offer(near, remaining: map.left[nearSlot]) }
                        }
                    }
                    continue
                }
                for direction in Self.neighbourOrder {
                    let near = here &+ direction.delta
                    guard contains(near) else { continue }
                    if near == start { offer(near, remaining: map.points); continue }
                    let nearSlot = near.y * width + near.x
                    if map.reached[nearSlot], occupant[nearSlot] < 0, level(near) { offer(near, remaining: map.left[nearSlot]) }
                    else if jumps.contains(near), tieTaken, level(near) { offer(near, remaining: 0) }
                }
            }
        }
        guard let best else { return }
        let actedBefore = units[index].orders.acted
        units[index].orders.acted = true
        if best.cell != start, !map.reached[best.cell.y * width + best.cell.x], jumps.contains(best.cell) {
            // The chosen cell is a jump cell (`0x40abc7`: type 0x3c): the flight `0x46ef50`, which costs every point the unit has left (`0x40ac13`...), then the soldiers in defence fire (`0x46cca0`).
            units[index].position = best.cell
            units[index].actionPoints = 0
            happenings.append(.jumped(unit: index, from: start, to: best.cell, facing: nil))
            triggerMines(of: index, along: [best.cell], using: &generator)
            reactionFire(against: index, using: &generator)
            fire(.moveUnit(x: best.cell.x, y: best.cell.y, actionPoints: 0, unit: index))   // the jump ends in the script's MoveUnit call too (`0x46f1d6`)
            return
        }
        guard best.cell != start, let traced = map.trace(to: best.cell), traced.blocked == 0 else {
            // A path across another unit is not walked and the unit's turn goes on (`0x40abc1`: the jump to the end skips the store of +0x39 at `0x40ac77`): it keeps its points and is tried again once the unit in front has moved.
            if best.cell != start { units[index].orders.acted = actedBefore }
            return
        }

        // The walk checks every step (`0x46e6cc`...`0x46e716`): a large unit stops before the first cell it does not fit on, which the path back from a cell beside its own middle can lead over.
        var path = pathStoppingAtMine(traced.path)   // a step onto a mine ends the walk (`0x46d8a0`)
        if large { path = Array(path.prefix { fits(large: index, at: $0, map: map) }) }
        let walked = map.walk(path, points: units[index].actionPoints)
        let unseenBefore = unseenUnits.contains(index)
        var here = start
        for next in walked.cells {
            units[index].facing = Facing(delta: next &- here) ?? units[index].facing
            units[index].position = next
            here = next
        }
        if !walked.cells.isEmpty {
            if unseenBefore { happenings.append(.stood(unit: index, cell: start)) }
            happenings.append(.moved(unit: index, path: walked.cells))
        }
        units[index].actionPoints = walked.price > units[index].actionPoints ? 0 : units[index].actionPoints - walked.price
        triggerMines(of: index, along: walked.cells, using: &generator)
        reactionFire(against: index, using: &generator)
        // The walk `0x46e220` ends in the script's MoveUnit event for the computer's units as for the player's (`0x46eefd`, called from the AI's step `0x40ac43` as from the order `0x472e61`).
        if let end = walked.cells.last, units[index].isAlive { fire(.moveUnit(x: end.x, y: end.y, actionPoints: units[index].actionPoints, unit: index)) }
    }
}

