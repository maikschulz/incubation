import Foundation

/// The six skill categories of a unit, in the game's order. Units have a level in each, and every
/// weapon and piece of equipment requires a minimum level in some of them.
public struct Skills: Sendable, Equatable, Codable {
    /// "Battle fitness" (`CON`, condition in the source).
    public var condition: Int
    /// Light weapon proficiency (`LW`).
    public var lightWeapon: Int
    /// Heavy weapon proficiency (`HW`).
    public var heavyWeapon: Int
    /// Technical ability (`TS`).
    public var technical: Int
    /// Medical skills (`MS`).
    public var medical: Int
    /// Leadership skills (`LS`).
    public var leadership: Int

    public init(condition: Int = 0, lightWeapon: Int = 0, heavyWeapon: Int = 0, technical: Int = 0, medical: Int = 0, leadership: Int = 0) {
        self.condition = condition
        self.lightWeapon = lightWeapon
        self.heavyWeapon = heavyWeapon
        self.technical = technical
        self.medical = medical
        self.leadership = leadership
    }

    /// Sum of all six levels, which is the "Skills" number the manual prints next to each item.
    public var total: Int { condition + lightWeapon + heavyWeapon + technical + medical + leadership }

    /// True when every level here is at least the matching level in `requirement`.
    public func satisfies(_ requirement: Skills) -> Bool {
        condition >= requirement.condition && lightWeapon >= requirement.lightWeapon && heavyWeapon >= requirement.heavyWeapon
            && technical >= requirement.technical && medical >= requirement.medical && leadership >= requirement.leadership
    }
}

/// The game's data tables, read from `DATA/Info.lcl`: terrain classes, unit types, weapons, equipment.
/// This is the game's own definition file, so names and numbers here are authoritative.
public struct GameRules: Sendable, Equatable {
    /// What a map cell's terrain class number means (`SetCtrlMapInfo`).
    public struct TerrainClass: Sendable, Equatable {
        public let id: Int
        public let type: Int
        /// Movement delay; the shipped data uses 255 for the classes nothing can enter.
        public let delay: Int
        /// Cover in percent (255 for walls).
        public let cover: Int
        public let name: String
    }

    /// A kind of unit (`SetUnitInfo`). Columns follow the header in `Info.lcl`.
    public struct UnitType: Sendable, Equatable {
        public let id: Int
        public let name: String
        /// The 3D model, `*.3DI`.
        public let modelFile: String
        /// 0...3 human player, 252 destroyable equipment, 254 invalid, 255 computer.
        public let player: Int
        public let movementPoints: Int
        public let hitPoints: Int
        public let firePoints: Int
        public let frontArmour: Int
        public let rearArmour: Int
        /// An id of `GameRules.weapons`.
        public let defaultWeapon: Int
        /// Special behaviour; the codes are listed in `Info.lcl` (2 = regenerates, 14 = cannot move, ...).
        public let special: Int
        /// 0 human, 1 alien, 2 unorganic, 3 mech.
        public let species: Int
        /// Experience granted for killing it.
        public let experience: Int
        /// 0 normal, 1 large (needs weapons with range 2).
        public let size: Int
        public let height: Int
        public let key: String
    }

    /// A weapon (`SetWeaponInfo`). The columns are positional in the file; the order here was worked
    /// out from the file's header comment and checked against the weapons handbook (cost, range,
    /// accuracy, damage, action points and ammunition all agree for the weapons it lists).
    public struct Weapon: Sendable, Equatable {
        public let id: Int
        public let name: String
        public let rangeMin: Int
        public let rangeMax: Int
        /// Accuracy in percent as printed in the handbook.
        public let accuracy: Int
        public let damage: Int
        public let defenseModifier: Int
        /// Skill levels needed to carry it (`LW.HW.TS.CON` in the file).
        public let requirement: Skills
        public let actionPoints: Int
        /// 0 nature, 1 projectile, 2 explosive, 3 energy, 4 steel.
        public let type: Int
        public let techLevel: Int
        public let ammunition: Int
        public let heat: Int
        /// Cost in equipment points.
        public let cost: Int
        public let special: Int
        /// For special 1: the weapon this turns into in close combat.
        public let parameter: Int

        /// Whether the weapon can be held in defence: bit 0 of the record's byte `+0x32`, the fifth number of `SetWeaponInfo` (the file's "Def" column; this struct's `defenseModifier`), which `0x4753e0` tests (`and 1`).
        /// Odd for weapons 0-4, 6, 10, 14, 16 and 29; not for the Heavy Machine Gun (5) nor the second mode of the Rapid Fire Machine Gun (41), although those are projectile weapons.
        public var allowsDefence: Bool { defenseModifier & 1 == 1 }

        /// The same weapon with another damage (the share of it an area shot passes on to a unit beside the aim).
        func damaging(_ damage: Int) -> Weapon {
            Weapon(id: id, name: name, rangeMin: rangeMin, rangeMax: rangeMax, accuracy: accuracy, damage: damage, defenseModifier: defenseModifier, requirement: requirement, actionPoints: actionPoints,
                   type: type, techLevel: techLevel, ammunition: ammunition, heat: heat, cost: cost, special: special, parameter: parameter)
        }
    }

    /// A piece of equipment (`SetEquipInfo`), including armour, stimulants and medic kits.
    /// Cost and skill requirements agree with the manual's "Costs 50 Skills 2" lines.
    public struct Equipment: Sendable, Equatable {
        public let id: Int
        public let name: String
        /// Cost in equipment points.
        public let cost: Int
        public let requirement: Skills
        public let techLevel: Int
        public let key: String
        public let icon: Int
    }

    public let terrainClasses: [Int: TerrainClass]
    public let unitTypes: [Int: UnitType]
    public let weapons: [Int: Weapon]
    public let equipment: [Int: Equipment]
    /// The sound a weapon makes: the name of a file in `Waves/` without `.wav`, from `SetWeaponInfo2 (id, "W_LCG_0", ...)`.
    public let weaponSounds: [Int: String]
    /// The loudness of a sound by its number, in percent (`SetVolumeCtrl`, read by `0x437480`: 20 decibels less for every 100 below 100).
    public let soundVolumes: [Int: Int]
    /// The weapon a unit's weapon-mode button switches to (the first number after the sound in `SetWeaponInfo2`, the "Weapon Toggle" column; `0x47a8c0` copies it into the unit's weapon byte): 6 and 41, 7 and 40, 8 and 42, 9 and 43, 10 and 45, 11 and 44, 13 and 46, 14 and 47
    /// switch to each other, every other weapon to itself. A weapon of 20 or more (the second modes) goes back to the one it toggles to when the next turn begins (`0x478320`).
    public let weaponToggles: [Int: Int]
    /// The ammunition a weapon's mode asks for before the weapon-mode button offers it (record byte `+0x41`, the second number after the toggle in `SetWeaponInfo2`: 1 for most, 2 for 40 and 41, 3 for 44).
    /// `0x475430` is the only reader found: the unit's ammunition byte must be at least this much (255, no limit, always is). The shot itself still takes one (`0x46c2b7`).
    public let weaponModeAmmunition: [Int: Int]
    /// The picture of a weapon in `uweapons.LIB` (the third number after the sound in `SetWeaponInfo2`, record byte `+0x42`, read by the unit panel at `0x474354`): the second modes use their first mode's (40 the flame
    /// thrower's 7, 41 the machine gun's 6, 45 and 47 the lasers' 10 and 14).
    public let weaponPictures: [Int: Int]

    public init(script: String) {
        var terrain: [Int: TerrainClass] = [:]
        var units: [Int: UnitType] = [:]
        var weapons: [Int: Weapon] = [:]
        var equipment: [Int: Equipment] = [:]
        var sounds: [Int: String] = [:]
        var toggles: [Int: Int] = [:]
        var modeAmmunition: [Int: Int] = [:]
        var pictures: [Int: Int] = [:]
        var volumes: [Int: Int] = [:]

        for statement in LCLScript.statements(in: script) {
            switch statement.name {
            case "SetVolumeCtrl":
                if let entry = statement.number(at: 0), let percent = statement.number(at: 1) { volumes[entry] = percent }
            case "SetCtrlMapInfo":
                // index, type, delay, cover, name
                if let id = statement.number(at: 0), let type = statement.number(at: 1), let delay = statement.number(at: 2),
                   let cover = statement.number(at: 3), let name = statement.text(at: 4) {
                    terrain[id] = TerrainClass(id: id, type: type, delay: delay, cover: cover, name: name)
                }
            case "SetUnitInfo":
                // id, name, model, then twelve numbers, then the key letter
                let n = statement.arguments.dropFirst(3).prefix(12).compactMap { argument -> Int? in
                    if case .number(let value) = argument { value } else { nil }
                }
                if let id = statement.number(at: 0), let name = statement.text(at: 1), let model = statement.text(at: 2), n.count == 12 {
                    units[id] = UnitType(
                        id: id, name: name, modelFile: model, player: n[0], movementPoints: n[1], hitPoints: n[2],
                        firePoints: n[3], frontArmour: n[4], rearArmour: n[5], defaultWeapon: n[6], special: n[7],
                        species: n[8], experience: n[9], size: n[10], height: n[11], key: statement.text(at: 15) ?? "")
                }
            case "SetWeaponInfo2":
                if let id = statement.number(at: 0), let name = statement.text(at: 1) { sounds[id] = name; if let toggle = statement.number(at: 2) { toggles[id] = toggle }; if let need = statement.number(at: 3) { modeAmmunition[id] = need }; if let picture = statement.number(at: 4) { pictures[id] = picture } }
            case "SetWeaponInfo":
                // id, name, range min, range max, accuracy, damage, defense modifier, LW, HW, TS, CON,
                // action points, type, tech level, ammunition, heat, cost, special, parameter
                let n = statement.arguments.dropFirst(2).compactMap { argument -> Int? in
                    if case .number(let value) = argument { value } else { nil }
                }
                if let id = statement.number(at: 0), let name = statement.text(at: 1), n.count == 17 {
                    weapons[id] = Weapon(
                        id: id, name: name, rangeMin: n[0], rangeMax: n[1], accuracy: n[2], damage: n[3], defenseModifier: n[4],
                        requirement: Skills(condition: n[8], lightWeapon: n[5], heavyWeapon: n[6], technical: n[7]),
                        actionPoints: n[9], type: n[10], techLevel: n[11], ammunition: n[12], heat: n[13], cost: n[14],
                        special: n[15], parameter: n[16])
                }
            case "SetEquipInfo":
                // id, name, cost, CON, LW, HW, TS, MS, LS, tech level, key, icon
                let n = statement.arguments.dropFirst(2).compactMap { argument -> Int? in
                    if case .number(let value) = argument { value } else { nil }
                }
                if let id = statement.number(at: 0), let name = statement.text(at: 1), n.count == 9 {
                    equipment[id] = Equipment(
                        id: id, name: name, cost: n[0],
                        requirement: Skills(condition: n[1], lightWeapon: n[2], heavyWeapon: n[3], technical: n[4], medical: n[5], leadership: n[6]),
                        techLevel: n[7], key: statement.text(at: 10) ?? "", icon: n[8])
                }
            default:
                break
            }
        }
        terrainClasses = terrain
        unitTypes = units
        self.weapons = weapons
        self.equipment = equipment
        self.weaponSounds = sounds
        self.weaponToggles = toggles
        self.weaponModeAmmunition = modeAmmunition
        self.weaponPictures = pictures
        self.soundVolumes = volumes
    }
}

extension GameData {
    /// The game's data tables from `DATA/Info.lcl`.
    public func loadRules() throws -> GameRules {
        GameRules(script: LCLScript.decode(try data(for: "DATA/Info.lcl")))
    }
}
