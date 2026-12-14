import Foundation
import Testing
@testable import IncubationKit

private let sample = """
    [LCL]
    * a comment
    >EnvVarCmpNum(_A_Calltype,01);  Goto(NextPlayer); <
    >EnvVarCmpNum(_A_Calltype,5);  Goto(NextTurn); <
    :Use;
    >EnvVarCmpNum (_B,14);
     &EnvVarCmpNum (_C,26);
     |HeroKilled (0);
    MoveCamera (12,20,16,19,10);   * trailing comment
      SetActPt (14,26,0);
    <
    SetGameControl (0,0);
    [END]
    :NextTurn:
    * SetActPt (disabled,1,100);
    >EnvVarGreaterNum (_B,1);
    InsertUnit (255,50,"",2,0,19,29,7);
    <
    >VarCmpNum (_F,1);
    SetVarNum (_E,5);
    [END]
    :InitMap;
    EnterNameOfNextMap ("_C_118");
    CDTrackProgram ("6.5.3");
    [END]
    """

@Suite struct MissionScriptTests {
    @Test func splitsTheFileIntoSections() {
        let script = MissionScript(text: sample)
        #expect(script.sections.map(\.name) == ["", "Use", "NextTurn", "InitMap"])
        #expect(script.unparsed.isEmpty)
        #expect(script.section(named: "nextturn") != nil, "section lookup ignores case")
        #expect(script.section(named: "Missing") == nil)
    }

    @Test func readsTheDispatcherRulesWithRuleAndActionOnOneLine() {
        let dispatcher = MissionScript(text: sample).section(named: "")
        #expect(dispatcher?.rules.count == 2)
        #expect(dispatcher?.rules[0].conditions.map(\.command.name) == ["EnvVarCmpNum"])
        #expect(dispatcher?.rules[0].conditions[0].command.arguments == [.text("_A_Calltype"), .number(1)])
        #expect(dispatcher?.rules[0].actions == [MissionScript.Command(name: "Goto", arguments: [.text("NextPlayer")])])
    }

    @Test func keepsConditionConnectorsInOrder() throws {
        let rule = try #require(MissionScript(text: sample).section(named: "Use")?.rules.first)
        #expect(rule.conditions.map(\.connector) == [.first, .and, .or])
        #expect(rule.conditions.map(\.command.name) == ["EnvVarCmpNum", "EnvVarCmpNum", "HeroKilled"])
        #expect(rule.actions.map(\.name) == ["MoveCamera", "SetActPt"])
    }

    @Test func distinguishesActionsInsideAndOutsideRules() throws {
        let use = try #require(MissionScript(text: sample).section(named: "Use"))
        #expect(use.rules.count == 1)
        #expect(use.commands.map(\.name) == ["SetGameControl"])
        #expect(use.allActions.map(\.name) == ["MoveCamera", "SetActPt", "SetGameControl"])
    }

    @Test func aHashTurnsTheRulesVerdictRound() throws {
        let section = try #require(MissionScript(text: """
            :MoveUnit:
            >NoUnitOnField (6,15);
             |NoUnitOnField (12,7);
              SetActPt (0,1,101);
            # SetActPt (0,1,100);
            <
            SetGameControl (0,0);
            [END]
            """).section(named: "MoveUnit"))
        #expect(section.rules.count == 1)
        #expect(section.rules[0].actions.map { $0.number(at: 2) } == [101])
        #expect(section.rules[0].elseActions.map { $0.number(at: 2) } == [100])
        #expect(section.commands.map(\.name) == ["SetGameControl"], "the rule ends at '<'")
    }

    @Test func closesARuleThatIsMissingItsTerminator() throws {
        let nextTurn = try #require(MissionScript(text: sample).section(named: "NextTurn"))
        #expect(nextTurn.rules.count == 2, "the second rule ends at [END], not at a '<'")
        #expect(nextTurn.rules[1].actions.map(\.name) == ["SetVarNum"])
    }

    @Test func readsSpawnArgumentsAsNumbersAndText() throws {
        let spawn = try #require(MissionScript(text: sample).section(named: "NextTurn")?.rules.first?.actions.first)
        #expect(spawn.name == "InsertUnit")
        #expect(spawn.arguments == [.number(255), .number(50), .text(""), .number(2), .number(0), .number(19), .number(29), .number(7)])
        #expect(spawn.number(at: 5) == 19)
        #expect(spawn.number(at: 2) == nil)
    }

    @Test func exposesNextMissionAndMusic() {
        let script = MissionScript(text: sample)
        #expect(script.nextMission == "_C_118")
        #expect(script.musicProgram == [6, 5, 3])
        #expect(MissionScript(text: ":InitMap;\n[END]").nextMission == nil)
        #expect(MissionScript(text: ":InitMap;\n[END]").musicProgram.isEmpty)
    }

    @Test func skipsTheLeadingControlByte() {
        #expect(MissionScript(text: "\u{01}[LCL]\n:Use;\n[END]").unparsed.isEmpty)
    }

    @Test func reportsLinesItCannotParse() {
        let script = MissionScript(text: ":Use;\nthis is not a statement\nSetX (1);\n[END]")
        #expect(script.unparsed == ["this is not a statement"])
        #expect(script.section(named: "Use")?.allActions.map(\.name) == ["SetX"])
    }

    @Test func keepsQuotedTextWithStarsAndCommas() {
        let script = MissionScript(text: #":Use;\#nSay ("Hi, * there", 3);\#n[END]"#)
        #expect(script.section(named: "Use")?.allActions.first?.arguments == [.text("Hi, * there"), .number(3)])
    }

    @Test func outlineReadsLikeTheScript() {
        let outline = MissionScript(text: sample).outline()
        #expect(outline.contains(":Use"))
        #expect(outline.contains("if  EnvVarCmpNum(_B, 14)"))
        #expect(outline.contains("and EnvVarCmpNum(_C, 26)"))
        #expect(outline.contains("or  HeroKilled(0)"))
        #expect(outline.contains("InsertUnit(255, 50, \"\", 2, 0, 19, 29, 7)"))
    }
}

/// Runs against the real install when it is present.
@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct OriginalMissionScriptTests {
    private func scripts() throws -> (data: GameData, items: [(path: String, map: LevelMap, script: MissionScript)]) {
        let data = try GameData(root: GameData.defaultRoot)
        let items = try data.missionPaths().map { path in
            (path, try data.loadLevelMap(path), try data.loadMissionScript(forMap: path))
        }
        return (data, items)
    }

    @Test func everyShippedScriptParsesCompletely() throws {
        let (_, items) = try scripts()
        #expect(items.count == 153)
        for item in items { #expect(item.script.unparsed.isEmpty, "\(item.path): \(item.script.unparsed.prefix(2))") }
    }

    @Test func theVocabularyIsTheOneWeStudied() throws {
        let (_, items) = try scripts()
        let actions = Set(items.flatMap { $0.script.allActions.map(\.name) })
        let conditions = Set(items.flatMap { $0.script.allConditions.map(\.name) })
        #expect(actions.count == 54, "\(actions.count) action kinds")
        #expect(conditions.count == 12, "\(conditions.count) condition kinds")
        #expect(actions.isSuperset(of: ["InsertUnit", "SetGameControl", "EnterNameOfNextMap", "CDTrackProgram", "MoveCamera"]))
        #expect(conditions.isSuperset(of: ["EnvVarCmpNum", "VarCmpNum", "UnitOnField", "HeroKilled"]))
    }

    /// Way to the Fort B's script opens its three grates with no camera command; the loader adds one before each (`MissionScript.addedGrateViews`).
    @Test func theGratesOfWayToTheFortBAreFramed() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let actions = try #require(try data.loadMissionScript(forMap: "Missions/_C_111.lev").section(named: "NextTurn")).allActions
        let openings = actions.indices.filter { actions[$0].name == "OpenTube" }
        #expect(openings.count == 3)
        for index in openings {
            let camera = try #require(index > 0 ? actions[index - 1] : nil)
            #expect(camera.name == "MoveCamera")
            #expect(camera.number(at: 2) == actions[index].number(at: 0) && camera.number(at: 3) == actions[index].number(at: 1), "\(camera.source) aims at another cell than \(actions[index].source)")
        }
    }

    @Test func everyGotoPointsAtASectionOfTheSameScript() throws {
        let (_, items) = try scripts()
        for item in items {
            for goto in item.script.allActions where goto.name == "Goto" {
                let target = goto.text(at: 0) ?? ""
                #expect(item.script.section(named: target) != nil, "\(item.path): Goto(\(target))")
            }
        }
    }

    @Test func everySpawnedUnitIsARealTypeInsideTheMap() throws {
        let (data, items) = try scripts()
        let rules = try data.loadRules()
        var spawns = 0
        for item in items {
            for spawn in item.script.allActions where spawn.name == "InsertUnit" || spawn.name == "InsertUnitWithGroup" {
                spawns += 1
                // InsertUnit (player, unit type, name, ?, ?, x, y, ?)
                let type = spawn.number(at: 1) ?? -1
                #expect(rules.unitTypes[type] != nil, "\(item.path): \(spawn.source)")
                if let x = spawn.number(at: 5), let y = spawn.number(at: 6) {
                    #expect(x < item.map.width && y < item.map.height, "\(item.path): \(spawn.source) outside \(item.map.width)x\(item.map.height)")
                }
            }
        }
        #expect(spawns > 400)
    }

    @Test func scriptsAndMapHeadersAgreeOnTheNextMission() throws {
        let (_, items) = try scripts()
        let existing = Set(items.map { URL(fileURLWithPath: $0.path).deletingPathExtension().lastPathComponent.uppercased() })
        var named = 0, agreeing = 0
        for item in items {
            guard let next = item.script.nextMission else { continue }
            named += 1
            #expect(existing.contains(next.uppercased()), "\(item.path) -> \(next) is not shipped")
            if next == item.map.followUpMission { agreeing += 1 }
        }
        // Measured: 73 of 74. _C_161's script goes to _C_163 although its header says _C_162.
        #expect(named == 74)
        #expect(agreeing >= 72, "\(agreeing) of \(named)")
    }

    @Test func musicProgramsNameExistingTracks() throws {
        let (data, items) = try scripts()
        var programs = 0
        for item in items where !item.script.musicProgram.isEmpty {
            programs += 1
            for track in item.script.musicProgram {
                let file = "music/Track\(String(format: "%02d", track)).ogg"
                #expect((try? data.url(for: file)) != nil, "\(item.path): CD track \(track)")
            }
        }
        #expect(programs > 100)
    }

    /// Scripts address map fields by position; those fields carry values the map file stores.
    @Test func cellsTheScriptsAddressHoldActionPoints() throws {
        let (_, items) = try scripts()
        var addressed = 0, withValue = 0, all = 0, allWithValue = 0
        for item in items {
            let map = item.map
            all += map.cells.count
            allWithValue += map.cells.filter { $0.actionPoints != 0 }.count
            var points = Set<[Int]>()
            for command in item.script.allActions {
                switch command.name {
                case "SetActPt": if let x = command.number(at: 0), let y = command.number(at: 1) { points.insert([x, y]) }
                case "GetActPt": if let x = command.number(at: 1), let y = command.number(at: 2) { points.insert([x, y]) }
                default: break
                }
            }
            for point in points where point[0] < map.width && point[1] < map.height {
                addressed += 1
                if map.cell(x: point[0], y: point[1]).actionPoints != 0 { withValue += 1 }
            }
        }
        // Measured: 188 of 218 (86%) against 2.8% of all cells.
        #expect(addressed > 200)
        #expect(Double(withValue) / Double(addressed) > 0.8, "\(withValue) of \(addressed)")
        #expect(Double(allWithValue) / Double(all) < 0.05)
    }

    /// Each scenery command is aimed at one kind of object, and the object word tells which.
    @Test func sceneryCommandsTargetCellsWithAFixedObjectNumber() throws {
        let (_, items) = try scripts()
        let expected: [String: Int] = ["Barrier": 12, "OpenPlantTube": 6, "FixedStatue": 28, "CrushWall": 12]
        var seen: [String: (match: Int, total: Int)] = [:]
        for item in items {
            for command in item.script.allActions {
                guard let number = expected[command.name], let x = command.number(at: 0), let y = command.number(at: 1),
                      x < item.map.width, y < item.map.height else { continue }
                var entry = seen[command.name] ?? (0, 0)
                entry.total += 1
                if item.map.cell(x: x, y: y).objectNumber == number { entry.match += 1 }
                seen[command.name] = entry
            }
        }
        // Measured: Barrier 164 of 164, OpenPlantTube 65 of 71, FixedStatue 20 of 21, CrushWall 9 of 9.
        for (name, _) in expected {
            let entry = try #require(seen[name], "no \(name) in any script")
            #expect(entry.total >= 9 && Double(entry.match) / Double(entry.total) > 0.85, "\(name): \(entry)")
        }
    }
}
