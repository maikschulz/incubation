/// Which cell a pointer position means (`0x406d70`, called for every click, hover and placement through `0x41d960`). The executable casts no ray at the scenery: of the cells whose record carries an overlay mark or has a unit on it,
/// it takes the one whose floor point is drawn nearest the pointer, so a cell behind a house is picked like any other.
public enum CellPicker {
    /// The nearest point by the sum of the two pixel distances (both under 1,500); of equals the first wins.
    public static func nearest(x: Int, y: Int, among points: [(cell: GridPoint, x: Int, y: Int)]) -> GridPoint? {
        var best: (cell: GridPoint, distance: Int)?
        for point in points {
            let (dx, dy) = (abs(x - point.x), abs(y - point.y))
            guard dx < 1500, dy < 1500, dx + dy < best?.distance ?? Int.max else { continue }
            best = (point.cell, dx + dy)
        }
        return best?.cell
    }
}

extension GameState {
    /// The cells the pointer can land on, in the order of the cell array (row by row): those with a unit on them, the placement field while the squad is placed, and the selected soldier's marks (move numbers, jump cells, the cells of
    /// a weapon that acts on a cell; the reticles all stand on units). `marks` is false while something moves and the soldier's marks are not there.
    public func pointerCells(selected: Int?, marks: Bool = true) -> [GridPoint] {
        var cells: Set<GridPoint> = []
        for unit in units where unit.isAlive {
            guard let at = unit.position else { continue }
            cells.insert(at)
            // A large unit's number is in the eight cells round its own too.
            if isLarge(unit) { cells.formUnion(MoveMap.eight.map { at &+ $0 }.filter { contains($0) }) }
        }
        if phase == .deployment { cells.formUnion(deploymentCells) }
        if marks, phase == .playing, let selected, units.indices.contains(selected), units[selected].isHuman {
            cells.formUnion(reachableCells(for: selected).keys)
            cells.formUnion(jumpTargets(for: selected))
            cells.formUnion(placementTargets(for: selected))
            cells.formUnion(flameTargets(for: selected))
        }
        return cells.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
    }
}
