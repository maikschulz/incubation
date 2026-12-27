/// The turns the executable makes by itself. `0x47a8e0` picks the direction, `0x46a760` rounds it (`Facing.nearest`) and `0x4792a0` sets it:
/// * a unit just made (`0x479fa7`, `0x479fc2`) faces the nearest enemy in sight, else the nearest enemy anywhere;
/// * a soldier who is selected, or who has shot and has points left (`0x47181c`, `0x4719a2`, `0x471e99`), faces his best target;
/// * an alien ending its turn (`0x40b3a2`) faces the nearest enemy.
extension GameState {
    /// The unit types `0x4792a0` never turns: the Norc'Yn and its two arms (`0x479330`).
    static let unturnedTypes = 61...63

    /// Only units of the species 0, 1 and 3 are faced (`0x47aa7f`...`0x47aa9e`): no barrel and no case.
    private func isFaced(_ unit: Combatant) -> Bool { [0, 1, 3].contains(rules.unitTypes[unit.typeID]?.species ?? 0) }

    /// The direction toward the nearest unit of another owner (the distance between cells cut to a whole number, `0x44ae10`; of equals the first cell in the order of the map, and a large unit counts by each of its nine cells).
    /// `visibleOnly` (the creator's first try) leaves out the units nobody sees (+0x4f).
    func nearestEnemyDirection(for id: Int, visibleOnly: Bool) -> Facing? {
        guard units.indices.contains(id), let here = units[id].position else { return nil }
        // An alien's enemies are the soldiers, who are always in sight.
        let unseen = visibleOnly && units[id].owner != .computer ? unseenUnits : []
        var best: (distance: Int, index: Int, cell: GridPoint)?
        for enemy in units where enemy.isAlive && enemy.owner != units[id].owner && isFaced(enemy) && !unseen.contains(enemy.id) {
            guard let position = enemy.position else { continue }
            let ring = isLarge(enemy) ? -1...1 : 0...0
            for dy in ring { for dx in ring {
                let cell = position &+ GridPoint(dx, dy)
                let found = (distance: Self.truncatedDistance(cell, here), index: cell.y * width + cell.x, cell: cell)
                if best == nil || (found.distance, found.index) < (best!.distance, best!.index) { best = found }
            } }
        }
        return best.map { Facing.nearest(to: $0.cell &- here) }
    }

    /// The direction toward the soldier's best target among those with a reticle (cell types 30...34): the marks are read in the order of the map, and one takes the choice over when its class of chance is no lower **and** it is nearer.
    func bestTargetDirection(for id: Int) -> Facing? {
        guard markRefusal(of: id) == nil, let here = units[id].position else { return nil }
        let unseen = unseenUnits
        let marked = units.compactMap { target -> (index: Int, reticle: Int, cell: GridPoint)? in
            guard target.isAlive, target.owner != units[id].owner, isFaced(target), !unseen.contains(target.id), let cell = target.position,
                  let reticle = attackPreview(attacker: id, target: target.id)?.reticle else { return nil }
            return (cell.y * width + cell.x, reticle, cell)
        }.sorted { $0.index < $1.index }
        var best: (reticle: Int, distance: Int, cell: GridPoint)?
        for mark in marked {
            let distance = Self.truncatedDistance(mark.cell, here)
            if best == nil || (mark.reticle >= best!.reticle && distance < best!.distance) { best = (mark.reticle, distance, mark.cell) }
        }
        return best.map { Facing.nearest(to: $0.cell &- here) }
    }

    mutating func autoTurn(_ id: Int, to direction: Facing?) {
        guard let direction, !Self.unturnedTypes.contains(units[id].typeID) else { return }
        units[id].facing = direction
    }

    /// The soldier turns to his best target, as he does when he is selected or has shot (`0x47a8e0 (x, y, 0)`). One without action points is left as he is.
    public mutating func faceBestTarget(_ id: Int) {
        guard phase == .playing, side == .human, units.indices.contains(id), units[id].isAlive, units[id].isHuman, units[id].actionPoints > 0 else { return }
        autoTurn(id, to: bestTargetDirection(for: id))
    }

    /// An alien's turn ends (`0x40b380`): it turns to the nearest enemy and loses its points.
    mutating func endUnitTurn(_ id: Int) {
        guard units[id].isAlive else { return }   // `0x40b380` leaves a unit without hit points alone
        let before = units[id].facing
        autoTurn(id, to: nearestEnemyDirection(for: id, visibleOnly: false))
        if units[id].facing != before { happenings.append(.turned(unit: id, facing: units[id].facing)) }
        units[id].actionPoints = 0
    }
}
