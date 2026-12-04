import Foundation

/// Which character model and animation stands for a unit. The engine keeps this table in its executable
/// (`SetCharismaInfo`); the rules here are read off the file names and shapes:
///
///   * human players 1...4 are `P0`...`P3`, and the number is the weapon the figure holds (`P0_001` carries the
///     Advanced Combat Gun); a missing weapon falls back to `_000`;
///   * the computer's aliens are `PC_<n>`, n the unit type's key letter in `Info.lcl` (A = 0);
///   * animations are `<family>_<category>_<model number>` (`S0` stand, `M0` move, `F0` fight); all human players
///     share the `P0` animations, and a missing number falls back to `000`.
public struct CharacterCatalogue: Sendable {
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
    public func modelName(for unit: GameState.Combatant, rules: GameRules) -> String? {
        switch unit.owner {
        case .human(let player):
            let family = "P\(max(0, min(3, player - 1)))"
            for candidate in ["\(family)_\(number(unit.weaponID))", "\(family)_000"] where models.contains(candidate) { return candidate }
            return nil
        case .computer:
            guard let key = rules.unitTypes[unit.typeID]?.key.uppercased().unicodeScalars.first, key.value >= 65, key.value <= 90 else { return nil }
            for candidate in ["PC_\(number(Int(key.value) - 65))", "PC_000"] where models.contains(candidate) { return candidate }
            return nil
        default:
            return nil
        }
    }

    /// The animation of a category (`S0`, `M0`, `F0`...) for a model, nil if its family has none.
    ///
    /// With `exact`, only the model's own animation counts (no fallback to `000` or another model's).
    public func animationName(model: String, category: String, exact: Bool = false) -> String? {
        let parts = model.split(separator: "_")
        guard parts.count == 2 else { return nil }
        let family = parts[0] == "P1" || parts[0] == "P2" || parts[0] == "P3" ? "P0" : String(parts[0])
        if exact { return animations.contains("\(family)_\(category)_\(parts[1])") ? "\(family)_\(category)_\(parts[1])" : nil }
        for candidate in ["\(family)_\(category)_\(parts[1])", "\(family)_\(category)_000"] where animations.contains(candidate) { return candidate }
        return animations.sorted().first { $0.hasPrefix("\(family)_\(category)_") }
    }
}

extension GameData {
    public func loadCharacterCatalogue() throws -> CharacterCatalogue {
        CharacterCatalogue(models: try characterModelNames(), animations: try characterAnimationNames())
    }
}
