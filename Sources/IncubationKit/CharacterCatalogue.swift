import Foundation

/// Which character model and animation stands for a unit. The engine keeps this table in its executable
/// (`SetCharismaInfo`); the rules here are read off the file names and shapes:
///
///   * human players 1...4 are `P0`...`P3` (red, silver, blue, gold), and the number is the weapon the figure holds (`P0_001` carries the
///     Advanced Combat Gun); a missing weapon falls back to `_000`; Sergeant Bratt (unit type 23) is silver whatever the player;
///   * the computer's aliens are `PC_<n>`, n the unit type's key letter in `Info.lcl` (A = 0);
///   * animations are `<family>_<category>_<model number>` (`S0` stand, `M0` move, `F0` fight); all human players
///     share the `P0` animations, and a missing number falls back to `000`.
public struct CharacterCatalogue: Sendable {
    /// The family of models Bratt uses: the silver soldier.
    public static let heroFamily = "P1"

    public let models: Set<String>
    public let animations: Set<String>

    public init(models: [String], animations: [String]) {
        self.models = Set(models)
        self.animations = Set(animations)
    }

    private func number(_ value: Int) -> String {
        let text = String(value)
        return String(repeating: "0", count: max(0, 3 - text.count)) + text
    }

    /// The model for a unit, nil for scenery (barrels, cases) which are plain objects.
    /// The model of a computer unit type, as the executable's switch gives it (`0x42d070`).
    public static func alienModel(forType type: Int) -> String? {
        switch type {
        case 50...60: return "PC_\(String(format: "%03d", type - 50))"
        case 61: return "PC_011"
        case 62: return "PC_ArmL_011"   // the Norc'Yn's arms are units of their own (`0x42d695`, `0x42d69c`)
        case 63: return "PC_ArmR_011"
        case 64: return "PC_012"
        case 65...68: return "PC_\(String(format: "%03d", type - 45))"
        default: return nil
        }
    }

    /// The models the executable gives some unit types whoever owns them (`0x42d070`: a switch on the type, the byte table at `0x42d788`): the ComBot `P0_020`, Dr. Reich `P5_000` (his own textures), Cpt. Rutherford `P4_000`, the Spider
    /// `PS_024`, the Scout `PS_031`, and Major Rutherford a `PR_` model by his weapon (the table at `0x42da10`; a weapon outside it gets none). nil for the other types, which the rules below handle.
    /// The model number the executable gives a weapon (the byte table at `0x42d840`, the jumps at `0x42d7d0`; read for all 48 weapons): the weapon's own number for 0...11 and 13...16, and for the others 30 -> 2, 31 -> 1, 32 -> 16 and the second modes
    /// 40 -> 7, 41 -> 6, 42 -> 8, 43 -> 9, 44 -> 11, 45 -> 10, 46 -> 13, 47 -> 14 (a mode B keeps the model of its mode A). Weapons 12, 17...29 and 33...39 have none: the routine answers 0. Human soldiers (`P0`...`P3`) and Major Rutherford (`PR`) use the same numbers.
    static let weaponModelNumbers: [Int: Int] = [0: 0, 1: 1, 2: 2, 3: 3, 4: 4, 5: 5, 6: 6, 7: 7, 8: 8, 9: 9, 10: 10, 11: 11, 13: 13, 14: 14, 15: 15, 16: 16,
                                                 30: 2, 31: 1, 32: 16, 40: 7, 41: 6, 42: 8, 43: 9, 44: 11, 45: 10, 46: 13, 47: 14]

    static func fixedModel(forType type: Int, weapon: Int) -> (name: String?, fixed: Bool) {
        switch type {
        case 20: return ("P0_020", true)
        case 21: return ("P5_000", true)
        case 22: return ("P4_000", true)
        case 24: return ("PS_024", true)
        case 25: return ("PS_031", true)
        case 26:
            return (weaponModelNumbers[weapon].map { String(format: "PR_%03d", $0) }, true)
        default: return (nil, false)
        }
    }

    /// The standing animation number of a soldier's model (the executable's namer `0x42ddf0`, run for every weapon): the models 3, 5, 6, 8...11 and 15 stand as their own number, 13 as 8 and 14 as 10, and 0, 1, 2, 4, 7 and 16 as `000`. The ComBot's
    /// `P0_020` (unit type 20, the namer's own case) stands as 20: a soldier's pose twists its skeleton. The executable
    /// never names `P0_S0_001`, `_002`, `_004` or `_007` (those files are not used; the last two drive bones the models lack). Mode B weapons (40...47) follow their mode A's model.
    public static let humanStandNumbers: [Int: Int] = [0: 0, 1: 0, 2: 0, 3: 3, 4: 0, 5: 5, 6: 6, 7: 0, 8: 8, 9: 9, 10: 10, 11: 11, 13: 8, 14: 10, 15: 15, 16: 0, 20: 20]

    public func modelName(for unit: GameState.Combatant, rules: GameRules) -> String? {
        switch unit.owner {
        case .human, .computer:
            let fixed = Self.fixedModel(forType: unit.typeID, weapon: unit.weaponID)
            if fixed.fixed { return fixed.name.flatMap { models.contains($0) ? $0 : nil } }
            // The model is the type's (`0x42d070` switches on the unit type): an alien the Mega Laser's second mode took over stays an alien in the squad.
            if case .human = unit.owner, let alien = Self.alienModel(forType: unit.typeID), models.contains(alien) { return alien }
        default: break
        }
        switch unit.owner {
        case .human(let player):
            // Sergeant Bratt, the squad leader, wears the silver armour (`P1`, which has the same bodies and weapons in another picture); the other soldiers are red (`P0`).
            let family = unit.typeID == GameState.heroTypeID ? Self.heroFamily : "P\(max(0, min(3, player - 1)))"
            // The executable's table (`weaponModelNumbers`): a second mode (the Flame Thrower's 40) has no model of its own, it is the first mode's (7). A weapon the table lacks gets the plain model here (the executable's routine answers 0 for it; what its caller does then was not read).
            let modelNumber = Self.weaponModelNumbers[unit.weaponID] ?? 0
            for candidate in ["\(family)_\(number(modelNumber))", "\(family)_000"] where models.contains(candidate) { return candidate }
            return nil
        case .computer:
            return alienModelName(forType: unit.typeID, rules: rules)
        default:
            return nil
        }
    }

    /// The model a unit type the script inserts later will have, for loading it in advance: the type's own (`fixedModel`) with its default weapon, else the alien table's.
    public func scriptedModelName(forType typeID: Int, rules: GameRules) -> String? {
        let fixed = Self.fixedModel(forType: typeID, weapon: rules.unitTypes[typeID]?.defaultWeapon ?? 0)
        if fixed.fixed { return fixed.name.flatMap { models.contains($0) ? $0 : nil } }
        return alienModelName(forType: typeID, rules: rules)
    }

    /// The model of a computer unit of a type (see `modelName(for:rules:)`).
    public func alienModelName(forType typeID: Int, rules: GameRules) -> String? {
        // The executable's own table (`0x42d070`: a switch on the unit type's number, the byte table at `0x42d788`, the jumps at `0x42d71c`): the types 50...60 are `PC_000`...`PC_010`, 61 (Norc'Yn) `PC_011`, 64 (Ray'Coo) `PC_012`,
        // 65...68 `PC_020`...`PC_023` 62 and 63 (Norc'Yn's two arms, units of their own) `PC_ArmL_011` and `PC_ArmR_011`. The key letter is not it (it put the jumping Ray'Coo into the big Norc'Yn's model).
        if let name = Self.alienModel(forType: typeID), models.contains(name) { return name }
        guard let key = rules.unitTypes[typeID]?.key.uppercased().unicodeScalars.first, key.value >= 65, key.value <= 90 else { return nil }
        for candidate in ["PC_\(number(Int(key.value) - 65))", "PC_000"] where models.contains(candidate) { return candidate }
        return nil
    }

    /// The animations that may play for a model in a category (`S0`, `M0`, `F0`...), best first: the model's
    /// own, the family's `000`, then any of the family's. All human players share the `P0` animations.
    public func animationNames(model: String, category: String, exact: Bool = false) -> [String] {
        let parts = model.split(separator: "_")
        guard parts.count == 2 else { return [] }
        let family = parts[0] == "P1" || parts[0] == "P2" || parts[0] == "P3" ? "P0" : String(parts[0])
        var number = String(parts[1])
        if family == "P0", category == "S0", let model = Int(number) { number = String(format: "%03d", Self.humanStandNumbers[model] ?? 0) }
        // Cpt. Rutherford (type 22, `P4_000`) has no `S0` file: the namer (`0x42ddf0`) stands him with `P4_S1_000`.
        if family == "P4", category == "S0", !exact { return animations.contains("P4_S1_000") ? ["P4_S1_000"] : [] }
        let own = "\(family)_\(category)_\(number)"
        if exact { return animations.contains(own) ? [own] : [] }
        let preferred = [own, "\(family)_\(category)_000"].filter { animations.contains($0) }
        let others = animations.sorted().filter { $0.hasPrefix("\(family)_\(category)_") && !preferred.contains($0) }
        // A family with no animation of the category walks and fights as the soldiers do: the executable's name routines (`0x42da46` for the walk, `0x42e220` for the fight) fall through to `P0_M0_000` / `P0_F0_000` for the unit types
        // they have no case of their own for (Dr. Reich, type 21, `P5_000`, has only his standing `P5_S0_000`: without this he slid across the floor).
        if preferred.isEmpty, others.isEmpty, family != "P0", category != "S0" {
            return ["P0_\(category)_000"].filter { animations.contains($0) }
        }
        return preferred + others
    }

    /// The first animation of a category by `animationNames`, whether or not it fits the model.
    public func animationName(model: String, category: String, exact: Bool = false) -> String? {
        animationNames(model: model, category: category, exact: exact).first
    }
}

extension CharacterAnimation {
    /// Whether the animation suits a model. A few files (the standing animations of `P0_004` and `P0_007`, the
    /// blow of `P0_F1_002`) were made for a skeleton with `Dummy01`...`Dummy03` bones the model does not have;
    /// they rotate the body parts directly and twist the model when applied. Other bones a model lacks (some
    /// models have fewer arm bones, the pennant is `Banner` here and `Wimpel` there) are harmless: their
    /// tracks move nothing.
    public func fits(_ model: CharacterModel) -> Bool {
        !tracks.contains { $0.bone.hasPrefix("Dummy") && model.nodeIndex(named: $0.bone) == nil }
    }
}

extension GameData {
    /// The best animation of a category that fits the model (see `CharacterAnimation.fits`), loaded.
    public func loadCharacterAnimation(for model: CharacterModel, named modelName: String, category: String, in catalogue: CharacterCatalogue, exact: Bool = false) -> CharacterAnimation? {
        for name in catalogue.animationNames(model: modelName, category: category, exact: exact) {
            if let animation = try? loadCharacterAnimation(name), animation.fits(model) { return animation }
        }
        return nil
    }

    public func loadCharacterCatalogue() throws -> CharacterCatalogue {
        CharacterCatalogue(models: try characterModelNames(), animations: try characterAnimationNames())
    }
}
