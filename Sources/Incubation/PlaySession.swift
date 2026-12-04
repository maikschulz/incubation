import IncubationKit
import Metal
import simd

/// One mission being played in the viewer: the game state, the static battlefield, and what the player has
/// selected. The state and the rules live in `GameState`; this class turns clicks and keys into calls on it
/// and keeps the overlay mesh (units, reachable cells) up to date.
@MainActor
final class PlaySession {
    private(set) var state: GameState
    let field: GPUMesh
    private(set) var overlay: GPUMesh?
    private(set) var selected: Int?
    private(set) var message = ""
    private let objects: ObjectLibrary?
    private let renderer: SceneRenderer

    init(mapPath: String, data: GameData, renderer: SceneRenderer) throws {
        let built = try SceneLoader.battlefield(mapPath, from: data, staticOnly: true)
        self.renderer = renderer
        self.field = try renderer.upload(built.mesh, textures: built.textures)
        self.objects = try? data.loadObjectLibrary(worldSet: built.map.worldSet)
        self.state = GameState(map: built.map, rules: try data.loadRules(), script: try? data.loadMissionScript(forMap: mapPath))
        selected = state.squad.first?.id
        refresh()
    }

    var meshes: [GPUMesh] { [field] + (overlay.map { [$0] } ?? []) }

    private func refresh() {
        overlay = try? renderer.upload(Battlefield.overlay(state: state, selected: selected, objects: objects))
    }

    // MARK: Text

    var headline: String {
        let name = selected.map { state.units[$0].name } ?? "no unit"
        let text: String
        switch state.phase {
        case .deployment:
            let placed = state.squad.filter { $0.position != nil }.count
            text = "Deployment \(placed)/\(state.squad.count): click a red cell to place \(name) · Q/E turn · N next unit · Return starts"
        case .finished(let outcome):
            text = outcome == .won
                ? "Mission accomplished\(state.nextMission.map { " — next: \($0)" } ?? "")"
                : "Mission failed — the squad is lost"
        case .playing:
            if let selected {
                let unit = state.units[selected]
                let targets = state.units.compactMap { target -> String? in
                    guard target.isAlive, !target.isHuman, let preview = state.attackPreview(attacker: selected, target: target.id) else { return nil }
                    return "\(target.name) \(preview.hitChance)%"
                }
                let aim = targets.isEmpty ? "" : " · click a yellow target to fire (\(targets.joined(separator: ", ")))"
                let weapon = state.rules.weapons[unit.weaponID]
                let gear = "\(weapon?.name ?? "?") \(unit.ammunition == 255 ? "∞" : String(unit.ammunition)) · armour \(unit.frontArmour)/\(unit.rearArmour)"
                    + (unit.defending ? " · defending" : "")
                let use = state.usableCell(for: selected) != nil ? " · U uses the object ahead" : ""
                text = "Turn \(state.turn): \(unit.name) AP \(unit.actionPoints)/\(unit.maxActionPoints) HP \(unit.hitPoints)/\(unit.maxHitPoints) · \(gear) · click a pale cell to move\(aim)\(use) · Q/E turn · D defend · R rest · P pill · H heal · N next · Return ends turn"
            } else {
                text = "Turn \(state.turn): click a unit · Return ends turn"
            }
        }
        return message.isEmpty ? text : "\(text)  [\(message)]"
    }

    // MARK: Input

    /// A click on a map cell (nil: outside the map).
    func click(cell: GridPoint?) {
        message = ""
        defer { refresh() }
        guard let cell, state.contains(cell) else { selected = nil; return }

        if let unit = state.unit(at: cell), unit.isHuman {
            selected = unit.id
            return
        }
        do {
            switch state.phase {
            case .deployment:
                guard state.deploymentCells.contains(cell) else { message = "units go on the red cells"; return }
                let target = selected.flatMap { state.units[$0].isHuman ? $0 : nil } ?? state.squad.first { $0.position == nil }?.id
                guard let target else { return }
                try state.place(target, at: cell)
                selected = state.squad.first { $0.position == nil }?.id ?? target
            case .finished:
                return
            case .playing:
                guard let selected else { return }
                if let target = state.unit(at: cell) {
                    var generator = SystemRandomNumberGenerator()
                    let result = try state.attack(selected, target: target.id, using: &generator)
                    message = result.hit
                        ? "\(result.hitChance)%: hit, \(result.damage) damage\(result.defenderKilled ? ", \(target.name) killed" : "")"
                        : "\(result.hitChance)%: missed"
                } else {
                    try state.move(selected, to: cell)
                }
            }
        } catch {
            message = "\(error)"
        }
    }

    /// D, R, P, H: defense mode, rest, take a stimulant, first aid.
    func act(_ action: (inout GameState, Int) throws -> Void, done: String) {
        guard let selected else { return }
        do {
            try action(&state, selected)
            message = done
        } catch {
            message = "\(error)"
        }
        refresh()
    }

    func defend() { act({ try $0.defend($1) }, done: "defense mode on") }
    func rest() { act({ try $0.rest($1) }, done: "resting") }
    func stimulant() { act({ try $0.takeStimulant($1) }, done: "stimulant taken") }
    func heal() { act({ try $0.heal($1) }, done: "healed") }

    /// U: use the object in front of the selected unit.
    func use() {
        guard let selected else { return }
        message = ""
        do {
            try state.use(selected)
            message = "used"
        } catch {
            message = "\(error)"
        }
        refresh()
    }

    func nextUnit() {
        let squad = state.squad.map(\.id)
        guard !squad.isEmpty else { return }
        let index = selected.flatMap { squad.firstIndex(of: $0) }.map { ($0 + 1) % squad.count } ?? 0
        selected = squad[index]
        message = ""
        refresh()
    }

    func rotate(by steps: Int) {
        guard let selected else { return }
        message = ""
        try? state.turn(selected, to: state.units[selected].facing.turned(by: steps))
        refresh()
    }

    /// Return: begin the mission once the squad is placed, otherwise end the turn.
    func confirm() {
        message = ""
        do {
            let logged = state.eventLog.count
            switch state.phase {
            case .deployment: try state.startMission()
            case .playing: try state.endTurn()
            case .finished: break
            }
            let news = state.eventLog[logged...]
            if !news.isEmpty { message = news.suffix(3).joined(separator: "; ") + (news.count > 3 ? " …" : "") }
        } catch {
            message = "\(error)"
        }
        refresh()
    }
}
