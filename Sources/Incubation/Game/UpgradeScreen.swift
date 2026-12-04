import Foundation
import IncubationKit

/// "Build squad" (`Menu_b.lcl` "UpGrade", `plate_6.bmp`): pick a soldier, browse the weapons or the equipment in the six slots of the middle
/// column, see the item turning on the right (`Libs/Items/item_w<n>.LIB`, `item_e<n>.LIB`) with its figures, and buy it with equipment points.
@MainActor
final class UpgradeScreen {
    enum Mode { case weapons, equipment }

    var roster: Roster
    let rules: GameRules
    let assets: GameAssets
    private(set) var slot = 0
    private(set) var mode = Mode.weapons
    private(set) var offset = 0
    private(set) var selected: Int?
    private(set) var notice = ""
    /// The highest tech level of what may be bought (an instant-action setting; a campaign has no limit here).
    private let techLevel: Int

    /// Another window the player asked for ("Select Unit" opens the recruit window, the info icon the item list).
    enum Request { case recruit, itemList }
    private var request: Request?
    func takeRequest() -> Request? { defer { request = nil }; return request }

    init(roster: Roster, rules: GameRules, assets: GameAssets, techLevel: Int = 98) {
        self.roster = roster
        self.rules = rules
        self.assets = assets
        self.techLevel = techLevel
        selected = Roster.weaponIDs(rules, techLevel: techLevel).first
    }

    private var items: [Int] { mode == .weapons ? Roster.weaponIDs(rules, techLevel: techLevel) : Roster.equipmentIDs(rules, techLevel: techLevel) }
    private static let slotRect = (x: 328, y: 105, width: 57, height: 40, pitch: 42)
    private static let visibleSlots = 6

    private func owns(_ id: Int) -> Bool {
        mode == .weapons ? roster.weapon(of: slot, rules: rules) == id : roster.loadouts[slot].equipment.contains(id)
    }

    // MARK: Drawing

    func draw(on canvas: Canvas, now: Double, painter: ScreenPainter) {
        if let image = assets.image("Graphics/GUI/plate_6.bmp") { canvas.draw(image) } else { canvas.clear() }
        let item = selected
        let weapon = mode == .weapons ? item.flatMap { rules.weapons[$0] } : nil
        var overrides: [Int: String] = [
            1: String(roster.points), 8: itemName(item), 20: "", 3003: roster.name(of: slot, rules: rules),
            12: weapon.map { "\($0.rangeMin)-\($0.rangeMax)" } ?? "", 14: weapon.map { "\($0.accuracy)%" } ?? "",
            17: weapon.map { String($0.damage) } ?? "", 19: weapon.map { String($0.actionPoints) } ?? "",
            2: "", 3: "",
        ]
        if mode == .equipment { for id in [11, 13, 16, 18] { overrides[id] = "" } }
        let owned = item.map(owns) ?? false
        // "Buy Item" and "Undo" share a place: buy what is not carried, take back what is.
        painter.draw(screen: "UpGrade", script: "b", texts: "b", on: canvas, overrides: overrides,
                     hiding: [5, owned ? 0 : 18, mode == .weapons && owned ? 18 : -1])
        guard let small = assets.font(0), let large = assets.font(1) else { return }

        // The soldier on the left: his picture and what he carries.
        if let (library, palette) = assets.library("uicons") {
            canvas.draw(library.sprites[11], palette: palette, x: 150, y: 150)
            canvas.draw(library.sprites[26], palette: palette, x: 160, y: 146)
        }
        var y = 150
        canvas.draw(text: "\(rules.weapons[roster.weapon(of: slot, rules: rules)]?.name ?? "-")", font: large, x: 70, y: 270, style: .bright)
        for id in roster.loadouts[slot].equipment {
            canvas.draw(text: rules.equipment[id]?.name ?? "", font: small, x: 70, y: y + 130 + 0, style: .normal)
            y += 14
        }
        // The six slots.
        let list = items
        for row in 0..<Self.visibleSlots where offset + row < list.count {
            let id = list[offset + row]
            let top = Self.slotRect.y + Self.slotRect.pitch * row
            if id == item { canvas.fill(x: Self.slotRect.x - 2, y: top - 1, width: Self.slotRect.width + 4, height: 2, RGBA8(r: 120, g: 230, b: 90)); canvas.fill(x: Self.slotRect.x - 2, y: top + Self.slotRect.height - 1, width: Self.slotRect.width + 4, height: 2, RGBA8(r: 120, g: 230, b: 90)) }
            let picture = mode == .weapons ? "uweapons" : "uequip"
            let sprite = mode == .weapons ? id : (rules.equipment[id]?.icon ?? id)
            if let (library, palette) = assets.library(picture), sprite < library.sprites.count {
                let s = library.sprites[sprite]
                canvas.draw(s, palette: palette, x: Self.slotRect.x + (Self.slotRect.width - s.width) / 2, y: top + (Self.slotRect.height - s.height) / 2)
            }
            if owns(id) { canvas.fill(x: Self.slotRect.x + 2, y: top + 2, width: 5, height: 5, RGBA8(r: 255, g: 230, b: 60)) }
        }
        // The turning item on the right.
        if let item {
            let name = mode == .weapons ? "Items/item_w\(item)" : "Items/item_e\(item)"
            if let (library, palette) = assets.library(name), !library.sprites.isEmpty {
                let frame = library.sprites[Int(now * 12) % library.sprites.count]
                canvas.draw(frame, palette: palette, x: 400 + (186 - frame.width) / 2, y: 135 + (127 - frame.height) / 2)
            }
            let cost = mode == .weapons ? rules.weapons[item]?.cost : rules.equipment[item]?.cost
            canvas.draw(text: "\(cost ?? 0)", font: small, x: 523, y: 290, style: .normal)
            // What the soldier would have to learn to carry it: 12 skill points a level (BuyWeapon / BuyEquipment).
            let need = mode == .weapons ? rules.weapons[item]?.requirement : rules.equipment[item]?.requirement
            canvas.draw(text: String(need.map { roster.skillCost($0, slot: slot) } ?? 0), font: small, x: 523, y: 305, style: .normal)
        }
        // Arrows for the lists.
        drawArrow(on: canvas, x: 570, y: 227, up: true)
        drawArrow(on: canvas, x: 570, y: 240, up: false)
        drawArrow(on: canvas, x: 68, y: 227, up: true)
        drawArrow(on: canvas, x: 68, y: 240, up: false)
        if let (library, palette) = assets.library("buttons"), 44 < library.sprites.count { canvas.draw(library.sprites[44], palette: palette, x: 570, y: 350) }
        if !notice.isEmpty { canvas.draw(text: notice, font: small, x: 320, y: 360, align: .center, style: .amber) }
        canvas.draw(text: "\(slot + 1)/\(roster.types.count)", font: small, x: 90, y: 232)
        canvas.draw(text: String(roster.skillPoints[slot]), font: small, x: 310, y: 349, style: .bright)
        let skills = roster.skills[slot]
        canvas.draw(text: "CON \(skills.condition)  LW \(skills.lightWeapon)  HW \(skills.heavyWeapon)  TS \(skills.technical)  MS \(skills.medical)  LS \(skills.leadership)",
                    font: small, x: 70, y: 330, style: .normal)
    }

    private func drawArrow(on canvas: Canvas, x: Int, y: Int, up: Bool) {
        for i in 0..<5 {
            let half = up ? i : 4 - i
            canvas.fill(x: x + 6 - half, y: y + i, width: half * 2 + 1, height: 1, RGBA8(r: 120, g: 230, b: 90))
        }
    }

    private func itemName(_ id: Int?) -> String {
        guard let id else { return "" }
        return (mode == .weapons ? rules.weapons[id]?.name : rules.equipment[id]?.name) ?? ""
    }

    // MARK: Input

    /// Returns true when the player leaves the screen.
    func click(x: Int, y: Int) -> Bool {
        notice = ""
        let list = items
        if x >= Self.slotRect.x, x < Self.slotRect.x + Self.slotRect.width, y >= Self.slotRect.y {
            let row = (y - Self.slotRect.y) / Self.slotRect.pitch
            if row < Self.visibleSlots, offset + row < list.count { selected = list[offset + row] }
            return false
        }
        func inside(_ rx: Int, _ ry: Int, _ w: Int = 20, _ h: Int = 13) -> Bool { x >= rx - 4 && x < rx + w && y >= ry && y < ry + h }
        if inside(570, 227) { offset = max(0, offset - 1); return false }
        if inside(570, 240) { offset = min(max(0, list.count - Self.visibleSlots), offset + 1); return false }
        if inside(68, 227) { changeUnit(-1); return false }
        if inside(68, 240) { changeUnit(1); return false }
        if inside(570, 350, 24, 24) { request = .itemList; return false }
        let script = assets.script("b")["UpGrade"]
        for element in script {
            guard case .button(let id, _, _, _, let bx, let by, let width) = element else { continue }
            let size = ScreenPainter.buttonSize(width: width)
            guard x >= bx, x < bx + size.width, y >= by, y < by + size.height else { continue }
            switch id {
            case 19: return true
            case 4: request = .recruit
            case 10: mode = .weapons; offset = 0; selected = Roster.weaponIDs(rules, techLevel: techLevel).first
            case 11: mode = .equipment; offset = 0; selected = Roster.equipmentIDs(rules, techLevel: techLevel).first
            case 0, 18: act()
            default: break
            }
            return false
        }
        return false
    }

    private func changeUnit(_ step: Int) {
        slot = (slot + step + roster.types.count) % roster.types.count
    }

    /// Buy Item / Undo.
    private func act() {
        guard let item = selected else { return }
        switch mode {
        case .weapons:
            if !owns(item), !roster.buyWeapon(item, slot: slot, rules: rules) {
                notice = rules.weapons[item].map { roster.skillCost($0.requirement, slot: slot) > roster.skillPoints[slot] } == true ? "Not enough skill points" : "Not enough equipment points"
            }
        case .equipment:
            if owns(item) { _ = roster.sellEquipment(item, slot: slot, rules: rules) } else if !roster.buyEquipment(item, slot: slot, rules: rules) {
                notice = rules.equipment[item].map { roster.skillCost($0.requirement, slot: slot) > roster.skillPoints[slot] } == true ? "Not enough skill points"
                    : roster.loadouts[slot].equipment.count >= Roster.equipmentSlots ? "No room for more equipment" : "Not enough equipment points"
            }
        }
    }
}
