import Foundation

/// The player's squad between missions: which unit types, what each carries and the equipment points to spend on them.
///
/// *Assumed:* the original's campaign state (the starting roster, its skills and points) is not in the data, so a new campaign starts with
/// the default squad of the first mission, the slice's standard loadouts and `startingPoints` to spend. Costs are the data's (`SetWeaponInfo`,
/// `SetEquipInfo`); the skill and tech-level limits on what a unit may carry are not applied.
public struct Roster: Sendable, Equatable {
    public static let startingPoints = 150
    /// Most pieces of equipment one soldier carries (a guess).
    public static let equipmentSlots = 4

    public var types: [Int]
    public var loadouts: [Loadout]
    public var points: Int

    public init(squad: [Int], points: Int = Roster.startingPoints) {
        types = squad
        loadouts = squad.indices.map { Loadout.standard(forSlot: $0) }
        self.points = points
    }

    /// Weapons a soldier can be given: the human ones (ids 0-16, the ones with a picture in `uweapons.LIB`).
    public static func weaponIDs(_ rules: GameRules) -> [Int] { rules.weapons.keys.filter { $0 <= 16 }.sorted() }
    /// Equipment a soldier can carry (the entries with tech level 99 are the aliens' own).
    public static func equipmentIDs(_ rules: GameRules) -> [Int] { rules.equipment.filter { $0.value.techLevel < 99 }.keys.sorted() }

    public func weapon(of slot: Int, rules: GameRules) -> Int { loadouts[slot].weapon ?? rules.unitTypes[types[slot]]?.defaultWeapon ?? 0 }

    /// Buys `id` for the soldier: a weapon replaces the one carried (its cost comes back), equipment is added. False when it cannot be
    /// afforded or carried.
    public mutating func buyWeapon(_ id: Int, slot: Int, rules: GameRules) -> Bool {
        guard let new = rules.weapons[id], slot < loadouts.count else { return false }
        let old = rules.weapons[weapon(of: slot, rules: rules)]?.cost ?? 0
        guard id != weapon(of: slot, rules: rules), points + old >= new.cost else { return false }
        points += old - new.cost
        loadouts[slot].weapon = id
        return true
    }

    public mutating func buyEquipment(_ id: Int, slot: Int, rules: GameRules) -> Bool {
        guard let item = rules.equipment[id], slot < loadouts.count, !loadouts[slot].equipment.contains(id),
              loadouts[slot].equipment.count < Self.equipmentSlots, points >= item.cost else { return false }
        points -= item.cost
        loadouts[slot].equipment.append(id)
        return true
    }

    /// Gives the equipment back for its cost.
    public mutating func sellEquipment(_ id: Int, slot: Int, rules: GameRules) -> Bool {
        guard slot < loadouts.count, let index = loadouts[slot].equipment.firstIndex(of: id) else { return false }
        points += rules.equipment[id]?.cost ?? 0
        loadouts[slot].equipment.remove(at: index)
        return true
    }
}
