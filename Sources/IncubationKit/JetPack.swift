import Foundation

extension GameState {
    /// How far a unit can jump (`0x475380`): 5 cells for a soldier carrying the jet pack (equipment 7, the record's flag byte +0x28) while he has an action point left, 7 for the bouncing alien (special 15), otherwise 0.
    public func jumpRange(for id: Int) -> Int {
        guard units.indices.contains(id), units[id].isAlive else { return 0 }
        if units[id].equipment.contains(Loadout.Item.jetPack), units[id].actionPoints >= 1 { return 5 }
        return rules.unitTypes[units[id].typeID]?.special == 15 ? 7 : 0
    }

    /// The cells a unit can jump to, the red zeros of the move map (`0x430ee0`, run at the end of `0x430a40` for a unit with a jump range): every cell within the range (the Euclidean distance, truncated) that is free, of terrain class 0, 1 or 8, not
    /// an action-point value 0x50...0x59, with no fire and no mine on it (the ground object state `[cell+0x10]` 1 or 2 clears the cell's flag at `0x430f5a`-`0x430f69`) and not already a cell the unit can walk to. Heights do not matter: the jump flies over everything.
    public func jumpTargets(for id: Int) -> Set<GridPoint> {
        guard jumpRange(for: id) > 0, let map = moveMap(for: id) else { return [] }
        return jumpTargets(for: id, avoiding: map)
    }

    /// The same for a move map of another budget (the computer's classes): the cells that map does not reach.
    func jumpTargets(for id: Int, avoiding map: MoveMap) -> Set<GridPoint> {
        let range = jumpRange(for: id)
        guard range > 0, let start = units[id].position else { return [] }
        var targets: Set<GridPoint> = []
        let burning = Set(fires.map(\.cell)), mined = Set(mines.map(\.cell))
        for y in max(0, start.y - range)...min(height - 1, start.y + range) {
            for x in max(0, start.x - range)...min(width - 1, start.x + range) {
                let cell = GridPoint(x, y), slot = y * width + x
                guard !map.reached[slot], map.occupant[slot] < 0, [0, 1, 8].contains(terrain[slot]), !(0x50...0x59).contains(Int(cellPoints[slot])), !burning.contains(cell), !mined.contains(cell) else { continue }
                let (dx, dy) = (x - start.x, y - start.y)
                guard Int(Double(dx * dx + dy * dy).squareRoot()) <= range else { continue }
                targets.insert(cell)
            }
        }
        return targets
    }

    /// The jump (`0x472f10`, `0x46ef50` with the flight `0x411460`): the unit lands on the cell at once as far as the rules go; all its action points go (`0x473046`), and the stage plays the flight.
    public mutating func jump(_ id: Int, to target: GridPoint, facing: Facing? = nil) throws {
        guard phase == .playing else { throw Failure.wrongPhase }
        guard units.indices.contains(id) else { throw Failure.unknownUnit(id) }
        guard units[id].isHuman, side == .human else { throw Failure.notYourUnit(id) }
        guard !inField(id) else { throw Failure.inEnergyField }
        guard let start = units[id].position, jumpTargets(for: id).contains(target) else { throw Failure.unreachable(target) }
        units[id].position = target
        units[id].acted = true
        units[id].actionPoints = 0
        // The facing byte (+0x46) is not written by `0x46ef50`, `0x411460` or the helpers they call (read): the flight only turns the *figure* to the jump's direction (`0x403aa0`, `0x4051e0`), so the unit keeps its facing for the rules.
        // *Stand-in:* the player may choose the direction to face on landing (as for a walk). The release path (`0x471b00` -> `0x472f10`) passes no facing and the mechanism the original uses is not found (open question). Chosen, it is the unit's facing for the rules and the figure.
        if let facing { units[id].facing = facing }
        happenings.append(.jumped(unit: id, from: start, to: target, facing: facing))
        wakeSeenAliens()
        var generator = SystemRandomNumberGenerator()
        triggerMines(of: id, along: [target], using: &generator)
        reactionFire(against: id, using: &generator)
        fire(.moveUnit(x: target.x, y: target.y, actionPoints: 0, unit: id))
    }
}
