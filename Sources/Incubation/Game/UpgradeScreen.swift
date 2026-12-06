import Foundation
import IncubationKit

/// The upgrade menu (`Menu_b.lcl` `UpGrade`, `plate_6.bmp`), laid out after a screenshot of the real one: the soldier turning in the left window with his portrait, name,
/// weapon and armour below; the six skills in the middle column; the item turning in the right window (`Libs/Items/item_w<n>.LIB`, `item_e<n>.LIB` hold its frames) with its
/// cost in equipment points and skill points, which the arrows step through. "Buy Item" shows only when the soldier can have the item, "Undo" when he carries it.
@MainActor
final class UpgradeScreen {
    enum Mode { case weapons, equipment }

    var roster: Roster
    let rules: GameRules
    let assets: GameAssets
    private(set) var slot = 0
    private(set) var mode = Mode.weapons
    private(set) var selected: Int?
    private(set) var notice = ""
    /// The tech levels of what is on offer.
    private let tech: ClosedRange<Int>
    private var figure: FigureView?
    private var figureKey = ""
    private let renderer: SceneRenderer?

    /// Another window the player asked for: "Select Unit" opens the Unit Menu, "Select Weapon" and "Select Equipment" the item list (of weapons or of equipment; the list's own button toggles).
    enum Request: Equatable { case recruit, unitMenu, itemList(weapons: Bool) }
    private var request: Request?
    func takeRequest() -> Request? { defer { request = nil }; return request }

    /// The info button (`UpGrade` icon 16): the right window shows the item's text from the data base instead of the turning item, and for a weapon its range, accuracy, damage and action points (a screenshot of the real one).
    private(set) var showsText = false

    /// The item's frames a second: the menu loop (`0x4543a0`) is held to 25 passes a second (`0x47f2e0(10, 25)`) and the item shows frame `counter / 2`, the counter rising once a pass (`0x454679`-`0x454731`).
    static let itemFramesPerSecond = 12.5

    /// Where the pointer is, for the tooltips that follow it.
    private var pointer: (x: Int, y: Int)?
    func hover(x: Int, y: Int) { pointer = (x, y) }

    /// The tooltips of the window (`Txtmod_b` 160-173), the pointer tests of the executable's upgrade-menu loop (`0x454760`: `text = 160 + index`, a later test overriding an earlier one; the bounds are exclusive there and inclusive here).
    /// The skill icons are one area split in six rows 42 high (`(y - 105) / 42`).
    static let tooltipAreas: [(x: Int, y: Int, width: Int, height: Int, text: Int)] = [
        (71, 151, 259, 126, 173),    // the unit
        (64, 91, 67, 60, 168),       // the soldier's plate
        (64, 273, 108, 79, 169),     // his weapon
        (173, 273, 59, 75, 170),
        (239, 279, 31, 46, 171),     // the badge
        (271, 279, 43, 81, 172),
        (406, 94, 161, 269, 167),    // the item
        (67, 56, 515, 23, 166),      // the squad's figures at the top
        (336, 106, 37, 41, 160), (336, 147, 37, 42, 161), (336, 189, 37, 42, 162), (336, 231, 37, 42, 163), (336, 273, 37, 42, 164), (336, 315, 37, 28, 165),
    ]

    init(roster: Roster, rules: GameRules, assets: GameAssets, renderer: SceneRenderer? = nil, tech: ClosedRange<Int> = 0...98) {
        self.roster = roster
        self.rules = rules
        self.assets = assets
        self.renderer = renderer
        self.tech = tech
        selected = Roster.weaponIDs(rules, tech: tech).first
    }

    private var items: [Int] { mode == .weapons ? Roster.weaponIDs(rules, tech: tech) : Roster.equipmentIDs(rules, tech: tech) }

    /// False for a squad of nobody (the second campaign starts without a pool): the menu then shows only the points.
    private var hasUnit: Bool { roster.types.indices.contains(slot) }

    private func owns(_ id: Int) -> Bool {
        guard hasUnit else { return false }
        return mode == .weapons ? roster.weapon(of: slot, rules: rules) == id : roster.loadouts[slot].equipment.contains(id)
    }

    private var requirement: Skills? {
        guard let selected else { return nil }
        return mode == .weapons ? rules.weapons[selected]?.requirement : rules.equipment[selected]?.requirement
    }

    private var skillCost: Int { !hasUnit ? 0 : requirement.map { roster.skillCost($0, slot: slot) } ?? 0 }
    private var cost: Int { selected.map { (mode == .weapons ? rules.weapons[$0]?.cost : rules.equipment[$0]?.cost) ?? 0 } ?? 0 }

    /// Whether Buy Item would work now.
    private var canBuy: Bool {
        guard hasUnit, let selected, !owns(selected), roster.skillPoints[slot] >= skillCost else { return false }
        if mode == .weapons { return roster.points + (rules.weapons[roster.weapon(of: slot, rules: rules)]?.cost ?? 0) >= cost }
        return roster.points >= cost && roster.loadouts[slot].equipment.count < Roster.equipmentSlots
    }

    // MARK: Drawing

    func draw(on canvas: Canvas, now: Double, painter: ScreenPainter, data: GameData? = nil) {
        if let image = assets.image("Graphics/GUI/plate_6.bmp") { canvas.draw(image) } else { canvas.clear() }
        let owned = selected.map(owns) ?? false
        // Buy Item (0) only when it can be bought, Undo (18) only for carried equipment: they share a place.
        // Commend Unit (5) only while the soldier can be commended (the executable destroys the gadget otherwise, `0x45837a`...`0x45842a`).
        var hiding: Set<Int> = hasUnit && roster.canCommend(slot: slot) ? [] : [5]
        if !canBuy { hiding.insert(0) }
        if !(owned && mode == .equipment) { hiding.insert(18) }
        var overrides: [Int: String] = [
            1: String(roster.points), 3: String(roster.record.commendations), 8: "", 20: roster.name(of: slot, rules: rules), 9: assets.textModule("b")[121] ?? "",
            16: "", 17: "", 18: "", 19: "", 2: assets.textModule("b")[108] ?? "",
        ]
        // The statistics (texts 11-14 and 16-19 of the script) belong to the info view of a weapon.
        let shownWeapon = mode == .weapons ? selected.flatMap { rules.weapons[$0] } : nil
        let stats: [Int: String] = showsText && shownWeapon != nil
            ? [12: "\(shownWeapon!.rangeMin)-\(shownWeapon!.rangeMax)", 14: "\(shownWeapon!.accuracy)%", 17: String(shownWeapon!.damage), 19: String(shownWeapon!.actionPoints)] : [:]
        for id in [11, 12, 13, 14, 16, 17, 18, 19] { overrides[id] = stats.isEmpty ? "" : stats[id] ?? assets.textModule("b")[[11: 123, 13: 125, 16: 127, 18: 129][id] ?? 0] ?? "" }
        painter.draw(screen: "UpGrade", script: "b", texts: "b", on: canvas, overrides: overrides, hiding: hiding.union([3000 + 3]))
        guard let small = assets.font(0), let large = assets.font(1) else { return }
        let rules = self.rules
        guard hasUnit else { drawArrows(on: canvas); return }

        // The soldier turning in the left window.
        let weapon = roster.weapon(of: slot, rules: rules)
        let family = roster.types.indices.contains(slot) && roster.types[slot] == GameState.heroTypeID ? CharacterCatalogue.heroFamily : "P0"
        let banner = roster.loadouts.indices.contains(slot) && roster.loadouts[slot].equipment.contains(Loadout.Item.banner)
        let key = "\(slot) \(weapon) \(family) \(banner)"
        if let renderer, figureKey != key || figure == nil, let data = data ?? Optional(assets.data) {
            figure = FigureView(weapon: weapon, family: family, banner: banner, data: data, renderer: renderer)
            figureKey = key
        }
        if let bytes = figure?.render(now: now, width: 250, height: 127) { canvas.draw(bgra: bytes, width: 250, height: 127, x: 62, y: 132) }

        // Portrait: his plate with the soldier on it, fire points and hit points.
        if let (icons, palette) = assets.library("uicons2") {
            canvas.draw(icons.sprites[11], palette: palette, x: 64, y: 118)
            canvas.draw(icons.sprites[12], palette: palette, x: 78, y: 96)
            let type = rules.unitTypes[roster.types[slot]]
            canvas.draw(text: "\(max(3, roster.experience(of: slot) / 12))", font: small, x: 124, y: 98, style: .amber)   // the fire points he starts with (`0x475120`: experience / 12, at least 3)
            canvas.draw(text: "\(type?.hitPoints ?? 0)/\(type?.hitPoints ?? 0)", font: small, x: 70, y: 142, style: .bright)

            // The weapon and what it does: action points, damage, ammunition.
            let weaponID = roster.weapon(of: slot, rules: rules)
            if let weapon = rules.weapons[weaponID] {
                canvas.draw(text: weapon.name, font: small, x: 123, y: 274, align: .center, style: .bright)
                // `uicons.LIB` 7 (the battle panel's frame; `uicons2.LIB` 7 lacks the bars) includes the two ammunition bars at its bottom right.
                if let (frames, framePalette) = assets.library("uicons"), frames.sprites.indices.contains(7) { canvas.draw(frames.sprites[7], palette: framePalette, x: 90, y: 289) }
                else { canvas.draw(icons.sprites[7], palette: palette, x: 90, y: 289) }
                if let (guns, gunPalette) = assets.library("uweapons"), weaponID < guns.sprites.count {
                    let gun = guns.sprites[weaponID]
                    canvas.draw(gun, palette: gunPalette, x: 92 + max(0, (36 - gun.width) / 2), y: 292)
                }
                // A weapon with a second mode shows its two lamps, A lit (`uicons.LIB` 25; 24 is B lit), left of the action points (a screenshot of the real menu).
                if let other = rules.weaponToggles[weaponID], other != weaponID, let (lamps, lampPalette) = assets.library("uicons"), lamps.sprites.indices.contains(25) {
                    canvas.draw(lamps.sprites[25], palette: lampPalette, x: 63, y: 313)
                }
                canvas.draw(text: String(weapon.actionPoints), font: small, x: 98, y: 316, style: .bright)
                canvas.draw(text: String(weapon.damage), font: small, x: 123, y: 316, style: .bright)
                let ammunition = weapon.ammunition == 255 ? "-" : "\(roster.loadouts[slot].equipment.contains(Loadout.Item.ammoPack) ? weapon.ammunition * 2 : weapon.ammunition)"
                let ammunitionText = "\(ammunition)/\(ammunition)"
                canvas.draw(text: ammunitionText, font: small, x: 162 - Canvas.width(of: ammunitionText, font: small), y: 316, style: .bright)
            }
            // The armour of what he wears, and the gauge.
            let worn = GameState.armour(for: roster.loadouts[slot].equipment)
            canvas.draw(icons.sprites[17], palette: palette, x: 236, y: 289)
            canvas.draw(text: String(worn.front), font: small, x: 247, y: 293, align: .center, style: .bright)   // in the middle of the badge (measured on a zoomed picture)
            canvas.drawGauge(assets: assets, x: 276, y: 280, experience: roster.experience(of: slot), skillLevels: roster.skillPoints[slot], commendations: roster.commendations(of: slot))

            // The six skills with their levels (`Txtmod_b` 160-165 name them).
            let levels = [roster.skills[slot].condition, roster.skills[slot].lightWeapon, roster.skills[slot].heavyWeapon, roster.skills[slot].technical,
                          roster.skills[slot].medical, roster.skills[slot].leadership]
            let need = requirement.map { [$0.condition, $0.lightWeapon, $0.heavyWeapon, $0.technical, $0.medical, $0.leadership] } ?? [0, 0, 0, 0, 0, 0]
            for index in 0..<6 {
                let top = 105 + 42 * index
                let icon = icons.sprites[index]
                canvas.draw(icon, palette: palette, x: 328 + (57 - icon.width) / 2, y: top + (34 - icon.height) / 2)
                // One pip a level; a skill the item asks more of than he has shows the missing ones in red.
                let have = levels[index], missing = max(0, need[index] - have)
                // The pips are small round lamps: green (`uicons.LIB` 19, 4x4) for a level he has, red (`uicons2.LIB` 10) for one he lacks (a screenshot of the real menu: a row centred under the icon, none at level 0).
                let count = have + missing
                if count > 0, let (greens, greenPalette) = assets.library("uicons"), greens.sprites.indices.contains(19) {
                    let width = count * 6 - 2
                    for pip in 0..<count {
                        let lamp = pip < have ? greens.sprites[19] : icons.sprites[10]
                        canvas.draw(lamp, palette: pip < have ? greenPalette : palette, x: 328 + (57 - width) / 2 + pip * 6, y: top + 36)
                    }
                }
            }
        }

        // The item turning in the right window, its name (red when he cannot have it), and its cost.
        if let item = selected {
            let name = (mode == .weapons ? rules.weapons[item]?.name : rules.equipment[item]?.name) ?? ""
            canvas.draw(text: name, font: large, x: 500, y: 110, align: .center, style: canBuy || owned ? .bright : .red)
            if showsText {
                // The data base's text (`Info/Data.txt`: weapons `A2`... in the order of the list, equipment by the key letter and `1`): a line each, `@` ending the short ones.
                let tag = mode == .weapons ? (Roster.weaponIDs(rules).firstIndex(of: item).map { String(UnicodeScalar(UInt8(65 + $0))) + "2" } ?? "*2")
                                           : ((rules.equipment[item]?.key.uppercased()).map { $0 + "1" } ?? "*1")
                var y = 148
                for line in assets.dataTexts[tag: tag] ?? assets.dataTexts[tag: String(tag.suffix(1)) == "2" ? "*2" : "*1"] ?? [] {
                    y += canvas.draw(paragraph: line.text.trimmingCharacters(in: .whitespaces), font: small, x: 406, y: y, width: 175, lineHeight: 12, style: .bright)
                }
            } else if let (library, palette) = assets.library(mode == .weapons ? "Items/item_w\(item)" : "Items/item_e\(item)"), !library.sprites.isEmpty {
                let frame = library.sprites[Int(now * Self.itemFramesPerSecond) % library.sprites.count]
                canvas.draw(frame, palette: palette, x: 403 + (181 - frame.width) / 2, y: 134 + (125 - frame.height) / 2, keyedOnCorner: true)   // `0x447760` skips the first pixel's colour
            }
            canvas.draw(text: String(cost), font: small, x: 523, y: 290, style: .bright)
            canvas.draw(text: String(skillCost), font: small, x: 523, y: 305, style: roster.skillPoints[slot] >= skillCost ? .bright : .red)
        }
        drawArrows(on: canvas)
        if let (library, palette) = assets.library("buttons"), 44 < library.sprites.count { canvas.draw(library.sprites[44], palette: palette, x: 570, y: 350) }
        canvas.draw(text: String(roster.skillPoints[slot]), font: small, x: 310, y: 349, style: .bright)
        if !notice.isEmpty { canvas.draw(text: notice, font: small, x: 320, y: 362, align: .center, style: .amber) }
        // The tooltip of the part the pointer is over, beside the pointer.
        if let pointer, let area = Self.tooltipAreas.first(where: { pointer.x >= $0.x && pointer.x < $0.x + $0.width && pointer.y >= $0.y && pointer.y < $0.y + $0.height }),
           let text = assets.textModule("b")[area.text] {
            let width = Canvas.width(of: text, font: small)
            // A screenshot of the real one ("Unit to upgrade" over the unit): plain text without a box, its left edge at the pointer and its line just above the fingertip.
            // The executable (`0x454760`) darkens a box of the text's width + 4 and 15 high above the pointer to half, and moves the text to end at x = 636 when it would pass x = 640.
            let x = pointer.x + width + 4 > 640 ? 636 - width : pointer.x, y = max(pointer.y - 15, 2)
            canvas.dim(x: x - 2, y: pointer.y - 17, width: width + 4, height: 15)
            canvas.draw(text: text, font: small, x: x, y: y, style: .bright)
        }
    }

    /// The four arrows are `GUI_SetIcon`s of the script: sprites 50 (up) and 48 (down) of `buttons.LIB` at x = 68 (previous and next soldier, y = 227 and 240) and x = 570 (previous and next item).
    private func drawArrows(on canvas: Canvas) {
        guard let (library, palette) = assets.library("buttons") else { return }
        // Each icon has a lit twin (the next sprite: 49 and 51 are the bright ones); it shows under the pointer (*assumed*: the executable's hover rule for icons was not read).
        let over = pointer.flatMap { arrow(atX: $0.x, y: $0.y) }
        for (id, sprite, x, y) in arrowIcons {
            let shown = id == over ? sprite + 1 : sprite
            if shown < library.sprites.count { canvas.draw(library.sprites[shown], palette: palette, x: x, y: y) }
        }
    }

    /// The script's arrow icons: id, `buttons.LIB` sprite, position (all 15 x 13).
    private var arrowIcons: [(id: Int, sprite: Int, x: Int, y: Int)] {
        assets.script("b")["UpGrade"].compactMap { element in
            if case .icon(let id, let library, let x, let y) = element, [6, 7, 20, 21].contains(id) { return (id, library, x, y) }
            return nil
        }
    }

    private func arrow(atX x: Int, y: Int) -> Int? {
        arrowIcons.first { x >= $0.x && x < $0.x + 15 && y >= $0.y && y < $0.y + 13 }?.id
    }

    // MARK: Input

    /// The button under (x, y) among the ones shown now (Buy Item or Undo only when they apply).
    func buttonID(atX x: Int, y: Int) -> Int? {
        let owned = selected.map(owns) ?? false
        var hidden: Set<Int> = hasUnit && roster.canCommend(slot: slot) ? [] : [5]
        if !canBuy { hidden.insert(0) }
        if !(owned && mode == .equipment) { hidden.insert(18) }
        for element in assets.script("b")["UpGrade"] {
            guard case .button(let id, _, _, _, let bx, let by, let width) = element, !hidden.contains(id) else { continue }
            let size = ScreenPainter.buttonSize(width: width)
            if x >= bx, x < bx + size.width, y >= by, y < by + size.height { return id }
        }
        return nil
    }

    /// True over a button or one of the arrows.
    func hitsControl(x: Int, y: Int) -> Bool {
        if buttonID(atX: x, y: y) != nil { return true }
        return arrow(atX: x, y: y) != nil || (x >= 566 && x < 594 && y >= 350 && y < 374)
    }

    /// Returns true when the player leaves the screen.
    func click(x: Int, y: Int) -> Bool {
        notice = ""
        switch arrow(atX: x, y: y) {
        case 6?: step(-1); return false
        case 7?: step(1); return false
        case 20?: changeUnit(-1); return false
        case 21?: changeUnit(1); return false
        default: break
        }
        if x >= 570, x < 594, y >= 350, y < 374 { showsText.toggle(); return false }
        for element in assets.script("b")["UpGrade"] {
            guard case .button(let id, _, _, _, let bx, let by, let width) = element else { continue }
            let size = ScreenPainter.buttonSize(width: width)
            guard x >= bx, x < bx + size.width, y >= by, y < by + size.height else { continue }
            switch id {
            case 19: return true
            case 4: request = hasUnit ? .unitMenu : .recruit
            case 10 where hasUnit: mode = .weapons; selected = items.first; request = .itemList(weapons: true)
            case 11 where hasUnit: mode = .equipment; selected = items.first; request = .itemList(weapons: false)
            case 0 where canBuy, 18: act()
            case 5 where hasUnit: roster.commend(slot: slot)
            default: break
            }
            return false
        }
        return false
    }

    /// The next or previous item of the list.
    private func step(_ by: Int) {
        let list = items
        guard !list.isEmpty else { return }
        let index = selected.flatMap { list.firstIndex(of: $0) } ?? 0
        selected = list[(index + by + list.count) % list.count]
    }

    /// The soldier the Unit Menu chose.
    func select(slot index: Int) { if roster.types.indices.contains(index) { slot = index } }
    private func changeUnit(_ by: Int) { guard !roster.types.isEmpty else { return }; slot = (slot + by + roster.types.count) % roster.types.count }

    /// Buy Item / Undo.
    private func act() {
        guard hasUnit, let item = selected else { return }
        switch mode {
        case .weapons: _ = roster.buyWeapon(item, slot: slot, rules: rules)
        case .equipment:
            if owns(item) { _ = roster.sellEquipment(item, slot: slot, rules: rules) } else { _ = roster.buyEquipment(item, slot: slot, rules: rules) }
        }
    }
}
