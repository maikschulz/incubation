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

    /// How far from the squad an alien is marked on the floor, in cells. From the first mission's deployment screen, which shows
    /// green markers for 8 of the 13 aliens: measured from the deployment cells, the eight nearest lie within 8.2 cells (the
    /// farthest of them 8.5 from the cell nearest to it) and the other five at 8.6 or more, so the range is about 8.5.
    public static let markerRange = 8.5

    /// Where the player's eyes are: the living soldiers.
    func observers() -> [(cell: GridPoint, eye: Float)] {
        units.filter { $0.isAlive && $0.isHuman }.compactMap { unit in unit.position.map { ($0, eyeHeight(of: unit)) } }
    }

    /// The cells the markers are measured from: the soldiers, and while the squad is being placed the deployment cells (the
    /// markers show on that screen before anyone stands there).
    func markerOrigins() -> [GridPoint] {
        observers().map(\.cell) + (phase == .deployment ? deploymentCells : [])
    }

    /// Whether `observer` can see `target`: within `sightRange` and with a clear line.
    public func canSee(_ observer: Int, _ target: Int) -> Bool {
        guard units.indices.contains(observer), units.indices.contains(target),
              let from = units[observer].position, let to = units[target].position else { return false }
        return sees(from: from, eye: eyeHeight(of: units[observer]), target: units[target], at: to)
    }

    private func sees(from: GridPoint, eye: Float, target: Combatant, at to: GridPoint) -> Bool {
        let delta = to &- from
        guard delta.x * delta.x + delta.y * delta.y <= Self.sightRange * Self.sightRange else { return false }
        return lineIsClear(from: from, eye: eye, to: to, aim: aimHeight(of: target))
    }

    /// The units of the computer that nobody on the player's side can see: they are not drawn as themselves. Empty once the
    /// mission is over and when the map has no height table.
    public var unseenUnits: Set<Int> {
        guard objectHeights.isEmpty == false else { return [] }
        if case .finished = phase { return [] }
        let eyes = observers()
        return Set(units.filter { $0.isAlive && $0.owner == .computer && $0.position != nil }.filter { target in
            !eyes.contains { sees(from: $0.cell, eye: $0.eye, target: target, at: target.position!) }
        }.map(\.id))
    }

    /// The unseen aliens near enough to a soldier to be marked on the floor (a green spike in a ring); the rest are not shown.
    public var markedUnits: Set<Int> {
        let origins = markerOrigins()
        return Set(unseenUnits.filter { id in
            guard let at = units[id].position else { return false }
            return origins.contains { origin in
                let d = at &- origin
                return Double(d.x * d.x + d.y * d.y).squareRoot() <= Self.markerRange
            }
        })
    }
}
