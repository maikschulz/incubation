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
        case 64: return "PC_012"
        case 65...68: return "PC_\(String(format: "%03d", type - 45))"
        default: return nil
        }
    }

    public func modelName(for unit: GameState.Combatant, rules: GameRules) -> String? {
        switch unit.owner {
        case .human(let player):
            // Sergeant Bratt, the squad leader, wears the silver armour (`P1`, which has the same bodies and weapons in another picture); the other soldiers are red (`P0`).
            let family = unit.typeID == GameState.heroTypeID ? Self.heroFamily : "P\(max(0, min(3, player - 1)))"
            for candidate in ["\(family)_\(number(unit.weaponID))", "\(family)_000"] where models.contains(candidate) { return candidate }
            return nil
        case .computer:
            return alienModelName(forType: unit.typeID, rules: rules)
        default:
            return nil
        }
    }

    /// The model of a computer unit of a type (see `modelName(for:rules:)`).
    public func alienModelName(forType typeID: Int, rules: GameRules) -> String? {
        // The executable's own table (`0x42d070`: a switch on the unit type's number, the byte table at `0x42d788`, the jumps at `0x42d71c`): the types 50...60 are `PC_000`...`PC_010`, 61 (Norc'Yn) `PC_011`, 64 (Ray'Coo) `PC_012`,
        // 65...68 `PC_020`...`PC_023` (62 and 63 are Norc'Yn's two arms, parts and not units). The key letter is not it (it put the jumping Ray'Coo into the big Norc'Yn's model).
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
        let own = "\(family)_\(category)_\(parts[1])"
        if exact { return animations.contains(own) ? [own] : [] }
        let preferred = [own, "\(family)_\(category)_000"].filter { animations.contains($0) }
        let others = animations.sorted().filter { $0.hasPrefix("\(family)_\(category)_") && !preferred.contains($0) }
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
