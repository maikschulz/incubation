import Foundation
import IncubationKit

/// "Overview Map" (`Menu_b.lcl` `Map`, window 10): the level from above with what a player needs to know before deploying. The legend texts are
/// `Txtmod_b` 35-43, which this install has commented out (`*%:035,...`), so the four that fit the data are written out here: the deploy positions (cells with action points 1), the objectives (the victory-point cells 80-89), the position of friendly troops
/// (units of the human players), and the enemy entry points (cells 70). The other legend texts of the file (areas to defend, movement direction, doors to
/// close, line of defence) belong to markers no data holds, so they are left out.
@MainActor
final class MapScreen: MenuScreen {
    private let map: LevelMap
    init(assets: GameAssets, map: LevelMap) {
        self.map = map
        super.init(assets: assets)
    }

    override func draw(on canvas: Canvas, now: Double) {
        background("plate_3", on: canvas)
        painter.draw(screen: "Map", script: "b", texts: "b", on: canvas)
        let area = (x: 50, y: 70, width: 340, height: 320)
        let scale = max(1, min(area.width / map.width, area.height / map.height))
        let ox = area.x + (area.width - scale * map.width) / 2, oy = area.y + (area.height - scale * map.height) / 2
        for y in 0..<map.height {
            for x in 0..<map.width {
                let cell = map.cells[y * map.width + x]
                let color: RGBA8
                switch cell.terrainClass {
                case 2: color = RGBA8(r: 70, g: 120, b: 80)
                case 3, 4: color = RGBA8(r: 5, g: 20, b: 10)
                default: color = RGBA8(r: 25, g: 60, b: 35)
                }
                canvas.fill(x: ox + x * scale, y: oy + (map.height - 1 - y) * scale, width: scale, height: scale, color)
            }
        }
        func mark(_ x: Int, _ y: Int, _ color: RGBA8) {
            canvas.fill(x: ox + x * scale, y: oy + (map.height - 1 - y) * scale, width: max(scale, 3), height: max(scale, 3), color)
        }
        let yellow = RGBA8(r: 255, g: 230, b: 60), red = RGBA8(r: 255, g: 70, b: 60), white = RGBA8(r: 240, g: 240, b: 240), blue = RGBA8(r: 90, g: 150, b: 255)
        for y in 0..<map.height {
            for x in 0..<map.width {
                switch map.cells[y * map.width + x].actionPoints {
                case 1: mark(x, y, yellow)
                case 70: mark(x, y, red)
                case 80...89: mark(x, y, blue)
                default: break
                }
            }
        }
        for unit in map.units {
            if case .human = unit.owner { mark(unit.x, unit.y, white) }
        }
        guard let font = assets.font(0) else { return }
        var y = 150
        for (text, color) in [("Your deploy positions", yellow), ("Objective(s)", blue), ("Position of friendly troops", white), ("Enemy entry point(s)", red)] {
            canvas.fill(x: 410, y: y + 2, width: 8, height: 8, color)
            canvas.draw(text: text, font: font, x: 426, y: y, style: .normal)
            y += 22
        }
    }

    override func click(x: Int, y: Int) -> MenuAction { button(in: "Map", script: "b", x: x, y: y) == 0 ? .back : .none }
    override func key(_ characters: String, code: UInt16) -> MenuAction { code == 53 ? .back : .none }
}

/// "Select Soldier" (`Menu_b.lcl` `Recruit`): the five kinds of unit on the right, five soldiers of the chosen kind on the left with their skills and what they
/// cost, a `$` icon (`buttons.LIB` sprite 54) to hire one, and the equipment points, the grid positions and the squad size at the bottom right. A hired soldier
/// joins the squad while there is a place (a grid position) for him.
@MainActor
final class RecruitScreen: MenuScreen {
    var roster: Roster
    let rules: GameRules
    let places: Int
    private var kind = 0
    private var hired = 0
    private var candidates: [Roster.Candidate] = []

    init(assets: GameAssets, roster: Roster, rules: GameRules, places: Int) {
        self.roster = roster
        self.rules = rules
        self.places = places
        super.init(assets: assets)
        candidates = roster.candidates(kind: 0, rules: rules)
    }

    private func refill() { candidates = roster.candidates(kind: kind, rules: rules, hired: hired) }

    override func draw(on canvas: Canvas, now: Double) {
        background("plate_3", on: canvas)
        painter.draw(screen: "Recruit", script: "b", texts: "b", on: canvas,
                     overrides: [3: String(roster.points), 6: String(places), 8: String(roster.count)])
        guard let small = assets.font(0), let large = assets.font(1) else { return }
        for (row, candidate) in candidates.enumerated() {
            let y = 80 + 60 * row
            if let (library, palette) = assets.library("buttons"), 54 < library.sprites.count {
                canvas.draw(library.sprites[54], palette: palette, x: 348, y: y)
            }
            canvas.draw(text: candidate.name, font: large, x: 60, y: y - 4, style: .bright)
            let s = candidate.skills
            canvas.draw(text: "CON \(s.condition)  LW \(s.lightWeapon)  HW \(s.heavyWeapon)", font: small, x: 60, y: y + 16)
            canvas.draw(text: "TS \(s.technical)  MS \(s.medical)  LS \(s.leadership)", font: small, x: 60, y: y + 30)
            canvas.draw(text: "\(candidate.cost)", font: small, x: 330, y: y + 8, align: .right, style: roster.points >= candidate.cost ? .bright : .normal)
        }
        drawNotice(on: canvas, y: 440)
    }

    override func click(x: Int, y: Int) -> MenuAction {
        notice = ""
        if x >= 344, x < 392 {
            for (row, candidate) in candidates.enumerated() where y >= 80 + 60 * row && y < 80 + 60 * row + 40 {
                if roster.count >= places { notice = "No grid position left for another soldier."; return .none }
                if roster.hire(candidate, places: places) { hired += 1; refill() } else { notice = "Not enough equipment points." }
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

/// "Item List" (`Menu_b.lcl` `ItemList`): every weapon or every item of equipment with its cost, tech level and the skill levels it needs, the selected one
/// turning on the right; one button toggles between weapons and equipment. The equipment and skill points are at the bottom left.
@MainActor
final class ItemListScreen: MenuScreen {
    private let rules: GameRules
    private let points: Int
    private let techLevel: Int
    private var weapons = true
    private var offset = 0
    private var selected = 0

    init(assets: GameAssets, rules: GameRules, points: Int, techLevel: Int = 98) {
        self.rules = rules
        self.points = points
        self.techLevel = techLevel
        super.init(assets: assets)
    }

    private var items: [Int] { weapons ? Roster.weaponIDs(rules, techLevel: techLevel) : Roster.equipmentIDs(rules, techLevel: techLevel) }
    private static let rows = 14

    override func draw(on canvas: Canvas, now: Double) {
        background("plate_3", on: canvas)
        painter.draw(screen: "ItemList", script: "b", texts: "b", on: canvas, overrides: [3: String(points), 4: "0", 1000 + 1: assets.textModule("b")[weapons ? 152 : 151] ?? ""])
        guard let small = assets.font(0) else { return }
        let list = items
        canvas.draw(text: assets.textModule("b")[weapons ? 151 : 152] ?? "", font: assets.font(1) ?? small, x: 60, y: 54, style: .amber)
        for row in 0..<Self.rows where offset + row < list.count {
            let id = list[offset + row]
            let y = 76 + row * 21
            let name = weapons ? rules.weapons[id]?.name ?? "" : rules.equipment[id]?.name ?? ""
            let cost = weapons ? rules.weapons[id]?.cost ?? 0 : rules.equipment[id]?.cost ?? 0
            let tech = weapons ? rules.weapons[id]?.techLevel ?? 0 : rules.equipment[id]?.techLevel ?? 0
            painter.field(on: canvas, text: name, x: 60, y: y, width: 8, height: 19, font: 0, selected: offset + row == selected)
            canvas.draw(text: "\(cost)", font: small, x: 370, y: y + 4, align: .right)
            canvas.draw(text: "T\(tech)", font: small, x: 396, y: y + 4, align: .right)
        }
        drawArrow(on: canvas, sprite: 30, x: 430, y: 76)
        drawArrow(on: canvas, sprite: 32, x: 430, y: 110)
        if list.indices.contains(selected) {
            let id = list[selected]
            if let (library, palette) = assets.library(weapons ? "Items/item_w\(id)" : "Items/item_e\(id)"), !library.sprites.isEmpty {
                let frame = library.sprites[Int(now * 12) % library.sprites.count]
                canvas.draw(frame, palette: palette, x: 470 + (130 - frame.width) / 2, y: 80)
            }
            let need = weapons ? rules.weapons[id]?.requirement : rules.equipment[id]?.requirement
            if let need {
                var y = 200
                for (label, value) in [("Battle Fitness", need.condition), ("Light Weapon", need.lightWeapon), ("Heavy Weapon", need.heavyWeapon),
                                       ("Technical", need.technical), ("Medical", need.medical), ("Leadership", need.leadership)] where value > 0 {
                    canvas.draw(text: "\(label) \(value)", font: small, x: 470, y: y)
                    y += 16
                }
            }
        }
    }

    override func click(x: Int, y: Int) -> MenuAction {
        let list = items
        if arrowHit(x, y, at: (430, 76)) { offset = max(0, offset - 1); return .none }
        if arrowHit(x, y, at: (430, 110)) { offset = min(max(0, list.count - Self.rows), offset + 1); return .none }
        if x >= 60, x < 316, y >= 76 { let row = (y - 76) / 21; if row < Self.rows, offset + row < list.count { selected = offset + row }; return .none }
        switch button(in: "ItemList", script: "b", x: x, y: y) {
        case 0: return .back
        case 1: weapons.toggle(); offset = 0; selected = 0
        default: break
        }
        return .none
    }

    override func key(_ characters: String, code: UInt16) -> MenuAction { code == 53 ? .back : .none }
}

/// The briefing seen from inside a battle (the side button "Briefing for current mission"): the same page as before the mission, with a way back.
@MainActor
final class BriefingViewScreen: MenuScreen {
    private let mission: String
    private var page = ScreenPainter.BriefingPage.full
    init(assets: GameAssets, mission: String) {
        self.mission = mission
        super.init(assets: assets)
    }

    override func draw(on canvas: Canvas, now: Double) { painter.briefing(on: canvas, mission: mission, page: page) }

    override func click(x: Int, y: Int) -> MenuAction {
        switch button(in: "Briefing", script: "b", x: x, y: y, skipping: page == .tips ? [3] : [2]) {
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
