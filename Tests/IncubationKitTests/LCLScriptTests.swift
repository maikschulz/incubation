import Foundation
import Testing
@testable import IncubationKit

private func inverted(_ text: String) -> Data {
    Data(text.unicodeScalars.map { ~UInt8(truncatingIfNeeded: $0.value) })
}

@Suite struct LCLScriptTests {
    @Test func decodesInvertedText() {
        #expect(LCLScript.decode(inverted("[LCL]\r\nSetX (1);")) == "[LCL]\r\nSetX (1);")
    }

    @Test func leavesPlainTextAlone() {
        #expect(LCLScript.decode(Data("[LCL]\r\nSetX (1);".utf8)) == "[LCL]\r\nSetX (1);")
    }

    @Test func decodesNonASCIIAsWindows1252() {
        // 0xE4 is "ä" in Windows-1252; stored inverted like the rest of the file.
        let data = Data("Sch".utf8.map { ~$0 } + [~0xE4, ~UInt8(ascii: "n")])
        #expect(LCLScript.decode(data) == "Schän")
    }

    @Test func parsesNumbersAndQuotedText() {
        let statements = LCLScript.statements(in: #"SetEquipInfo (3, "Light Stimulant", 30, 1, "C", 2);"#)

        #expect(statements.count == 1)
        #expect(statements[0].name == "SetEquipInfo")
        #expect(statements[0].arguments == [.number(3), .text("Light Stimulant"), .number(30), .number(1), .text("C"), .number(2)])
    }

    @Test func ignoresCommentsBlankLinesAndSectionHeaders() {
        let text = """
            [LCL]
            *  SetOld (1);
            ****************

            SetA (1);  * trailing comment, SetB (2);
            """
        #expect(LCLScript.statements(in: text).map(\.name) == ["SetA"])
    }

    @Test func keepsStarsAndCommasInsideQuotes() {
        let statements = LCLScript.statements(in: #"SetWeaponInfo2 (47, "W_LSRXB_0",14, "*");  * (x) Laser"#)
        #expect(statements[0].arguments == [.number(47), .text("W_LSRXB_0"), .number(14), .text("*")])

        let comma = LCLScript.statements(in: #"SetUnitInfo (1, "Smith, John", 2);"#)
        #expect(comma[0].text(at: 1) == "Smith, John")
    }

    @Test func parsesNegativeNumbersAndKeepsUnknownTokensAsText() {
        let statements = LCLScript.statements(in: "SetY (-5, 1.50e, 07);")
        #expect(statements[0].arguments == [.number(-5), .text("1.50e"), .number(7)])
    }

    @Test func skipsMalformedLines() {
        #expect(LCLScript.statements(in: "SetBroken (1, 2").isEmpty)
        #expect(LCLScript.statements(in: "no parentheses here;").isEmpty)
    }

    @Test func accessorsReturnNilForTheWrongKind() {
        let statement = LCLScript.statements(in: #"SetZ (1, "a");"#)[0]
        #expect(statement.number(at: 0) == 1)
        #expect(statement.text(at: 0) == nil)
        #expect(statement.text(at: 1) == "a")
        #expect(statement.number(at: 5) == nil)
    }
}

@Suite struct GameRulesTests {
    private let script = """
        [LCL]
        SetCtrlMapInfo ( 2,		2,		255,	255,	"Wall");
        SetCtrlMapInfo (4,	4,	255,	0,	"Deep Hole");
        SetUnitInfo (50,	"Ray'Ther",	"A_MK_0B.3DI",	255,6,	2,	255,0,		0,		20,		0,	1,	1,	0,	18,	"A");
        SetUnitInfo (51,	"Gore'Ther",	"A_MK_0B.3DI",	255,2,	4,	255,100,	0,		21,		0,	1,	2,	0,	19,	"B");
        SetWeaponInfo (	3,	"Sniper Rifle",	1,30,	20,	4,	1,	3,0,1,0, 1,	1,	1,	15,	4,	40,	0,  0);
        SetWeaponInfo (	20,	"Claws",	1,1,	100,2,	0,	0,0,0,0, 1,	0,	0, 255,	255,0,	0,	0);
        SetEquipInfo (0,	"Scan Module",	50,	0,0,0,2,0,0,	0,	"A",	0);
        SetEquipInfo (14,	"Servo System",	30,	2,0,0,2,1,0,	1,	"N",	13);
        SetVolumeCtrl (00,100);
        """

    @Test func readsTerrainClasses() {
        let rules = GameRules(script: script)
        #expect(rules.terrainClasses.count == 2)
        #expect(rules.terrainClasses[2]?.name == "Wall")
        #expect(rules.terrainClasses[2]?.delay == 255)
        #expect(rules.terrainClasses[4]?.cover == 0)
    }

    @Test func readsUnitTypesColumnByColumn() {
        let ray = GameRules(script: script).unitTypes[50]
        #expect(ray?.name == "Ray'Ther")
        #expect(ray?.modelFile == "A_MK_0B.3DI")
        #expect(ray?.player == 255)
        #expect(ray?.movementPoints == 6)
        #expect(ray?.hitPoints == 2)
        #expect(ray?.firePoints == 255)
        #expect(ray?.frontArmour == 0 && ray?.rearArmour == 0)
        #expect(ray?.defaultWeapon == 20)
        #expect(ray?.special == 0 && ray?.species == 1 && ray?.experience == 1 && ray?.size == 0)
        #expect(ray?.height == 18)
        #expect(ray?.key == "A")
        #expect(GameRules(script: script).unitTypes[51]?.frontArmour == 100)
    }

    @Test func readsWeaponsColumnByColumn() {
        let sniper = GameRules(script: script).weapons[3]
        #expect(sniper?.name == "Sniper Rifle")
        #expect(sniper?.rangeMin == 1 && sniper?.rangeMax == 30)
        #expect(sniper?.accuracy == 20 && sniper?.damage == 4 && sniper?.defenseModifier == 1)
        // The file lists LW, HW, TS, CON; Skills orders them CON, LW, HW, TS.
        #expect(sniper?.requirement == Skills(condition: 0, lightWeapon: 3, heavyWeapon: 0, technical: 1))
        #expect(sniper?.actionPoints == 1 && sniper?.type == 1 && sniper?.techLevel == 1)
        #expect(sniper?.ammunition == 15 && sniper?.heat == 4 && sniper?.cost == 40)
        #expect(sniper?.special == 0 && sniper?.parameter == 0)
        #expect(GameRules(script: script).weapons.count == 2)
    }

    @Test func readsEquipmentColumnByColumn() {
        let servo = GameRules(script: script).equipment[14]
        #expect(servo?.name == "Servo System")
        #expect(servo?.cost == 30)
        #expect(servo?.requirement == Skills(condition: 2, lightWeapon: 0, heavyWeapon: 0, technical: 2, medical: 1, leadership: 0))
        #expect(servo?.requirement.total == 5)
        #expect(servo?.techLevel == 1 && servo?.key == "N" && servo?.icon == 13)
        #expect(GameRules(script: script).equipment[0]?.name == "Scan Module")
    }

    @Test func skillsCompareLevelByLevel() {
        let unit = Skills(condition: 2, lightWeapon: 4, technical: 2, medical: 1)
        #expect(unit.satisfies(Skills(condition: 2, technical: 2, medical: 1)))
        #expect(!unit.satisfies(Skills(heavyWeapon: 1)))
        #expect(Skills().satisfies(Skills()))
    }

    @Test func ignoresUnitDefinitionsWithTheWrongShape() {
        let rules = GameRules(script: #"SetUnitInfo (1, "Short", "x.3DI", 1, 2, 3);"#)
        #expect(rules.unitTypes.isEmpty)
    }
}

/// Runs against the real install when it is present.
@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct OriginalRulesTests {
    @Test func infoLclDefinesTheExpectedTables() throws {
        let rules = try GameData(root: GameData.defaultRoot).loadRules()

        #expect(rules.unitTypes.count == 36)
        #expect(rules.terrainClasses.count == 11)
        #expect(rules.equipment.count == 19)
        #expect(rules.weapons.count == 41)
        #expect(rules.terrainClasses[2]?.name == "Wall")
        #expect(rules.unitTypes[50]?.name == "Ray'Ther")
    }

    /// The numbers below are printed in the manual and weapons handbook ("Costs 10 Skills 0, Range 1-10,
    /// Damage 2, Accuracy 3%, Action Pts 1, Ammo 7/7", "Costs 40 Skills 4, Range 1-30", ...).
    @Test func weaponsAndEquipmentMatchTheHandbooks() throws {
        let rules = try GameData(root: GameData.defaultRoot).loadRules()

        let gun = try #require(rules.weapons[0])
        #expect(gun.name == "Light Combat Gun" && gun.cost == 10 && gun.requirement.total == 0)
        #expect(gun.rangeMin == 1 && gun.rangeMax == 10 && gun.damage == 2 && gun.accuracy == 3)
        #expect(gun.actionPoints == 1 && gun.ammunition == 7)

        let sniper = try #require(rules.weapons[3])
        #expect(sniper.cost == 40 && sniper.requirement.total == 4 && sniper.rangeMax == 30)
        let doubleFire = try #require(rules.weapons[4])
        #expect(doubleFire.cost == 50 && doubleFire.requirement.total == 5 && doubleFire.rangeMax == 20)

        // "Scan Module  Costs 50 Skills 2", "Light Stimulants Costs 30 Skills 2", "Jet Pack Costs 190 Skills 7"
        #expect(rules.equipment[0]?.cost == 50 && rules.equipment[0]?.requirement.total == 2)
        #expect(rules.equipment[3]?.cost == 30 && rules.equipment[3]?.requirement.total == 2)
        #expect(rules.equipment[7]?.cost == 190 && rules.equipment[7]?.requirement.total == 7)
    }

    @Test func everyMapUnitAndTerrainClassIsDefinedByTheRules() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let rules = try data.loadRules()

        for path in try data.missionPaths() {
            let map = try data.loadLevelMap(path)
            for unit in map.units { #expect(rules.unitTypes[unit.typeID] != nil, "\(path): unit type \(unit.typeID)") }
            let classes = Set(map.cells.map { Int($0.terrainClass) })
            for terrain in classes { #expect(rules.terrainClasses[terrain] != nil, "\(path): terrain class \(terrain)") }
        }
    }

    @Test func unitRecordsAgreeWithTheirTypeDefinitions() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let rules = try data.loadRules()
        var owners = (checked: 0, agreeing: 0), movement = (checked: 0, agreeing: 0), names = (checked: 0, agreeing: 0)

        for path in try data.missionPaths() {
            for unit in try data.loadLevelMap(path).units {
                guard let type = rules.unitTypes[unit.typeID] else { continue }
                names.checked += 1
                if unit.name == type.name { names.agreeing += 1 }
                if type.player == 252 || type.player == 255 {
                    owners.checked += 1
                    if (unit.owner == .equipment) == (type.player == 252) && (unit.owner == .computer) == (type.player == 255) { owners.agreeing += 1 }
                }
                if type.movementPoints != 0 {
                    movement.checked += 1
                    if unit.movementPoints == type.movementPoints { movement.agreeing += 1 }
                }
            }
        }
        // Measured: owner 100%, instance name = type name for 98%, movement points 85% (missions tweak them).
        #expect(owners.agreeing == owners.checked, "owner byte vs type.player")
        #expect(Double(names.agreeing) / Double(names.checked) > 0.95)
        #expect(Double(movement.agreeing) / Double(movement.checked) > 0.8)
    }
}

/// The inventory fields were found by testing hypotheses against the game's own tables; these tests
/// keep those hypotheses honest. Thresholds sit just under the measured rates (missions sometimes
/// hand out items directly, so none of these is 100%).
@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct OriginalInventoryTests {
    private func allUnits() throws -> (rules: GameRules, units: [LevelMap.Unit]) {
        let data = try GameData(root: GameData.defaultRoot)
        let units = try data.missionPaths().flatMap { try data.loadLevelMap($0).units }
        return (try data.loadRules(), units)
    }

    @Test func equipmentFlagsOnlyPointAtDefinedEquipment() throws {
        let (rules, units) = try allUnits()
        // Equipment id 2 is skipped in Info.lcl, and no unit ever has its flag set: a shifted offset would.
        for unit in units { for id in unit.equipment { #expect(rules.equipment[id] != nil, "\(unit.name): equipment \(id)") } }
        #expect(units.contains { !$0.equipment.isEmpty })
    }

    @Test func ammunitionMatchesTheWeaponAndDoublesWithAnAmmoPack() throws {
        let (rules, units) = try allUnits()
        let ammoPack = 6
        var withPack = (ok: 0, total: 0), without = (ok: 0, total: 0)
        for unit in units {
            guard let weapon = rules.weapons[unit.weapon], weapon.ammunition != 255 else { continue }
            if unit.equipment.contains(ammoPack) {
                withPack.total += 1
                if unit.ammunition == 2 * weapon.ammunition { withPack.ok += 1 }
            } else {
                without.total += 1
                if unit.ammunition == weapon.ammunition { without.ok += 1 }
            }
        }
        // Measured: 36 of 38 doubled, 642 of 672 equal.
        #expect(withPack.total >= 30 && Double(withPack.ok) / Double(withPack.total) > 0.9, "\(withPack)")
        #expect(Double(without.ok) / Double(without.total) > 0.9, "\(without)")
    }

    @Test func humanSkillsUsuallyCoverTheirEquipmentAndWeapon() throws {
        let (rules, units) = try allUnits()
        var equipment = (ok: 0, total: 0), weapon = (ok: 0, total: 0)
        for unit in units {
            guard case .human = unit.owner, let carried = rules.weapons[unit.weapon] else { continue }
            let needed = unit.equipment.compactMap { rules.equipment[$0]?.requirement }
            equipment.total += 1
            if needed.allSatisfy({ unit.skills.satisfies($0) }) { equipment.ok += 1 }
            weapon.total += 1
            if unit.skills.satisfies(carried.requirement) { weapon.ok += 1 }
        }
        // Measured: 387 of 427 and 404 of 427.
        #expect(Double(equipment.ok) / Double(equipment.total) > 0.85, "\(equipment)")
        #expect(Double(weapon.ok) / Double(weapon.total) > 0.9, "\(weapon)")
    }

    /// Armour comes from the armour item carried, not from the unit: none is 0/0, and the manual's
    /// "Attack Armor ... no back protection" shows up as a rear value of 0.
    @Test func armourItemsDetermineArmourValues() throws {
        let (rules, units) = try allUnits()
        let expected: [(item: Int, front: Int, rear: Int)] = [(10, 3, 2), (11, 4, 2), (12, 5, 0), (13, 6, 4)]
        let armourItems = Set(expected.map(\.item))
        let humans = units.filter { if case .human = $0.owner { true } else { false } }

        for entry in expected {
            let carriers = humans.filter { $0.equipment.filter(armourItems.contains) == [entry.item] }
            let matching = carriers.filter { $0.frontArmour == entry.front && $0.rearArmour == entry.rear }
            #expect(carriers.count >= 10, "\(rules.equipment[entry.item]?.name ?? "?"): only \(carriers.count) carriers")
            #expect(Double(matching.count) / Double(carriers.count) > 0.9, "\(rules.equipment[entry.item]?.name ?? "?"): \(matching.count) of \(carriers.count)")
        }
        let bare = humans.filter { $0.equipment.allSatisfy { !armourItems.contains($0) } }
        #expect(Double(bare.filter { $0.frontArmour == 0 && $0.rearArmour == 0 }.count) / Double(bare.count) > 0.85)
    }

    @Test func aliensCarryNoSkillsOrEquipment() throws {
        let (_, units) = try allUnits()
        let aliens = units.filter { $0.owner == .computer }
        #expect(aliens.count > 1000)
        #expect(aliens.filter { $0.skills.total != 0 }.count < aliens.count / 50)
        #expect(aliens.filter { !$0.equipment.isEmpty }.count < aliens.count / 50)
    }
}
