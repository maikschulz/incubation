import Foundation

extension GameState {
    /// How close (in cells, straight line) a human must be before an alien takes notice and moves. *The
    /// original's own rules for waking aliens are in its unit records (orders, AI level) and are not decoded;
    /// this is a stand-in.*
    public static let alertDistance = 12.0

    /// The computer's side: every living alien unit acts once, in unit order. It wakes when a human is within
    /// `alertDistance`, shoots the weakest human it can hit (once per turn: *an assumption*, since claws cost
    /// one action point and a unit with six points would otherwise strike six times), and otherwise walks as
    /// close to the nearest human as its action points allow, then shoots if it got in range.
    ///
    /// This is a simple pursuit, not the original's AI, which chooses by unit type and orders.
    mutating func runComputerTurn<G: RandomNumberGenerator>(using generator: inout G) {
        for index in units.indices {
            guard units[index].isAlive, units[index].owner == .computer, units[index].position != nil, units[index].awake else { continue }
            guard let nearest = nearestHuman(to: index), nearest.distance <= Self.alertDistance else { continue }
            // The type's special 14 means the unit cannot move.
            let canMove = (rules.unitTypes[units[index].typeID]?.special ?? 0) != 14 && units[index].maxActionPoints > 0
            if shootBestTarget(index, using: &generator) { continue }
            defendAgainst(index, using: &generator)
            guard units[index].isAlive else { continue }
            guard canMove else { continue }

            if let destination = bestApproach(for: index, toward: nearest.id) {
                let field = movementField(for: index)
                if let price = field.cost[destination], let start = units[index].position {
                    let path = pathCells(field, from: start, to: destination)
                    let last = path.count > 1 ? path[path.count - 2] : start
                    units[index].position = destination
                    units[index].actionPoints -= price
                    units[index].facing = Facing(delta: destination &- last) ?? units[index].facing
                    happenings.append(.moved(unit: index, path: path))
                }
            }
            defendAgainst(index, using: &generator)
            guard units[index].isAlive else { continue }
            _ = shootBestTarget(index, using: &generator)
        }
    }

    /// Nearest living human by straight-line distance, with that distance.
    private func nearestHuman(to index: Int) -> (id: Int, distance: Double)? {
        guard let from = units[index].position else { return nil }
        return units.filter { $0.isAlive && $0.isHuman && $0.position != nil }.map { human -> (id: Int, distance: Double) in
            let d = human.position! &- from
            return (human.id, Double(d.x * d.x + d.y * d.y).squareRoot())
        }.min { $0.distance < $1.distance }
    }

    /// The class the attack map gives a target by the chance to hit it (`0x42ff30`, the default case, which writes the kind 0x1e...0x22 on the target's cell): up to 20, up to 50, up to 70, up to 90, above.
    static func chanceClass(_ chance: Int) -> Int { chance <= 20 ? 0 : chance <= 50 ? 1 : chance <= 70 ? 2 : chance <= 90 ? 3 : 4 }

    /// Fires at the target the executable's attack step picks (`0x40a440`): of the humans it can hit (a chance above 0) the one in the highest class of chance, and among equals the *last* one in
    /// the unit list (the scan replaces its choice on every entry that is not lower). True if it shot.
    private mutating func shootBestTarget<G: RandomNumberGenerator>(_ index: Int, using generator: inout G) -> Bool {
        var best: (id: Int, rank: Int)?
        for human in units where human.isAlive && human.isHuman {
            guard let preview = attackPreview(attacker: index, target: human.id), units[index].actionPoints >= preview.actionPointCost,
                  units[index].ammunition > 0, preview.hitChance > 0 else { continue }
            let rank = Self.chanceClass(preview.hitChance)
            if best == nil || rank >= best!.rank { best = (human.id, rank) }
        }
        guard let best, let result = try? shoot(index, at: best.id, using: &generator) else { return false }
        let name = units[index].name, target = units[best.id].name
        eventLog.append(result.hit
            ? "\(name) hits \(target) for \(result.damage)\(result.defenderKilled ? " and kills them" : "") (\(result.hitChance)%)"
            : "\(name) misses \(target) (\(result.hitChance)%)")
        return true
    }

    /// The reachable cell that leaves the unit closest to a target, nearer than where it stands; ties go to
    /// the cheaper walk.
    private func bestApproach(for index: Int, toward targetID: Int) -> GridPoint? {
        guard let start = units[index].position, let goal = units[targetID].position else { return nil }
        func distance(_ p: GridPoint) -> Int { let d = goal &- p; return d.x * d.x + d.y * d.y }
        let field = movementField(for: index)
        let best = field.cost.min { (a, b) in
            (distance(a.key), a.value, a.key.x, a.key.y) < (distance(b.key), b.value, b.key.x, b.key.y)
        }
        guard let best, distance(best.key) < distance(start) else { return nil }
        return best.key
    }

    private func pathCells(_ field: (cost: [GridPoint: Int], parent: [GridPoint: GridPoint]), from start: GridPoint, to target: GridPoint) -> [GridPoint] {
        var path = [target]
        while let previous = field.parent[path[0]], previous != start { path.insert(previous, at: 0) }
        return path
    }
}
