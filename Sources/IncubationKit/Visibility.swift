import Foundation

/// What the human units can see, as the original works it out (`BuildVisibleMap` 0x4798c0, `BuildVisibleMapForUnit` 0x4794b0,
/// `CheckLineOfSightEx` 0x46c460, `SetVisibleStateForUnit` 0x479370). Each unit of the other side is *visible* (state 0),
/// *detected* (state 1, drawn as a green spike in a ring) or *hidden* (state 3, not drawn):
///
/// * a unit is visible when some soldier has a clear line to it. There is no sight range: the line is the only limit. It
///   is the executable's ray (`LineOfSight.swift`), traced in 3D between the two units' tops along two lines sampled
///   0.4 and 0.6 of a cell sideways, and is blocked when it passes a cell whose height (the cell's object word) is above it, which makes the cover value 255;
/// * otherwise a soldier with the Scan Module (equipment 0) detects it within 5 cells, and one with the Long Range Scan
///   (equipment 1) within 7, and sees it outright within 5 (the distance is the Euclidean one, truncated);
/// * everything else stays hidden.
///
/// A computer unit that waits (order 5, 6 or 8) wakes, with its whole group, when it becomes visible by line of sight.
extension GameState {
    /// The height of the obstacle in a cell, in object units: the cell's object word, which the original's line-of-sight test
    /// compares with the height of the ray at every cell (`0x46c720`); `SetHeight` rewrites it. Flag values (negative, or beyond
    /// any real object) count as none.
    func obstacleHeight(at point: GridPoint) -> Int {
        let index = point.y * width + point.x
        guard objectHeights.indices.contains(index) else { return 0 }
        let height = objectHeights[index]
        return (1...100_000).contains(height) ? height : 0
    }

    /// Whether the squad's line from `a` to `b` is clear of the terrain (`0x4794b0`, `0x46c460` with the two rays): both ends at the top of their unit (`0x47ad70`, the height byte x 160) on their cell's height; a unit in
    /// the way (254) does not hide anything, only the terrain (255) does, and one of the two rays being clear is enough.
    func lineIsClear(from a: GridPoint, top observer: Int, to b: GridPoint, target: Combatant) -> Bool {
        lineCover(from: a, z1: observer + floorHeight(at: a), to: b, z2: topHeight(of: target) + floorHeight(at: b), single: false) < 255
    }

    /// The cells a line passes (for diagnostics).
    public func debugCellsBetween(_ a: GridPoint, _ b: GridPoint) -> [GridPoint] { cellsBetween(a, b) }

    /// The truncated Euclidean distance the original uses for its ranges (`0x44ae10`).
    static func truncatedDistance(_ a: GridPoint, _ b: GridPoint) -> Int {
        let d = a &- b
        return Int(Double(d.x * d.x + d.y * d.y).squareRoot())
    }

    /// Where the player's eyes and scanners are: the living soldiers, and while the squad is being placed the deployment cells
    /// (the markers show on the deployment screen before anyone stands there; *assumed* to carry the Long Range Scan, as the
    /// first mission's 8 markers of 13 need a range of 7).
    private func watchers() -> [(cell: GridPoint, eye: Int, scan: Int?, soldier: Bool)] {
        var result: [(cell: GridPoint, eye: Int, scan: Int?, soldier: Bool)] = units.filter { $0.isAlive && $0.isHuman }.compactMap { unit in
            guard let cell = unit.position else { return nil }
            let scan = unit.equipment.contains(Loadout.Item.longRangeScan) ? 7 : (unit.equipment.contains(Loadout.Item.scanModule) ? 5 : nil)
            return (cell, topHeight(of: unit), scan, true)
        }
        // The placement cells only mark aliens (within 7) before anyone stands there; they never show one outright.
        if phase == .deployment { result += deploymentCells.map { ($0, 18 * 160, 7, false) } }
        return result
    }

    private func isSeenByLine(_ target: Combatant, from watchers: [(cell: GridPoint, eye: Int, scan: Int?, soldier: Bool)]) -> Bool {
        guard let to = target.position else { return false }
        return watchers.contains { lineIsClear(from: $0.cell, top: $0.eye, to: to, target: target) }
    }

    /// Whether `observer` has a clear line to `target`.
    public func canSee(_ observer: Int, _ target: Int) -> Bool {
        guard units.indices.contains(observer), units.indices.contains(target), let from = units[observer].position,
              let to = units[target].position else { return false }
        return lineIsClear(from: from, top: topHeight(of: units[observer]), to: to, target: units[target])
    }

    /// The units of the computer that nobody on the player's side can see: they are not drawn as themselves. Empty once the
    /// mission is over and when the map has no height table.
    public var unseenUnits: Set<Int> {
        guard objectHeights.isEmpty == false else { return [] }
        if case .finished = phase { return [] }
        let eyes = watchers()
        // Only soldiers on the field see by line; before anyone is placed everything is unseen.
        let onField = eyes.filter { watcher in phase != .deployment || units.contains { $0.isHuman && $0.position == watcher.cell } }
        return Set(units.filter { $0.isAlive && $0.owner == .computer && $0.position != nil }.filter { target in
            if isSeenByLine(target, from: onField) { return false }
            // A Long Range Scan shows a unit within 5 cells outright.
            return !eyes.contains { $0.soldier && $0.scan == 7 && Self.truncatedDistance($0.cell, target.position!) <= 5 }
        }.map(\.id))
    }

    /// The unseen aliens a scanner picks up: they are marked on the floor, the rest are not shown.
    public var markedUnits: Set<Int> {
        let eyes = watchers()
        return Set(unseenUnits.filter { id in
            guard let at = units[id].position else { return false }
            return eyes.contains { watcher in
                guard let range = watcher.scan else { return false }
                return Self.truncatedDistance(watcher.cell, at) <= range
            }
        })
    }

    /// Whether the squad would see a unit of the computer standing on `cell` (the executable asks this of the cell it leaves and the cell it enters, `0x4794b0`): a clear line from a soldier, or a Long Range Scan within 5 cells.
    public func isSeen(_ unit: Int, at cell: GridPoint) -> Bool {
        guard units.indices.contains(unit), objectHeights.isEmpty == false else { return false }
        var probe = units[unit]
        probe.position = cell
        let eyes = watchers()
        if isSeenByLine(probe, from: eyes) { return true }
        return eyes.contains { $0.soldier && $0.scan == 7 && Self.truncatedDistance($0.cell, cell) <= 5 }
    }

    /// Wakes the aliens that wait to be seen: when a soldier has a clear line to one, its whole group (the computer units with
    /// the same group number) takes up its alert order and acts from now on (`0x47a810`).
    mutating func wakeSeenAliens() {
        guard !objectHeights.isEmpty, phase == .playing else { return }
        let eyes = watchers()
        let seen = units.filter { $0.isAlive && $0.owner == .computer && !$0.awake && $0.position != nil && isSeenByLine($0, from: eyes) }
        for unit in seen { wake(group: unit.group) }
    }

    mutating func wake(group: Int) {
        // `0x47a810` copies the alert order over the order of every unit of the group.
        for index in units.indices where units[index].isAlive && units[index].owner == .computer && units[index].group == group {
            units[index].orders.order = units[index].orders.alertOrder
            units[index].orders.arg = units[index].orders.alertArg
        }
    }
}
