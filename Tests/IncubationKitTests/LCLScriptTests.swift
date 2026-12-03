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
        SetWeaponInfo (	20,	"Claws",	1,1,	100,2,	0,	0,0,0,0, 1,	0,	0, 255,	255,0,	0,	0);
        SetEquipInfo (0,	"Scan Module",	50,	0,0,0,2,0,0,	0,	"A",	0);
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

    @Test func readsWeaponAndEquipmentNames() {
        let rules = GameRules(script: script)
        #expect(rules.weaponNames == [20: "Claws"])
        #expect(rules.equipmentNames == [0: "Scan Module"])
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
        #expect(rules.equipmentNames.count == 19)
        #expect(rules.weaponNames.count == 41)
        #expect(rules.terrainClasses[2]?.name == "Wall")
        #expect(rules.unitTypes[50]?.name == "Ray'Ther")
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
