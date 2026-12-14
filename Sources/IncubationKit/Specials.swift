import Foundation

/// The behaviour of the special units (`0x46f210 (unit, other, kind)`, read: a switch on `kind` over the unit type's special byte), as far as this game's units reach it.
///
/// **Kind 4, special 9: the Squee'Coo (type 57) turns into a Squee'Ther.** The hit dispatcher (`0x40da1d`...`0x40da52`) walks the cells the damage routine marked and calls it for every unit on a cell marked 0x5c (*hit, left alive, with damage*), the attacker as
/// the second argument. A unit of special 9 whose hit points are now **5 or fewer** (`0x46f282`), hit by a unit whose weapon (`[attacker + 0x3f]`) is of type 1, 2 or 4 (`0x46f292`...`0x46f2ad`), is taken off the map (`0x4779c0`, no kill or loss counted) and a
/// Squee'Ther (type 54, `0x36`, player 0xff) is made on the same cell (`0x479cf0`, its own facing 0, the exact cell) that **keeps the old unit's group** (`+0x4e`); the squad's sight is made again (`0x4798c0`).
extension GameState {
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
