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
    /// The name being typed in the soldier's field (`UpGrade` text button 3, `0x45abfb`...): nil while it is not.
    private(set) var nameDraft: String?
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
        // A save from before a mission's experience was counted in units held far more skill points than a record can (144 units, 12 levels, `0x47b090`): every soldier could then buy every weapon.
        var roster = roster
        roster.skillPoints = roster.skillPoints.map { min($0, Roster.skillUnitCap / Roster.pointsPerSkillLevel) }
        self.roster = roster
        self.snapshot = roster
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

    /// The buttons the executable has destroyed now. Buy Item (0) shows while the item on offer can be bought (`0x457b00`, `0x457da0`: not owned, the points and skill points suffice); Undo (18) is shown by a buy (`0x45a972`) or a commendation
    /// (`0x45aec5`) and destroyed again when the window is opened for a soldier (`0x45c077`) or an item that can be bought is shown (`0x457d09`): an owned or too dear item leaves it as it was.
    private var hiddenButtons: Set<Int> {
        var hidden: Set<Int> = hasUnit && roster.canCommend(slot: slot) ? [] : [5]
        if !canBuy { hidden.insert(0) }
        if !(undoShown && hasUnit) { hidden.insert(18) }
        return hidden
    }

    /// What the window was when it was opened for the soldier (`0x45bf20` copies his record to `0x510e00` and the player's block `0x509d18` to `0x509a48`); Undo puts it all back (`0x45b507`: the record, `0x43bd40` the block, then the
    /// window is opened again, which destroys the button): every purchase and commendation since, weapons and equipment alike, not one item.
    private var snapshot: Roster
    private var undoShown = false
    private func reopen() { snapshot = roster; undoShown = false; nameDraft = nil; redrawGadgets() }
    /// The item display's own part of the gadgets (`0x457b00`): showing an item that can be bought destroys Undo.
    private func redrawGadgets() { if canBuy { undoShown = false } }

    /// For the headless shots: what the window shows.
    var debugState: String { "\(mode) item \(selected.map(String.init) ?? "-") buy \(!hiddenButtons.contains(0)) undo \(!hiddenButtons.contains(18)) points \(roster.points) equipment \(hasUnit ? roster.loadouts[slot].equipment.sorted() : [])" }

    // MARK: Drawing

    func draw(on canvas: Canvas, now: Double, painter: ScreenPainter, data: GameData? = nil) {
        if let image = assets.image("Graphics/GUI/plate_6.bmp") { canvas.draw(image) } else { canvas.clear() }
        let owned = selected.map(owns) ?? false
        // Buy Item (0) only when it can be bought, Undo (18) only for carried equipment: they share a place.
        // Commend Unit (5) only while the soldier can be commended (the executable destroys the gadget otherwise, `0x45837a`...`0x45842a`).
        let hiding = hiddenButtons
        var overrides: [Int: String] = [
            1: String(roster.points), 3: String(roster.record.commendations), 8: "", 20: "", 3000 + 3: "", 9: assets.textModule("b")[121] ?? "",
            16: "", 17: "", 18: "", 19: "", 2: assets.textModule("b")[108] ?? "",
        ]
        // The statistics (texts 11-14 and 16-19 of the script) belong to the info view of a weapon.
        let shownWeapon = mode == .weapons ? selected.flatMap { rules.weapons[$0] } : nil
        let stats: [Int: String] = showsText && shownWeapon != nil
            ? [12: "\(shownWeapon!.rangeMin)-\(shownWeapon!.rangeMax)", 14: "\(shownWeapon!.accuracy)%", 17: String(shownWeapon!.damage), 19: String(shownWeapon!.actionPoints)] : [:]
        for id in [11, 12, 13, 14, 16, 17, 18, 19] { overrides[id] = stats.isEmpty ? "" : stats[id] ?? assets.textModule("b")[[11: 123, 13: 125, 16: 127, 18: 129][id] ?? 0] ?? "" }
        painter.draw(screen: "UpGrade", script: "b", texts: "b", on: canvas, overrides: overrides, hiding: hiding)
        // The name stands in its field (a screenshot of the real menu: centred, green; the lit field with a caret while it is typed).
        if hasUnit, let field = nameField {
            if nameDraft != nil { painter.field(on: canvas, text: "", x: field.x, y: field.y, width: field.width, style: field.style, font: field.font, focused: true) }
            if let face = assets.font(field.font) {
                let text = nameDraft.map { $0 + "_" } ?? roster.name(of: slot, rules: rules)
                canvas.draw(text: text, font: face, x: field.x + field.width * ScreenPainter.fieldTile / 2, y: field.y + 10, align: .center, style: .green)
            }
        }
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
            // The hit points are the type's plus a twelfth of the experience, 15 at most (`0x475240`); the armour lamps are the type's own armour, or the worn armour's for a type whose own is 255 (`0x475490`, `0x4754f0`).
            let hitPoints = min(15, (type?.hitPoints ?? 0) + roster.experience(of: slot) / Roster.pointsPerSkillLevel)
            canvas.draw(text: "\(hitPoints)/\(hitPoints)", font: small, x: 70, y: 142, style: .bright)
            // The block's origin lies 1 pixel left of and 9 above the plate's top left (the battle panel: origin (60, 415), plate centred at (88, 441); the Recruit row alike), so the fire-point lamps (y + 28) end above the hit points' text.
            let worn = GameState.armour(for: roster.loadouts[slot].equipment)
            canvas.drawProfileLamps(assets: assets, x: 63, y: 109, front: type.map { $0.frontArmour == 255 ? worn.front : $0.frontArmour } ?? worn.front,
                                   rear: type.map { $0.rearArmour == 255 ? worn.rear : $0.rearArmour } ?? worn.rear,
                                   firePoints: type?.firePoints == 255 ? nil : max(3, roster.experience(of: slot) / Roster.pointsPerSkillLevel))

            // The weapon and what it does: action points, damage, ammunition.
            let weaponID = roster.weapon(of: slot, rules: rules)
            if let weapon = rules.weapons[weaponID] {
                canvas.draw(text: weapon.name, font: small, x: 123, y: 274, align: .center, style: .bright)
                // `uicons.LIB` 7 (the battle panel's frame; `uicons2.LIB` 7 lacks the bars) includes the two ammunition bars at its bottom right.
                if let (frames, framePalette) = assets.library("uicons"), frames.sprites.indices.contains(7) { canvas.draw(frames.sprites[7], palette: framePalette, x: 90, y: 289) }
                else { canvas.draw(icons.sprites[7], palette: palette, x: 90, y: 289) }
                // The same panel routine as the battle's (`0x474300`): the picture of the record's `+0x42` with its own anchor on the frame's (x + 33, y + 7).
                if let (guns, gunPalette) = assets.library("uweapons") {
                    let wanted = rules.weaponPictures[weaponID] ?? weaponID
                    let gun = guns.sprites[guns.sprites.indices.contains(wanted) ? wanted : 0]
                    canvas.draw(gun, palette: gunPalette, x: 90 + 33 - Int(gun.anchorX), y: 289 + 7 - Int(gun.anchorY))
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
            // The badge is his action points a turn (`0x4757e0` prints the record's byte +0x15, which `0x4759e0` derives afresh after every purchase, `0x475160`): the type's movement, one more with a Servo System, one fewer in Heavy Armor. Light armour
            // changes the armour lamps on his portrait instead (`0x474dd0`), not this number.
            let fire = max(3, roster.experience(of: slot) / 12)
            let points = GameState.actionPointLimit(base: type?.movementPoints ?? 0, equipment: roster.loadouts[slot].equipment, firePoints: fire)
            canvas.drawCarried(assets: assets, equipment: roster.loadouts[slot].equipment, x: 182, y: 290)
            canvas.draw(icons.sprites[17], palette: palette, x: 236, y: 289)
            canvas.draw(text: String(points), font: small, x: 247, y: 293, align: .center, style: .bright)   // in the middle of the badge (measured on a zoomed picture)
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
            canvas.draw(text: name, font: large, x: 500, y: 106, align: .center, style: canBuy || owned ? .bright : .red)
            if showsText {
                // The data base's text (`Info/Data.txt`: weapons `A2`... in the order of the list, equipment by the key letter and `1`): a line each, `@` ending the short ones.
                let tag = mode == .weapons ? (Roster.weaponIDs(rules).firstIndex(of: item).map { String(UnicodeScalar(UInt8(65 + $0))) + "2" } ?? "*2")
                                           : ((rules.equipment[item]?.key.uppercased()).map { $0 + "1" } ?? "*1")
                var y = 148
                for line in assets.dataTexts[tag: tag] ?? assets.dataTexts[tag: String(tag.suffix(1)) == "2" ? "*2" : "*1"] ?? [] {
                    y += canvas.draw(paragraph: line.text.trimmingCharacters(in: .whitespaces), font: small, x: 406, y: y, width: 175, lineHeight: 12, style: .bright)
                }
            // The turning picture of equipment is `Items\Item_e<n>.lib` with n the item's icon column (`SetEquipInfo`'s last number, the record's byte +2: `0x458b4a`, `0x441557`), not its number: the ids skip 2, so the Ammo Pack (6) turns as 5 and the Servo System (14) as 13.
            } else if let (library, palette) = assets.library(mode == .weapons ? "Items/item_w\(item)" : "Items/item_e\(rules.equipment[item]?.icon ?? item)"), !library.sprites.isEmpty {
                let frame = library.sprites[Int(now * Self.itemFramesPerSecond) % library.sprites.count]
                canvas.draw(frame, palette: palette, x: 403 + (181 - frame.width) / 2, y: 134 + (125 - frame.height) / 2, keyedOnCorner: true)   // `0x447760` skips the first pixel's colour
            }
            canvas.draw(text: String(cost), font: small, x: 523, y: 280, style: .bright)
            canvas.draw(text: String(skillCost), font: small, x: 523, y: 295, style: roster.skillPoints[slot] >= skillCost ? .bright : .red)
        }
        drawArrows(on: canvas)
        if let (library, palette) = assets.library("buttons"), 44 < library.sprites.count { canvas.draw(library.sprites[44], palette: palette, x: 570, y: 350) }
        canvas.draw(text: String(roster.skillPoints[slot]), font: small, x: 310, y: 339, style: .bright)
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
        let hidden = hiddenButtons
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
        // While the name is typed a click does nothing: it neither ends the input nor presses a gadget (the menu's message handler, `0x44baaf`...`0x44bae2`, `[0x5057f0]`). Return or Escape ends it.
        if nameDraft != nil { return false }
        if let field = nameField, x >= field.x, x < field.x + field.width * ScreenPainter.fieldTile, y >= field.y, y < field.y + 28 {
            // A click on the field starts the text input (`0x45abfb`...: the executable refuses it for a unit whose byte +0x4d is 2, Sergeant Bratt, and takes at most 18 characters within 160 pixels).
            if hasUnit, roster.types[slot] != GameState.heroTypeID { nameDraft = roster.name(of: slot, rules: rules) }
            return false
        }
        switch arrow(atX: x, y: y) {
        case 6?: step(-1); return false
        case 7?: step(1); return false
        case 20?: changeUnit(-1); return false
        case 21?: changeUnit(1); return false
        default: break
        }
        if x >= 570, x < 594, y >= 350, y < 374 { showsText.toggle(); return false }
        let hidden = hiddenButtons
        for element in assets.script("b")["UpGrade"] {
            guard case .button(let id, _, _, _, let bx, let by, let width) = element, !hidden.contains(id) else { continue }
            let size = ScreenPainter.buttonSize(width: width)
            guard x >= bx, x < bx + size.width, y >= by, y < by + size.height else { continue }
            switch id {
            case 19: return true
            case 4: request = hasUnit ? .unitMenu : .recruit
            case 10 where hasUnit: mode = .weapons; selected = items.first; request = .itemList(weapons: true)
            case 11 where hasUnit: mode = .equipment; selected = items.first; request = .itemList(weapons: false)
            case 0 where canBuy: buy()
            case 18 where undoShown: undo()
            case 5 where hasUnit: if roster.commend(slot: slot) { undoShown = true }; redrawGadgets()
            default: break
            }
            return false
        }
        return false
    }

    /// The soldier's name field (`GUI_SetTextButton` 3 of the script).
    private var nameField: (x: Int, y: Int, width: Int, style: Int, font: Int)? {
        for element in assets.script("b")["UpGrade"] {
            if case .textButton(let id, let font, _, let style, let x, let y, let width) = element, id == 3 { return (x, y, width, style, font) }
        }
        return nil
    }

    /// A typed key while the name is being edited: printable characters are added (not `_`, which is the caret; at most 18 and 160 pixels wide: `0x4390d0`, `[0x505804]`, `[0x505800]`), Backspace takes one off, Return keeps the name
    /// (an empty one leaves the old: the project's choice, the original stores it), Escape gives the edit up (`0x4393a8` puts the old name back).
    func key(_ characters: String, code: UInt16) {
        guard var draft = nameDraft else { return }
        switch code {
        case 36, 76: nameDraft = draft; finishName(keep: true); return
        case 53: finishName(keep: false); return
        case 51: if !draft.isEmpty { draft.removeLast() }
        default:
            let width = assets.font(0).map { font in { Canvas.width(of: $0, font: font) } } ?? { _ in 0 }
            for c in characters where c.isASCII && c != "_" && c.asciiValue.map({ $0 >= 32 && $0 < 127 }) == true {
                if draft.count < 18, width(draft + String(c)) <= 160 { draft.append(c) }
            }
        }
        nameDraft = draft
    }

    private func finishName(keep: Bool) {
        defer { nameDraft = nil }
        guard keep, hasUnit, let draft = nameDraft, !draft.isEmpty else { return }
        roster.names[slot] = draft
    }

    /// The next or previous item: the arrows go round all the weapons and then all the equipment (`0x45af03`, `0x45b07b`: past the last weapon the window switches to the first piece of equipment and back, past the first one to the last of the other kind).
    private func step(_ by: Int) {
        let ring = Roster.weaponIDs(rules, tech: tech).map { (Mode.weapons, $0) } + Roster.equipmentIDs(rules, tech: tech).map { (Mode.equipment, $0) }
        guard !ring.isEmpty else { return }
        let index = ring.firstIndex { $0.0 == mode && $0.1 == selected } ?? 0
        let next = ring[(index + by + ring.count) % ring.count]
        mode = next.0; selected = next.1
        redrawGadgets()
    }

    /// The soldier the Unit Menu chose.
    func select(slot index: Int) { if roster.types.indices.contains(index) { slot = index; reopen() } }
    private func changeUnit(_ by: Int) { guard !roster.types.isEmpty else { return }; slot = (slot + by + roster.types.count) % roster.types.count; reopen() }

    /// Buy Item (`0x45a970`: the Undo button is shown first, then the item bought, the display redrawn).
    private func buy() {
        guard hasUnit, let item = selected else { return }
        undoShown = true
        switch mode {
        case .weapons: _ = roster.buyWeapon(item, slot: slot, rules: rules)
        case .equipment: _ = roster.buyEquipment(item, slot: slot, rules: rules)
        }
        redrawGadgets()
    }

    /// Undo (`0x45b507`): everything since the window was opened for the soldier is taken back.
    private func undo() {
        roster = snapshot
        reopen()
    }
}
