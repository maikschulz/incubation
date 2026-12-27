import Foundation
import IncubationKit

/// "Overview Map" (`Menu_b.lcl` `Map`, window 10): the level from straight above with the overlay's icons, as the executable draws it (`MapOverview`). Only the title and "Back" are text; the legend texts of the file (`Txtmod_b` 35...43)
/// are commented out in this install and the window's script has no gadget for them.
@MainActor
final class MapScreen: MenuScreen {
    override var buttonScript: (screen: String, script: String)? { ("Map", "b") }
    private let overview: MapOverview?
    init(assets: GameAssets, mission: String, renderer: SceneRenderer) {
        overview = MapOverview(mission: mission, data: assets.data, renderer: renderer)
        super.init(assets: assets)
    }

    override func draw(on canvas: Canvas, now: Double) {
        background("plate_3", on: canvas)
        painter.draw(screen: "Map", script: "b", texts: "b", on: canvas)
        overview?.draw(on: canvas, assets: assets)
    }

    override func click(x: Int, y: Int) -> MenuAction { button(in: "Map", script: "b", x: x, y: y) == 0 ? .back : .none }
    override func key(_ characters: String, code: UInt16) -> MenuAction { code == 53 ? .back : .none }
}

/// "Select Soldier" (`Menu_b.lcl` `Recruit`): the five kinds of unit on the right, the soldiers of the chosen kind on the left, the equipment points, the grid positions and the squad size at the bottom right. A hired soldier
/// joins the squad while there is a place (a grid position) for him.
///
/// **The rows are the executable's** (`0x455c00`, called by `0x4565f3` with x = 65 and y = 85 + 60 row; the unit types, names, equipment and prices are `RecruitUnits`): the name (`Txtmod_h` 140...163) at (x + 66, y - 14), the
/// carried items as small pictures (`0x475a60` at x + 210, y: the same places as the Unit Menu's), "Cost:" (`Txtmod_b` 92 and `"%s:"`) at (x + 280, y - 12) and the price at (x + 330, y - 12), white when the points reach it and red
/// when not, the `$` icon (`buttons.LIB` 54, the script's gadget) only while they reach it (`0x43ab30` shows the gadget, `0x43aaf0` hides it), and two lines 295 wide at x = 100, y + 31 and y + 32 under every row but the last.
@MainActor
final class RecruitScreen: MenuScreen {
    override var buttonScript: (screen: String, script: String)? { ("Recruit", "b") }
    var roster: Roster
    let rules: GameRules
    let places: Int
    private var kind = 0
    private var candidates: [Roster.Candidate] = []

    init(assets: GameAssets, roster: Roster, rules: GameRules, places: Int) {
        self.roster = roster
        self.rules = rules
        self.places = places
        super.init(assets: assets)
        candidates = roster.candidates(kind: 0, rules: rules)
    }

    private func refill() { candidates = roster.candidates(kind: kind, rules: rules) }

    /// RGB565 as the executable gives it (`0x632c`, `0x3186`, `0x9cd3`, `0x6000`, `0xf800`).
    private static func rgb565(_ value: Int) -> RGBA8 { RGBA8(r: UInt8((value >> 11) * 255 / 31), g: UInt8(((value >> 5) & 63) * 255 / 63), b: UInt8((value & 31) * 255 / 31)) }

    override func draw(on canvas: Canvas, now: Double) {
        background("plate_3", on: canvas)
        painter.draw(screen: "Recruit", script: "b", texts: "b", on: canvas,
                     overrides: [3: String(roster.points), 6: String(places), 8: String(roster.count)])
        guard let small = assets.font(0) else { return }
        let names = assets.textModule("h"), labels = assets.textModule("b")
        for (row, candidate) in candidates.enumerated() {
            let x = 65, y = 85 + 60 * row
            let affordable = roster.points >= candidate.cost
            if affordable, let (library, palette) = assets.library("buttons"), 54 < library.sprites.count {
                canvas.draw(library.sprites[54], palette: palette, x: 348, y: 80 + 60 * row)
            }
            canvas.draw(text: names[candidate.nameText] ?? "", font: small, x: x + 66, y: y - 14, style: .normal)
            drawFigures(of: candidate, x: x, y: y, on: canvas, small: small)
            if let (inventory, palette) = assets.library("inv") {
                for item in candidate.equipment {
                    guard let place = UnitMenuScreen.inventoryPlaces[item], place.sprite < inventory.sprites.count else { continue }
                    canvas.draw(inventory.sprites[place.sprite], palette: palette, x: x + 210 + 19 * place.across, y: y + 15 * place.down, anchored: true)
                }
            }
            canvas.draw(text: "\(labels[92] ?? ""):", font: small, x: x + 280, y: y - 12, style: .normal)
            canvas.draw(text: String(candidate.cost), font: small, x: x + 330, y: y - 12, style: affordable ? .bright : .red)
            if row < candidates.count - 1 {
                canvas.fill(x: 100, y: y + 31, width: 295, height: 1, Self.rgb565(0x632c))
                canvas.fill(x: 100, y: y + 32, width: 295, height: 1, Self.rgb565(0x3186))
            }
        }
    }

    /// The soldier's blocks: the ones of the battle's unit panel, which the row (`0x455d2b`) calls with its own origins. `0x474dd0` (plate, soldier, fire points, hit points, armour and fire-point lamps) at (x, y),
    /// the weapon's block `0x474220` at (x + 90, y - 9) with an empty name, and the action points' badge `0x474af0` at (x + 175, y - 5). Inside `0x474dd0` the parts stand where the battle panel (origin (60, 415))
    /// has them, which was measured on screenshots of the real game. The hit points are white above half of the maximum and red below (`0x47506c`).
    private func drawFigures(of candidate: Roster.Candidate, x: Int, y: Int, on canvas: Canvas, small: SpriteLibrary) {
        let figures = RecruitUnits.figures(of: candidate, rules: rules)
        func centred(_ library: String, _ index: Int, _ cx: Int, _ cy: Int) {
            guard let (lib, palette) = assets.library(library), lib.sprites.indices.contains(index) else { return }
            let sprite = lib.sprites[index]
            canvas.draw(sprite, palette: palette, x: cx - sprite.width / 2, y: cy - sprite.height / 2)
        }
        // `0x474dd0` (the plate, the soldier, the fire points, the hit points).
        centred("uicons", 11, x + 28, y + 26)
        centred("uicons", 12, x + 33, y + 8)
        if figures.firePoints != 255 { canvas.draw(text: "\(figures.firePoints)", font: small, x: x + 53, y: y - 7, style: figures.firePoints <= 1 ? .alarm : .amber) }
        canvas.drawProfileLamps(assets: assets, x: x, y: y, front: figures.frontArmour, rear: figures.rearArmour, firePoints: figures.firePoints)
        canvas.draw(text: "\(figures.hitPoints)/\(figures.hitPoints)", font: small, x: x + 1, y: y + 32, style: .bright)   // white above half of the maximum, red below (`0x47506c`)
        // A new soldier's magazine is full; an ammunition pack doubles it.
        let ammunition = rules.weapons[candidate.weapon].map { $0.ammunition == 255 ? 255 : $0.ammunition * (candidate.equipment.contains(Loadout.Item.ammoPack) ? 2 : 1) } ?? 255
        canvas.drawWeaponBlock(assets: assets, rules: rules, x: x + 90, y: y - 9, weaponID: candidate.weapon, ammunition: ammunition, maximum: ammunition, status: 0)
        // The badge: `uicons` 17 with its top left on the origin, the number centred 11 right of it with the baseline 14 below.
        if let (library, palette) = assets.library("uicons"), library.sprites.indices.contains(17) {
            canvas.draw(library.sprites[17], palette: palette, x: x + 175, y: y - 5)
            canvas.draw(text: "\(figures.actionPoints)", font: small, x: x + 186, y: y - 1, align: .center, style: .bright)
        }
    }

    override func click(x: Int, y: Int) -> MenuAction {
        if x >= 344, x < 392 {
            for (row, candidate) in candidates.enumerated() where y >= 80 + 60 * row && y < 80 + 60 * row + 40 {
                // The icon is only there while the points reach the price; a free grid position is the project's own condition (the executable's `0x478c10` fails an assertion when the pool is full).
                if roster.hire(candidate, name: assets.textModule("h")[candidate.nameText] ?? "", places: places) { refill() }
                return .none
            }
        }
        switch button(in: "Recruit", script: "b", x: x, y: y) {
        case 29: return .back
        case let id? where (20...24).contains(id): kind = id - 20; refill()
        default: break
        }
        return .none
    }

    override func key(_ characters: String, code: UInt16) -> MenuAction { code == 53 ? .back : .none }
}

/// "Item List" (`Menu_b.lcl` `ItemList`), after a screenshot of the real one: what is on offer at the current tech level, in two columns, each with its picture, name, cost and
/// the skill levels it asks for (the name is red when the soldier lacks the skill points), over a dim picture of the upgrade place; "Toggle List" switches between weapons and
/// equipment; the equipment points and the soldier's skill points are at the bottom left.
@MainActor
final class ItemListScreen: MenuScreen {
    override var buttonScript: (screen: String, script: String)? { ("ItemList", "b") }
    private let rules: GameRules
    private let roster: Roster
    private let tech: ClosedRange<Int>
    private let backdrop: [UInt8]?
    private var weapons: Bool
    private let slot: Int
    private var offset = 0

    /// `weapons` is the list the window opens with (Select Weapon or Select Equipment); the button toggles.
    init(assets: GameAssets, rules: GameRules, roster: Roster, tech: ClosedRange<Int> = 0...98, weapons: Bool = false, slot: Int = 0, backdrop: [UInt8]? = nil) {
        self.weapons = weapons
        self.slot = slot
        self.rules = rules
        self.roster = roster
        self.tech = tech
        self.backdrop = backdrop
        super.init(assets: assets)
    }

    private var items: [Int] { weapons ? Roster.weaponIDs(rules, tech: tech) : Roster.equipmentIDs(rules, tech: tech) }
    private static let rows = 6
    private static let columns = [(icon: 113, name: 139), (icon: 356, name: 389)]
    private static let top = 75, pitch = 46

    override func draw(on canvas: Canvas, now: Double) {
        background("plate_3", on: canvas)
        if let backdrop { canvas.draw(bgra: backdrop, width: BriefingBackdrop.width, height: BriefingBackdrop.height, x: BriefingBackdrop.x, y: BriefingBackdrop.y) }
        painter.draw(screen: "ItemList", script: "b", texts: "b", on: canvas, overrides: [3: String(roster.points), 4: String(roster.skillPoints.indices.contains(slot) ? roster.skillPoints[slot] : 0), 1003: "Toggle List"])
        guard let small = assets.font(0) else { return }
        let list = items
        let picture = weapons ? "uweapons" : "uequip"
        for place in 0..<(Self.rows * 2) {   // `place` is the cell of the list; `slot` (the property) is the soldier whose skills and weapon are shown
            let index = offset * 2 + place
            guard index < list.count else { break }
            let id = list[index]
            let column = Self.columns[place % 2], y = Self.top + (place / 2) * Self.pitch
            let name = weapons ? rules.weapons[id]?.name ?? "" : rules.equipment[id]?.name ?? ""
            let cost = weapons ? rules.weapons[id]?.cost ?? 0 : rules.equipment[id]?.cost ?? 0
            let need = weapons ? rules.weapons[id]?.requirement : rules.equipment[id]?.requirement
            let skills = need.map { roster.skillCost($0, slot: slot) } ?? 0
            let sprite = weapons ? id : (rules.equipment[id]?.icon ?? id)
            if let (library, palette) = assets.library(picture), sprite < library.sprites.count {
                let image = library.sprites[sprite]
                canvas.draw(image, palette: palette, x: column.icon + (28 - image.width) / 2, y: y + (30 - image.height) / 2)
            }
            let affordable = (roster.skillPoints.indices.contains(slot) ? roster.skillPoints[slot] : 0) >= skills
            // What the soldier carries already stands between asterisks, in red (a screenshot of the real list).
            let carried = roster.types.indices.contains(slot) && (weapons ? roster.weapon(of: slot, rules: rules) == id : roster.loadouts[slot].equipment.contains(id))
            canvas.draw(text: carried ? "* \(name) *" : name, font: small, x: column.name, y: y + 3, style: affordable && !carried ? .bright : .red)
            canvas.fill(x: column.name, y: y + 16, width: 177, height: 1, RGBA8(r: 120, g: 20, b: 20))
            canvas.draw(text: "\(assets.textModule("b")[92] ?? "") \(cost)", font: small, x: column.name, y: y + 20, style: .normal)
            canvas.draw(text: "\(assets.textModule("b")[91] ?? "") \(skills)", font: small, x: column.name + 60, y: y + 20, style: .normal)
        }
        drawArrow(on: canvas, sprite: 30, x: 580, y: 76)
        drawArrow(on: canvas, sprite: 32, x: 580, y: 110)
    }

    override func click(x: Int, y: Int) -> MenuAction {
        let pages = max(0, (items.count + 1) / 2 - Self.rows)
        if arrowHit(x, y, at: (580, 76)) { offset = max(0, offset - 1); return .none }
        if arrowHit(x, y, at: (580, 110)) { offset = min(pages, offset + 1); return .none }
        switch button(in: "ItemList", script: "b", x: x, y: y) {
        case 0: return .back
        case 1: weapons.toggle(); offset = 0
        default: break
        }
        return .none
    }

    override func key(_ characters: String, code: UInt16) -> MenuAction { code == 53 ? .back : .none }
}

/// "Unit Menu" (`Menu_b.lcl` `SelectUnits`, `Txtmod_b` 70 and 83-90), after a screenshot of the real one: the squad's soldiers one to a row, the most experienced first (the user's report) (his weapon's picture, his name, the skill points he has to spend and his experience), the squad's lead (Bratt) with a star after his
/// name, the one under the pointer in white and the others in green, over the dim picture of the upgrade place; the equipment points, the grid positions (a `?` here) and the squad size at the bottom right. A click on a soldier goes to the upgrade menu for him (reported from the real game); Back returns to it with the one that was last chosen.
/// The experience is the roster's (17 for Bratt and 12 for the others at the start, a report from the real game).
@MainActor
final class UnitMenuScreen: MenuScreen {
    override var buttonScript: (screen: String, script: String)? { ("SelectUnits", "b") }
    override var hiddenButtons: Set<Int> { canRecruit ? [28] : [27, 28] }
    /// "Recruit unit" is there only at the places that allow it (`Roster.recruitAllowed`).
    var canRecruit: Bool
    /// The rows' sell icons are there outside a campaign only (`0x459c29`).
    private let canSell: Bool
    private let rules: GameRules
    private(set) var roster: Roster
    private let backdrop: [UInt8]?
    private(set) var selected: Int
    private var offset = 0
    /// The soldier the pointer is over: his name is white, the others' green (the screenshot of the real menu, the pointer on Bratt).
    private var hovered: Int?
    private static let rows = 9, top = 70, pitch = 30, left = 130, width = 240

    /// `canRecruit` overrides the campaign's rule: the button is destroyed in a campaign unless the place allows it (`0x459bb1`), and in any game when the pool has no free record (`0x4788c0`) or, outside a campaign, when the squad fills the grid positions (`0x459b90`).
    init(assets: GameAssets, rules: GameRules, roster: Roster, selected: Int, backdrop: [UInt8]? = nil, canRecruit: Bool? = nil, canSell: Bool = false) {
        self.canRecruit = canRecruit ?? roster.recruitAllowed
        self.canSell = canSell
        self.rules = rules
        self.roster = roster
        self.selected = selected
        self.backdrop = backdrop
        super.init(assets: assets)
    }

    private static let green = TextStyle(main: RGBA8(r: 70, g: 255, b: 70), edge: RGBA8(r: 20, g: 90, b: 20))
    private static let white = TextStyle(main: RGBA8(r: 255, g: 255, b: 255), edge: RGBA8(r: 99, g: 101, b: 99))

    override func draw(on canvas: Canvas, now: Double) {
        background("plate_3", on: canvas)
        if let backdrop { canvas.draw(bgra: backdrop, width: BriefingBackdrop.width, height: BriefingBackdrop.height, x: BriefingBackdrop.x, y: BriefingBackdrop.y) }
        var overrides = [3: String(roster.points), 6: "?", 8: String(roster.types.count)]
        for id in 0...8 { overrides[2000 + id] = "" }   // the row boxes hold only placeholders in the text file; the rows are drawn below
        painter.draw(screen: "SelectUnits", script: "b", texts: "b", on: canvas, overrides: overrides, hiding: hiddenButtons)
        drawArrow(on: canvas, sprite: 30, x: 425, y: 65)
        drawArrow(on: canvas, sprite: 32, x: 425, y: 98)
        guard let small = assets.font(0) else { return }
        let rowsShown = min(Self.rows, max(0, roster.types.count - offset))
        // The divider before the arrows (`0x459642`...`0x459694`, `0x463d80` mode 3): two one-pixel lines down from y = 62, 298 long, at x = 415 (the code gives 0x632c; the user sees it in the font's colour, which is used) and at x = 416 in 0x2945.
        canvas.fill(x: 415, y: 62, width: 1, height: 298, TextStyle.normal.main)
        canvas.fill(x: 416, y: 62, width: 1, height: 298, RGBA8(r: 41, g: 40, b: 41))
        let order = ordered
        for row in 0..<rowsShown {
            let slot = order[offset + row], y = Self.top + row * Self.pitch
            // Each soldier's row has a dark line above and a lighter one below, 240 wide from x = 130 (`0x459965`: y = 71 + 30 row in 0x18e3 and 100 + 30 row in 0x2945).
            canvas.fill(x: Self.left, y: y + 1, width: 240, height: 1, RGBA8(r: 24, g: 28, b: 24))
            canvas.fill(x: Self.left, y: y + 30, width: 240, height: 1, RGBA8(r: 41, g: 40, b: 41))
            if canSell { drawArrow(on: canvas, sprite: Self.sellSprite, x: Self.sellX, y: Self.sellY + row * Self.pitch) }
            let weapon = roster.weapon(of: slot, rules: rules)
            if let (guns, palette) = assets.library("uweapons"), weapon < guns.sprites.count {
                let gun = guns.sprites[weapon]
                canvas.draw(gun, palette: palette, x: 110 - gun.width / 2, y: y + (Self.pitch - gun.height) / 2)
            }
            // The star marks the squad's lead, Bratt (the hero type), as the user reads the real menu.
            let lead = roster.types[slot] == GameState.heroTypeID
            canvas.draw(text: roster.name(of: slot, rules: rules) + (lead ? " *" : ""), font: small, x: Self.left, y: y + 5, style: slot == hovered ? Self.white : Self.green)
            // What he carries (`0x475a60` called with x = 300, y = the text line less 18 and mode 1): small pictures from `Inv.LIB`, each item in its own place of a grid 19 across and 15 down (a screenshot has the small medic kit at (319, 93) of its row).
            // *Only the medic kits' places (and the table below, read from the function's stack variables) are checked; the scanners and stimulants have places this reading did not find.*
            if let (inventory, palette) = assets.library("inv") {
                for item in roster.loadouts[slot].equipment {
                    guard let place = Self.inventoryPlaces[item], place.sprite < inventory.sprites.count else { continue }
                    canvas.draw(inventory.sprites[place.sprite], palette: palette, x: 300 + 19 * place.across, y: y + 8 + 15 * place.down, anchored: true)
                }
            }
            canvas.draw(text: "\(assets.textModule("b")[91] ?? "") \(roster.skillPoints[slot])", font: small, x: Self.left, y: y + 17, style: .normal)
            canvas.draw(text: "\(assets.textModule("b")[93] ?? "") \(roster.experience(of: slot))", font: small, x: Self.left + 60, y: y + 17, style: .normal)
        }
    }

    /// The soldiers' slots by experience, the most first (the order of the real list; equal figures keep the squad's order).
    private var ordered: [Int] { roster.types.indices.sorted { (-roster.experience(of: $0), $0) < (-roster.experience(of: $1), $1) } }

    /// The picture of each piece of equipment (`Inv.LIB`) and its place in the grid, all twelve read from `0x475a60` in mode 1 (`tools/reverse` shows the slots: the first value of a piece multiplies 15 and goes with the y argument, the second multiplies 19 and goes with x, each less the picture's own
    /// origin): the flag bytes the function tests are +0x21 + the equipment id, and the pictures are 0 scan module and 1 long range scan (both across 0, down 0), 2 target system (1, 0), 4 servo system (2, 0), 6 and 7 the stimulants (3, 0), 5 crowbar (4, 0), 3 ammo pack (0, 1), 8 and 9 the medic kits (1, 1),
    /// 10 jet pack (2, 1), 11 explosion pack (3, 1). Five columns of 19 pixels, two rows of 15.
    static let inventoryPlaces: [Int: (sprite: Int, across: Int, down: Int)] = [
        Loadout.Item.scanModule: (0, 0, 0), Loadout.Item.longRangeScan: (1, 0, 0),
        Loadout.Item.targetSystem: (2, 1, 0), Loadout.Item.servoSystem: (4, 2, 0),
        Loadout.Item.lightStimulant: (6, 3, 0), Loadout.Item.heavyStimulant: (7, 3, 0), Loadout.Item.crowbar: (5, 4, 0),
        Loadout.Item.ammoPack: (3, 0, 1), Loadout.Item.smallMedicKit: (8, 1, 1), Loadout.Item.largeMedicKit: (9, 1, 1),
        Loadout.Item.jetPack: (10, 2, 1), Loadout.Item.explosionPack: (11, 3, 1),
    ]

    /// The same pieces in the battle panel and the Upgrade menu (`0x475a60` with mode 0; the panel's x = its 60 + 275, y = its 415): the grid is 18 by 18, and the stack variables the mode sets (read the same way as above) give each piece
    /// its place: scanners (0, 0), target system (1, 0), servo system (2, 0), the stimulants (0 across, 1 down), ammo pack (1, 1), medic kits (2, 1), jet pack (0, 2), explosion pack (1, 2), crowbar (2, 2).
    static let battleInventoryPlaces: [Int: (sprite: Int, across: Int, down: Int)] = [
        Loadout.Item.scanModule: (0, 0, 0), Loadout.Item.longRangeScan: (1, 0, 0),
        Loadout.Item.targetSystem: (2, 1, 0), Loadout.Item.servoSystem: (4, 2, 0),
        Loadout.Item.lightStimulant: (6, 0, 1), Loadout.Item.heavyStimulant: (7, 0, 1), Loadout.Item.crowbar: (5, 2, 2),
        Loadout.Item.ammoPack: (3, 1, 1), Loadout.Item.smallMedicKit: (8, 2, 1), Loadout.Item.largeMedicKit: (9, 2, 1),
        Loadout.Item.jetPack: (10, 0, 2), Loadout.Item.explosionPack: (11, 1, 2),
    ]

    private func row(atX x: Int, y: Int) -> Int? {
        guard x >= Self.left, x < Self.left + Self.width, y >= Self.top, y < Self.top + Self.rows * Self.pitch else { return nil }
        let position = offset + (y - Self.top) / Self.pitch
        return position < roster.types.count ? ordered[position] : nil
    }

    /// Gadgets 10...18 of `SelectUnits`: `buttons` sprite 52 at x = 395, one a row.
    private static let sellSprite = 52, sellX = 395, sellY = 79

    /// The soldier whose sell icon is at (x, y).
    private func sale(atX x: Int, y: Int) -> Int? {
        guard canSell, let (library, _) = assets.library("buttons"), Self.sellSprite < library.sprites.count else { return nil }
        let icon = library.sprites[Self.sellSprite]
        guard x >= Self.sellX, x < Self.sellX + icon.width, y >= Self.sellY else { return nil }
        let row = (y - Self.sellY) / Self.pitch
        guard row < Self.rows, (y - Self.sellY) % Self.pitch < icon.height, offset + row < roster.types.count else { return nil }
        return ordered[offset + row]
    }

    override func hitsControl(x: Int, y: Int) -> Bool { sale(atX: x, y: y) != nil || row(atX: x, y: y) != nil || arrowHit(x, y, at: (425, 65)) || arrowHit(x, y, at: (425, 98)) || super.hitsControl(x: x, y: y) }
    override func hover(x: Int, y: Int) -> Bool { hovered = row(atX: x, y: y); return hitsControl(x: x, y: y) }

    override func click(x: Int, y: Int) -> MenuAction {
        if let slot = sale(atX: x, y: y) {
            roster.sell(slot: slot, rules: rules)
            selected = min(selected, max(roster.types.count - 1, 0)); hovered = nil
            offset = min(offset, max(0, roster.types.count - Self.rows))
            return .custom("sold")
        }
        if let slot = row(atX: x, y: y) { selected = slot; return .custom("soldier") }   // a click on a soldier opens the upgrade menu for him (`0x45b6f0`: the row's index, then `0x45bf20`)
        if arrowHit(x, y, at: (425, 65)) { offset = max(0, offset - 1); return .none }
        if arrowHit(x, y, at: (425, 98)) { offset = min(max(0, roster.types.count - Self.rows), offset + 1); return .none }
        switch button(in: "SelectUnits", script: "b", x: x, y: y, skipping: hiddenButtons) {
        case 29?: return .back
        case 27?: return .custom("recruit")
        default: return .none
        }
    }

    override func key(_ characters: String, code: UInt16) -> MenuAction { code == 53 ? .back : .none }
}

/// The briefing seen from inside a battle (the side button "Briefing for current mission"): the same page as before the mission, with a way back.
@MainActor
final class BriefingViewScreen: MenuScreen {
    override var buttonScript: (screen: String, script: String)? { ("Briefing", "b") }
    override var hiddenButtons: Set<Int> { page == .tips ? [2] : [3] }
    private let mission: String
    private var page = ScreenPainter.BriefingPage.full
    init(assets: GameAssets, mission: String) {
        self.mission = mission
        super.init(assets: assets)
    }

    override func draw(on canvas: Canvas, now: Double) { painter.briefing(on: canvas, mission: mission, page: page) }

    override func click(x: Int, y: Int) -> MenuAction {
        switch button(in: "Briefing", script: "b", x: x, y: y, skipping: page == .tips ? [2] : [3]) {
        case 0, 1: return .back
        case 2: page = .tips
        case 3: page = .full
        default: break
        }
        return .none
    }

    override func key(_ characters: String, code: UInt16) -> MenuAction { code == 53 ? .back : .none }
}

/// "Back to the Main Menu without saving?" (`Menu_c.lcl` `ExitObject`, texts 60-62 of `Txtmod_d`): yes or no.
@MainActor
final class ConfirmScreen: MenuScreen {
    override var buttonScript: (screen: String, script: String)? { ("ExitObject", "c") }
    override func draw(on canvas: Canvas, now: Double) {
        background("plate_2", on: canvas)
        painter.draw(screen: "ExitObject", script: "c", texts: "d", on: canvas)
    }

    override func click(x: Int, y: Int) -> MenuAction {
        switch button(in: "ExitObject", script: "c", x: x, y: y) {
        case 0: .ok
        case 1: .back
        default: .none
        }
    }

    override func key(_ characters: String, code: UInt16) -> MenuAction { code == 53 ? .back : .none }
}
