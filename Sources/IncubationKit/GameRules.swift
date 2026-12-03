import Foundation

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
        /// An id of `GameRules.weaponNames`.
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

    public let terrainClasses: [Int: TerrainClass]
    public let unitTypes: [Int: UnitType]
    public let weaponNames: [Int: String]
    public let equipmentNames: [Int: String]

    public init(script: String) {
        var terrain: [Int: TerrainClass] = [:]
        var units: [Int: UnitType] = [:]
        var weapons: [Int: String] = [:]
        var equipment: [Int: String] = [:]

        for statement in LCLScript.statements(in: script) {
            switch statement.name {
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
            case "SetWeaponInfo":
                if let id = statement.number(at: 0), let name = statement.text(at: 1) { weapons[id] = name }
            case "SetEquipInfo":
                if let id = statement.number(at: 0), let name = statement.text(at: 1) { equipment[id] = name }
            default:
                break
            }
        }
        terrainClasses = terrain
        unitTypes = units
        weaponNames = weapons
        equipmentNames = equipment
    }
}

extension GameData {
    /// The game's data tables from `DATA/Info.lcl`.
    public func loadRules() throws -> GameRules {
        GameRules(script: LCLScript.decode(try data(for: "DATA/Info.lcl")))
    }
}
