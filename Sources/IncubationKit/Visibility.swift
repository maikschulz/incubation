import Foundation

/// What the human units can see, as the original works it out (`BuildVisibleMap` 0x4798c0, `BuildVisibleMapForUnit` 0x4794b0,
/// `CheckLineOfSightEx` 0x46c460, `SetVisibleStateForUnit` 0x479370). Each unit of the other side is *visible* (state 0),
/// *detected* (state 1, drawn as a green spike in a ring) or *hidden* (state 3, not drawn):
///
/// * a unit is visible when some soldier has a clear line to it. There is no sight range: the line is the only limit. It
///   is the executable's ray (`LineOfSight.swift`), traced in 3D between the two units' tops along two lines sampled
///   0.4 and 0.6 of a cell sideways, and is blocked when it passes a cell whose height (the cell's object word) is above it, which makes the cover value 255;
/// * otherwise a soldier with the Scan Module (equipment 0) detects it within 5 cells, and one with the Long Range
///   Scan (equipment 1) within 7, and sees it outright within 5 (the distance is the Euclidean one, truncated);
/// * every other alien is marked as detected as well, at any distance, unless a detected one stands next to it (`markedUnits`).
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

    /// Where the player's eyes and scanners are: the living soldiers on the field. The deployment cells watch nothing: the observer is a soldier
    /// (`0x4794b0`), and the hidden aliens of the first mission show only once Bratt is deployed.
    private func watchers() -> [(cell: GridPoint, eye: Int, scan: Int?, soldier: Bool)] {
        let result: [(cell: GridPoint, eye: Int, scan: Int?, soldier: Bool)] = units.filter { $0.isAlive && $0.isHuman }.compactMap { unit in
            guard let cell = unit.position else { return nil }
            let scan = unit.equipment.contains(Loadout.Item.longRangeScan) ? 7 : (unit.equipment.contains(Loadout.Item.scanModule) ? 5 : nil)
            return (cell, topHeight(of: unit), scan, true)
        }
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
        // The Norc'Yn and its two arms (types 61...63) are always visible: `BuildVisibleMap` (`0x479905`...`0x47990f`) gives every unit of another side the state 3 (hidden) except these, which get state 0.
        return Set(units.filter { $0.isAlive && $0.owner == .computer && $0.position != nil && !(61...63).contains($0.typeID) }.filter { target in
            if isSeenByLine(target, from: onField) { return false }
            // A Long Range Scan shows a unit within 5 cells outright.
            return !eyes.contains { $0.soldier && $0.scan == 7 && Self.truncatedDistance($0.cell, target.position!) <= 5 }
        }.map(\.id))
    }

    /// The unseen aliens that are marked on the floor with the green spike (state 1, *detected*; the rest stay hidden, state 3). Two rules of `0x4794b0`:
    /// * a soldier with a scanner marks the aliens within its range (5 for the Scan Module, 7 for the Long Range Scan; the loop over the units);
    /// * **then every alien that is still hidden is marked too, wherever it is** (the loop at `0x47976f`...`0x479884`, run after each soldier's scan: for each computer unit of state 3 it asks `0x479410` of the eight cells round
    ///   it, whether a unit of state 1 stands there, and only when none does makes it state 1). So there is no range: the spikes reach the far end of the room (the user's screenshot of `_C_100` shows them 8 to 10 cells away).
    ///   The one thing that thins them out is the neighbourhood: of aliens standing next to each other (diagonals too) the first one in the unit list gets the spike, the others are skipped.
    /// The loop runs for a soldier, so nothing is marked before the first one stands on the field.
    public var markedUnits: Set<Int> { markedUnits(requiringObserver: true) }

    /// `markedUnits`; the overview map's icons also want the spikes of the deployment before a soldier stands on the field (`requiringObserver: false`: the spikes of the aliens as the second loop would give them).
    public func markedUnits(requiringObserver: Bool) -> Set<Int> {
        let eyes = watchers()
        guard !requiringObserver || eyes.contains(where: { watcher in phase != .deployment || units.contains { $0.isHuman && $0.position == watcher.cell } }) else { return [] }
        let unseen = unseenUnits
        var marked = Set(unseen.filter { id in
            guard let at = units[id].position else { return false }
            return eyes.contains { watcher in
                guard let range = watcher.scan else { return false }
                return Self.truncatedDistance(watcher.cell, at) <= range
            }
        })
        for id in unseen.sorted() where !marked.contains(id) {
            guard let at = units[id].position else { continue }
            let crowded = marked.contains { other in
                guard let near = units[other].position else { return false }
                return near != at && abs(near.x - at.x) <= 1 && abs(near.y - at.y) <= 1
            }
            if !crowded { marked.insert(id) }
        }
        return marked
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

    /// What the squad makes of a unit of the computer, and the cell it stands on.
    public enum UnitSight: Equatable, Sendable {
        case seen(GridPoint, Facing), detected(GridPoint), hidden
    }

    /// The battle as the sight counts it while some of a script's platforms have yet to slide: every unit of `rides` still stands that far before the cell the state has it on.
    public func holdingBack(_ rides: [Int: GridPoint]) -> GameState {
        var then = self
        for (id, shift) in rides where then.units.indices.contains(id) { then.units[id].position = then.units[id].position.map { $0 &- shift } }
        return then
    }

    /// The sight the executable rebuilds after a slide (`0x4130e6`), with the platforms of `rides` still to come: of every unit of the computer, riders and others, as the soldiers see it from where they stand then.
    public func sight(ridesAhead rides: [Int: GridPoint]) -> [Int: UnitSight] {
        let then = holdingBack(rides)
        let unseen = then.unseenUnits, marked = then.markedUnits
        var sight: [Int: UnitSight] = [:]
        for unit in then.units where unit.owner == .computer && unit.isAlive {
            guard let cell = unit.position else { continue }
            sight[unit.id] = !unseen.contains(unit.id) ? .seen(cell, unit.facing) : marked.contains(unit.id) ? .detected(cell) : .hidden
        }
        return sight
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
