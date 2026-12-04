import Foundation

/// What the human units can see. The original draws an alien that no soldier sees as a green spike on the floor; one in
/// sight is drawn as itself. Sight is a straight line over the cells between the two, blocked by anything standing there
/// that is taller than the line at that point.
extension GameState {
    /// How far a soldier sees, in cells. *A guess:* the data gives no sight range; a few more than the longest weapon range of
    /// the early missions.
    public static let sightRange = 14

    /// The height of the obstacle in a cell, in object units: the table of `LevelMap.objectHeights` where the cell is (still)
    /// a wall, so a door or wall the script has opened no longer blocks. Flag values (negative, or beyond any real object) count as none.
    func obstacleHeight(at point: GridPoint) -> Int {
        let index = point.y * width + point.x
        guard objectHeights.indices.contains(index), terrain[index] == 2 else { return 0 }
        let height = objectHeights[index]
        return (1...100_000).contains(height) ? height : 0
    }

    /// The height of a unit's eyes, and of the part of a target the line aims at, in object units (1,600 to the metre; the
    /// unit type's height column is in tenths of a metre).
    func eyeHeight(of unit: Combatant) -> Float { Float(rules.unitTypes[unit.typeID]?.height ?? 18) * 160 * 0.9 }
    func aimHeight(of unit: Combatant) -> Float { Float(rules.unitTypes[unit.typeID]?.height ?? 18) * 160 * 0.6 }

    /// Whether the line from `a` (eyes at `eye`) to `b` (aiming at `aim`) clears every cell between.
    func lineIsClear(from a: GridPoint, eye: Float, to b: GridPoint, aim: Float) -> Bool {
        let between = cellsBetween(a, b)
        guard !between.isEmpty else { return true }
        let steps = Float(between.count + 1)
        for (i, cell) in between.enumerated() where contains(cell) {
            let line = eye + (aim - eye) * Float(i + 1) / steps
            if Float(obstacleHeight(at: cell)) > line { return false }
        }
        return true
    }

    /// Whether `observer` can see `target`: within `sightRange` and with a clear line.
    public func canSee(_ observer: Int, _ target: Int) -> Bool {
        guard units.indices.contains(observer), units.indices.contains(target),
              let from = units[observer].position, let to = units[target].position else { return false }
        let delta = to &- from
        guard delta.x * delta.x + delta.y * delta.y <= Self.sightRange * Self.sightRange else { return false }
        return lineIsClear(from: from, eye: eyeHeight(of: units[observer]), to: to, aim: aimHeight(of: units[target]))
    }

    /// The units of the computer that no living human unit can see. Empty before the mission starts (everything is shown
    /// while the squad is being placed) and when the map has no height table.
    public var hiddenUnits: Set<Int> {
        guard phase == .playing, !objectHeights.isEmpty else { return [] }
        let watchers = units.filter { $0.isAlive && $0.isHuman && $0.position != nil }.map(\.id)
        return Set(units.filter { $0.isAlive && $0.owner == .computer && $0.position != nil }.map(\.id).filter { target in
            !watchers.contains { canSee($0, target) }
        })
    }
}
