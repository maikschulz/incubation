import Foundation

/// The six action buttons of the unit panel (two rows of three, `ui.LIB`): which of them the selected unit is offered. The executable draws the panel in `0x472330`, which asks `0x472570 (column, row)` for each
/// of the six places: the answer is the button's picture, or -1 and the plate's empty mold. `0x472120` gives the places: the first row defend, first aid, change weapon; the second stimulant, rest, use.
public enum ActionButton: CaseIterable, Sendable {
    case defend, heal, weaponMode, stimulant, rest, use
}

extension GameState {
    /// Whether the unit is offered a button (`0x472570`). Read from the code, case by case:
    ///   * defend (`0x4753e0`): at least 2 action points, no weapon status, ammunition, not already in defence, and a weapon whose record allows defence (`+0x32` bit 0, `Weapon.allowsDefence`; the weapon *type* is not what the exe tests);
    ///   * first aid (`0x47b4c0`, then at least 1 action point): a medic kit (`0x4753c0`: `+0x31` large, `+0x30` small), and a patient: the unit in front when it is of the same side and below its hit points' maximum
    ///     (`0x475240`), otherwise the unit itself when it is hurt;
    ///   * change weapon (`0x475430`): the weapon has another mode, the unit has the action points the other mode costs (record `+0x3c`) and the ammunition it asks for (record `+0x41`, `SetWeaponInfo2`'s second number; the unit's `+0x3d` must be at least that);
    ///   * stimulant (`+0x58` the size of the stimulant it carries, neither none nor used), at least 1 action point;
    ///   * rest (`+0x39` clear: the unit has not acted, and a species other than 3);
    ///   * use (a species other than 3 and at least 1 action point): the cell in front is one the unit can use (`0x47a530`, `0x47b410`: the doors, levers, boxes and, with an explosion pack, an entry point), or holds a barrel, a case or a block that
    ///     can be pushed (`0x47b250`, see `Pushing.swift`), or a mine (`0x47b480`: the cell record's byte `+0x10` is 2).
    public func isOffered(_ button: ActionButton, to id: Int) -> Bool {
        guard units.indices.contains(id), units[id].isAlive else { return false }
        let unit = units[id]
        let species = rules.unitTypes[unit.typeID]?.species
        switch button {
        case .defend:
            guard unit.actionPoints >= 2, unit.weaponStatus == 0, unit.ammunition > 0, !unit.defending else { return false }
            return rules.weapons[unit.weaponID]?.allowsDefence == true
        case .heal:
            guard unit.actionPoints >= 1,
                  unit.equipment.contains(Loadout.Item.largeMedicKit) || unit.equipment.contains(Loadout.Item.smallMedicKit) else { return false }
            if let position = unit.position, let front = self.unit(at: position &+ unit.facing.delta), front.isAlive, front.owner == unit.owner, front.hitPoints < front.maxHitPoints { return true }
            return unit.hitPoints < unit.maxHitPoints
        case .weaponMode:
            guard canToggleWeapon(id), let to = rules.weaponToggles[unit.weaponID], let other = rules.weapons[to] else { return false }
            return unit.actionPoints >= other.actionPoints && unit.ammunition >= (rules.weaponModeAmmunition[to] ?? 0)
        case .stimulant:
            return unit.actionPoints > 0 && (unit.equipment.contains(Loadout.Item.heavyStimulant) || unit.equipment.contains(Loadout.Item.lightStimulant))
        case .rest:
            return !unit.acted && species != 3
        case .use:
            guard species != 3, unit.actionPoints > 0 else { return false }
            if usableCell(for: id) != nil { return true }
            guard let position = unit.position else { return false }
            let front = position &+ unit.facing.delta
            // `0x47b250` (a barrel, a case or a block that can be pushed) and `0x47b480` (a mine in the cell in front).
            return canPush(from: front, facing: unit.facing) || mines.contains { $0.cell == front }
        }
    }
}
