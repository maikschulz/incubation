import Foundation

/// The behaviour of the special units (`0x46f210 (unit, other, kind)`, read: a switch on `kind` over the unit type's special byte), as far as this game's units reach it.
///
/// **Kind 4, special 9: the Squee'Coo (type 57) turns into a Squee'Ther.** The hit dispatcher (`0x40da1d`...`0x40da52`) walks the cells the damage routine marked and calls it for every unit on a cell marked 0x5c (*hit, left alive, with damage*), the attacker as
/// the second argument. A unit of special 9 whose hit points are now **5 or fewer** (`0x46f282`), hit by a unit whose weapon (`[attacker + 0x3f]`) is of type 1, 2 or 4 (`0x46f292`...`0x46f2ad`), is taken off the map (`0x4779c0`, no kill or loss counted) and a
/// Squee'Ther (type 54, `0x36`, player 0xff) is made on the same cell (`0x479cf0`, its own facing 0, the exact cell) that **keeps the old unit's group** (`+0x4e`); the squad's sight is made again (`0x4798c0`).
///
/// **Kind 5, special 6: the Tr'Yn (type 58: `_C_151` and `_C_179` start with two, `_C_133`'s script drops one through the roof) brings forth Dec'Thers.** At the start of its side's turn (`0x4759d1`) it makes three units of type 52 (`0x34`, its owner, no name, no group) two cells from itself, by its facing
/// code (`+0x46`, table `0x46f7b8`; `0x46f5d9`...`0x46f741`). The creator puts each on the cell or, if that is taken, a free cell beside it, or makes none.
extension GameState {
    /// The type the Tr'Yn brings forth (`0x46f73e`: `push 0x34`).
    public static let decTherTypeID = 52

    /// The three cells, relative to the Tr'Yn's, by its engine facing code. Most lie behind it; facing 1 (west) and 3 (east) put them in front, as the table has it.
    static let broodCells: [[GridPoint]] = [
        [GridPoint(-1, -2), GridPoint(0, -2), GridPoint(1, -2)],     // 0 north
        [GridPoint(-2, 1), GridPoint(-2, 0), GridPoint(-2, -1)],     // 1 west
        [GridPoint(-1, 2), GridPoint(0, 2), GridPoint(1, 2)],        // 2 south
        [GridPoint(2, 1), GridPoint(2, 0), GridPoint(2, -1)],        // 3 east
        [GridPoint(-2, 1), GridPoint(-1, 2), GridPoint(0, 2)],       // 4 south-east
        [GridPoint(2, -1), GridPoint(1, -2), GridPoint(0, -2)],      // 5 north-west
        [GridPoint(-2, -1), GridPoint(-1, -2), GridPoint(0, -2)],    // 6 north-east
        [GridPoint(2, 1), GridPoint(1, 2), GridPoint(0, 2)],         // 7 south-west
    ]

    /// `0x46f210 (unit, 0, 5)` for special 6.
    mutating func bringForth(from mother: Int) {
        guard units[mother].isAlive, rules.unitTypes[units[mother].typeID]?.special == 6, let cell = units[mother].position,
              let code = Facing.engineOrder.firstIndex(of: units[mother].facing) else { return }
        let player = units[mother].owner == .computer ? 255 : 0
        for offset in Self.broodCells[code] {
            insertUnit(player: player, typeID: Self.decTherTypeID, name: "", at: cell &+ offset, facing: .north, group: 0)
        }
    }

    /// The type the Squee'Coo turns into (`0x46f33a`: `push 0x36`).
    public static let squeeTherTypeID = 54

    /// Called with the units a shot hit and left alive with damage (the cells marked 0x5c), after its results are made. Returns nothing: the new units appear as the executable's creator makes them (`insertUnit`, with its `appeared`).
    mutating func transformSpecials(survivors: [Int], attacker: Int) {
        guard units.indices.contains(attacker), let weapon = rules.weapons[units[attacker].weaponID], [1, 2, 4].contains(weapon.type) else { return }
        for victim in survivors where units.indices.contains(victim) {
            guard units[victim].isAlive, units[victim].hitPoints <= 5, rules.unitTypes[units[victim].typeID]?.special == 9, let cell = units[victim].position else { continue }
            let group = units[victim].group
            units[victim].position = nil
            units[victim].hitPoints = 0        // taken off the map (`0x4779c0`)
            countedDeaths.insert(victim)      // neither a kill nor a loss
            happenings.append(.transformed(unit: victim, cell: cell))
            insertUnit(player: 255, typeID: Self.squeeTherTypeID, name: "", at: cell, facing: .north, group: group, forced: true)
        }
    }
}
