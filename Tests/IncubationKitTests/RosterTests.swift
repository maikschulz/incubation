import Foundation
import Testing
@testable import IncubationKit

@Suite struct RosterTests {
    private let rules = GameRules(script: """
        SetUnitInfo (0, "Human Soldier (1)", "A.3DI", 0, 3, 5, 3, 255, 255, 0, 0, 0, 10, 0, 18, "#");
        SetWeaponInfo ( 0, "Light Combat Gun", 1,10, 3, 2, 1, 0,0,0,0, 1, 1, 0, 7, 2, 10, 0, 0);
        SetWeaponInfo ( 1, "Advanced Combat Gun", 1,10, 3, 3, 1, 1,0,0,0, 1, 1, 0, 8, 3, 20, 1, 31);
        SetWeaponInfo ( 2, "Standard Assault Rifle", 1,20, 4, 4, 1, 3,0,0,0, 1, 1, 0, 10, 4, 30, 1, 30);
        SetEquipInfo ( 3, "Light Stimulant", 30, 1,0,0,0,1,0, 1, "C", 2);
        SetEquipInfo ( 15, "Small Medic Kit", 80, 0,0,0,0,1,0, 1, "O", 14);
        SetEquipInfo ( 17, "Hydraulic Crowbar", 200, 1,0,0,3,0,0, 99, "Q", 16);
        """)

    @Test func aWeaponReplacesTheOneCarriedAndGivesItsCostBack() {
        var roster = Roster(squad: [0], points: 20)
        roster.skillPoints[0] = 3
        #expect(roster.weapon(of: 0, rules: rules) == 2, "the first slot carries the assault rifle (cost 30)")
        let cheaper = roster.buyWeapon(0, slot: 0, rules: rules)
        #expect(cheaper, "the Light Combat Gun costs 10")
        #expect(roster.points == 40 && roster.weapon(of: 0, rules: rules) == 0)
        let again = roster.buyWeapon(0, slot: 0, rules: rules)
        #expect(!again, "it is carried already")
        let back = roster.buyWeapon(2, slot: 0, rules: rules)
        #expect(back && roster.points == 20, "and back: 40 + 10 - 30")
        #expect(roster.skills[0].lightWeapon == 3 && roster.skillPoints[0] == 0, "the rifle needs light weapon 3: three levels, a point each")
    }

    @Test func aWeaponAboveTheSoldiersSkillsNeedsTheSkillPoints() {
        var roster = Roster(squad: [0], points: 500)
        roster.loadouts[0].weapon = 0
        roster.skillPoints[0] = 2
        let short = roster.buyWeapon(2, slot: 0, rules: rules)
        #expect(!short && roster.skills[0].lightWeapon == 0 && roster.points == 500, "3 points are needed, 2 are there")
        roster.skillPoints[0] = 1
        let one = roster.buyWeapon(1, slot: 0, rules: rules)
        #expect(one && roster.skills[0].lightWeapon == 1 && roster.skillPoints[0] == 0, "the Advanced Combat Gun needs light weapon 1")
    }

    @Test func equipmentOfAGroupReplacesTheOneCarriedAndTheJetPackBringsTheScanner() {
        var roster = Roster(squad: [0], points: 1000)
        roster.loadouts[0].equipment = []
        roster.skillPoints[0] = 10
        let a = roster.buyEquipment(10, slot: 0, rules: rules2), b = roster.buyEquipment(11, slot: 0, rules: rules2)
        #expect(a && b && roster.loadouts[0].equipment == [11], "one armour at a time")
        #expect(roster.points == 1000 - 10 - 20, "both are paid for: the replaced item is not refunded (`0x45a9dd` pays the new cost only; the user's 80 - 30 = 50)")
        let jet = roster.buyEquipment(7, slot: 0, rules: rules2)
        #expect(jet && roster.loadouts[0].equipment.contains(1), "the Jet Pack sets the Long Range Scan flag")
        let points = roster.points
        let module = roster.buyEquipment(0, slot: 0, rules: rules2)
        #expect(!module && roster.points == points && roster.loadouts[0].equipment.contains(1) && !roster.loadouts[0].equipment.contains(0), "with the Jet Pack the Scan Module is not bought (`0x45a9b6`)")
    }

    @Test func thereIsNoLimitOnTheNumberOfPieces() {
        var roster = Roster(squad: [0], points: 1000)
        roster.loadouts[0].equipment = [1, 3, 5, 6, 7, 8, 9, 10, 15]
        roster.skillPoints[0] = 10
        let swap = roster.buyEquipment(11, slot: 0, rules: rules2)
        #expect(swap && roster.loadouts[0].equipment.count == 9, "another armour in its place")
        roster.loadouts[0].equipment = [1, 3, 5, 6, 7, 8, 9, 15]
        let ninth = roster.buyEquipment(11, slot: 0, rules: rules2)
        #expect(ninth && roster.loadouts[0].equipment.count == 9)
    }

    private let rules2 = GameRules(script: """
        SetEquipInfo ( 0, "Scan Module", 50, 0,0,0,2,0,0, 0, "A", 0);
        SetEquipInfo ( 1, "Long Range Scan", 100, 0,0,0,4,0,1, 3, "B", 1);
        SetEquipInfo ( 7, "Jet Pack", 190, 4,0,0,3,0,0, 4, "G", 6);
        SetEquipInfo ( 10, "Light Armor", 10, 1,0,0,0,0,0, 0, "J", 9);
        SetEquipInfo ( 11, "Standard Armor", 20, 2,0,0,0,0,0, 1, "K", 10);
        """)

    @Test func equipmentIsAddedOnceUpToTheLimitAndSoldForItsCost() {
        var roster = Roster(squad: [0, 0], points: 50)
        roster.skillPoints[1] = 10
        let had = roster.loadouts[1].equipment.count
        let bought = roster.buyEquipment(3, slot: 1, rules: rules)
        #expect(bought && roster.points == 20)
        let twice = roster.buyEquipment(3, slot: 1, rules: rules)
        #expect(!twice, "one of a kind")
        let tooDear = roster.buyEquipment(15, slot: 1, rules: rules)
        #expect(!tooDear, "80 points are not there")
        #expect(roster.points == 20 && roster.loadouts[1].equipment.count == had + 1)
        let sold = roster.sellEquipment(3, slot: 1, rules: rules)
        #expect(sold && roster.points == 50)
        let soldTwice = roster.sellEquipment(3, slot: 1, rules: rules)
        #expect(!soldTwice)
    }

    @Test func theListsOfWhatMayBeBoughtLeaveOutTheAliensOwn() {
        #expect(Roster.weaponIDs(rules) == [0, 1, 2])
        #expect(Roster.equipmentIDs(rules) == [3, 15], "the crowbar has tech level 99")
    }
}

@Suite struct CampaignStartTests {
    private let rules = GameRules(script: """
        SetUnitInfo (0, "Human Soldier (1)", "A.3DI", 0, 3, 5, 3, 255, 255, 0, 0, 0, 10, 0, 18, "#");
        SetUnitInfo (23, "Sgt. Bratt", "A_MK_0B.3DI", 0, 3, 5, 0, 255, 255, 0, 0, 0, 10, 0, 18, "#");
        SetUnitInfo (22, "Cpt. Rutherford", "A_MK_0B.3DI", 0, 4, 6, 0, 255, 255, 0, 0, 0, 10, 0, 18, "#");
        SetWeaponInfo ( 0, "Light Combat Gun", 1,10, 3, 2, 1, 0,0,0,0, 1, 1, 0, 7, 2, 10, 0, 0);
        SetEquipInfo ( 3, "Light Stimulant", 30, 1,0,0,0,1,0, 1, "C", 2);
        SetEquipInfo ( 15, "Small Medic Kit", 80, 0,0,0,0,1,0, 1, "O", 14);
        """)

    @Test func theCampaignStartsWithTheThreeSoldiersTheExecutableCreates() {
        let roster = Roster.campaignStart(rules: rules, names: ["Bratt", "West", "Maxon"], places: 4)
        #expect(roster.types == [23, 0, 0] && roster.names == ["Bratt", "West", "Maxon"])
        #expect(roster.skills[0] == Skills(lightWeapon: 1, leadership: 2) && roster.skills[1].medical == 2 && roster.skills[2].heavyWeapon == 1)
        #expect(Roster.campaignStart(rules: rules, names: [], places: 2).count == 2, "a map with two grid positions takes the first two")
        #expect(roster.name(of: 1, rules: rules) == "West")
    }

    @Test func anEmptiedNameStaysEmpty() {
        var roster = Roster.campaignStart(rules: rules, names: ["Bratt", "West", "Maxon"], places: 4)
        roster.rename(slot: 1, to: "")
        #expect(roster.name(of: 1, rules: rules) == "")
        roster.rename(slot: 1, to: "Ng")
        #expect(roster.name(of: 1, rules: rules) == "Ng")
        #expect(Roster.campaignStart(rules: rules, names: [], places: 2).name(of: 1, rules: rules) == "Human Soldier (1)", "a soldier never named has his kind's")
    }

    @Test func recruitsAreTheExecutablesFixedSoldiersAndHireOnlyWhileThereIsPlaceAndMoney() {
        var roster = Roster(squad: [], points: 1000)
        let first = roster.candidates(kind: 0, rules: rules)
        #expect(first.map(\.type) == [0, 1, 2, 3] && first == roster.candidates(kind: 0, rules: rules))
        #expect(Roster.recruitKinds.map(\.count) == [4, 5, 4, 5, 5])
        #expect(first.allSatisfy { $0.cost % 10 == 0 && $0.cost > 0 }, "the price is printed and charged rounded down to ten")
        let hired = roster.hire(first[0], name: "Squad Leader", places: 1)
        #expect(hired && roster.count == 1 && roster.points == 1000 - first[0].cost && roster.names[0] == "Squad Leader")
        #expect(roster.loadouts[0].weapon == 2 && roster.experience(of: 0) == 120 && roster.skills[0] == first[0].skills)
        let full = roster.hire(roster.candidates(kind: 0, rules: rules)[0], name: "x", places: 1)
        #expect(!full, "no grid position left")
        var poor = Roster(squad: [], points: 10)
        let broke = poor.hire(first[0], name: "x", places: 3)
        #expect(!broke && poor.count == 0)
    }

    /// "Recruit unit" without the window (`0x45b81f`, `0x4789b0`): the first weapon's cost plus 50; the options' skill points give 12 experience and 12 skill points each, nothing in a campaign.
    @Test func aBasicRecruitCostsTheFirstWeaponPlusFiftyAndTakesTheOptionsSkillPoints() {
        var roster = Roster(squad: [], points: 100)
        #expect(roster.basicRecruitCost(rules: rules) == 60)
        let first = roster.recruitBasic(rules: rules, levels: 6)
        #expect(first)
        #expect(roster.points == 40 && roster.names == ["Soldier 1"] && roster.types == [0] && roster.skillPoints == [6] && roster.experience(of: 0) == 72 && roster.skills[0] == Skills())
        let second = roster.recruitBasic(rules: rules, levels: 6)
        #expect(!second, "40 points do not reach")
        var campaign = Roster(squad: [], points: 100)
        let made = campaign.recruitBasic(rules: rules, levels: 0)
        #expect(made && campaign.skillPoints == [0] && campaign.experience(of: 0) == 0)
    }

    /// The Unit Menu's sell icon (`0x45b713`): ten times (weapon + equipment + 50) / 10, the soldier gone and the rest closed up.
    @Test func aSoldierSoldBackFetchesHisWeaponAndKitPlusFifty() {
        var roster = Roster(squad: [], points: 500)
        let first = roster.recruitBasic(rules: rules, levels: 6), second = roster.recruitBasic(rules: rules, levels: 0)
        #expect(first && second && roster.points == 380)
        roster.loadouts[0].equipment = [Loadout.Item.lightStimulant, Loadout.Item.smallMedicKit]
        #expect(roster.saleValue(of: 0, rules: rules) == 170 && roster.saleValue(of: 1, rules: rules) == 60, "10 + 30 + 80 + 50; a plain recruit fetches what he cost")
        roster.sell(slot: 0, rules: rules)
        #expect(roster.points == 550 && roster.names == ["Soldier 2"] && roster.types.count == 1 && roster.loadouts.count == 1 && roster.skillPoints == [0] && roster.experienceList?.count == 1)
    }

    /// A hired mercenary's record holds his price in tens (`0x45bb6d`); a purchase writes the value of what he carries over it (`0x45abd4`).
    @Test func aHiredMercenaryFetchesHisPriceUntilSomethingIsBoughtForHim() throws {
        var roster = Roster(squad: [], points: 2000)
        roster.techRange = 0...9
        let candidate = try #require(roster.candidates(kind: 0, rules: rules).first)
        let hired = roster.hire(candidate, name: "x", places: 3)
        #expect(hired && roster.saleValue(of: 0, rules: rules) == candidate.cost)
        roster.skillPoints[0] = 10
        let bought = roster.buyEquipment(Loadout.Item.lightStimulant, slot: 0, rules: rules)
        let carried = (rules.weapons[candidate.weapon]?.cost ?? 0) + roster.loadouts[0].equipment.reduce(0) { $0 + (rules.equipment[$1]?.cost ?? 0) }
        #expect(bought && roster.saleValue(of: 0, rules: rules) == (carried + 50) / 10 * 10 && roster.saleValue(of: 0, rules: rules) != candidate.cost)
    }

    @Test func theInstantActionDefaultsAreTheExecutables() {
        let options = InstantAction(map: "")
        #expect(options.equipmentPoints == 2000 && options.skillPoints == 6 && options.techLevel == 4 && options.mercenaryMode && !options.solitaireMode && !options.cooperative && options.timeLimit == 0)
    }

    /// `0x476260`: the price is the weapon's cost plus the pieces' costs plus the type's constant (with 0x32), the skills are what the buys needed, the skill points the largest single raise.
    @Test func aCandidateIsMadeByBuyingItsItems() throws {
        let rules = GameRules(script: """
            SetWeaponInfo ( 2, "Standard Assault Rifle", 1,20, 4, 4, 1, 3,0,0,0, 1, 1, 0, 10, 4, 30, 1, 30);
            SetEquipInfo ( 5, "Crowbar", 50, 0,0,0,2,0,0, 1, "Q", 16);
            SetEquipInfo ( 8, "Item eight", 20, 1,0,0,0,0,0, 1, "A", 2);
            SetEquipInfo ( 10, "Light Armor", 40, 0,1,0,0,0,0, 1, "B", 2);
            SetEquipInfo ( 14, "Item fourteen", 25, 0,0,0,0,0,1, 1, "C", 2);
            """)
        let leader = try #require(RecruitUnits.candidate(type: 0, rules: rules))
        let spec = try #require(RecruitUnits.specs[0])
        let sum = (rules.weapons[spec.weapon]?.cost ?? 0) + spec.equipment.reduce(0) { $0 + (rules.equipment[$1]?.cost ?? 0) } + spec.priceBase
        #expect(leader.cost == sum / 10 * 10 && leader.equipment == spec.equipment.sorted())
        let needed = spec.equipment.compactMap { rules.equipment[$0]?.requirement } + [rules.weapons[spec.weapon]?.requirement].compactMap { $0 }
        #expect(leader.skills.condition == needed.map(\.condition).max() && leader.skills.technical == needed.map(\.technical).max())
        #expect(leader.skillPoints <= leader.skills.total)
        #expect(RecruitUnits.candidate(type: 99, rules: rules) == nil)
    }

    @Test func aSaveGameSurvivesTheRoundTripThroughItsFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("incubation-saves-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SaveStore(directory: folder)
        #expect(store.all().allSatisfy { $0 == nil })
        let roster = Roster.campaignStart(rules: rules, names: ["Bratt"], places: 3)
        var instant = InstantAction(map: "_O_002")
        instant.equipmentPoints = 321
        let saved = store.save(SaveGame(title: "Test", savedAt: Date(timeIntervalSince1970: 1_000_000), mission: "_C_101", roster: roster, instant: instant), slot: 3)
        #expect(saved)
        let loaded = try #require(store.load(slot: 3))
        #expect(loaded.mission == "_C_101" && loaded.roster == roster && loaded.instant?.equipmentPoints == 321)
        #expect(store.load(slot: 2) == nil && store.load(slot: 99) == nil)
        let outside = store.save(loaded, slot: SaveStore.slots)
        #expect(!outside)
    }
}

@Suite struct CampaignTableTests {
    @Test func theFirstStepsOpenWhatTheExecutableSays() {
        let table = CampaignTable.standard
        #expect(table.steps[1] == [1, 51, 10] && table.steps[2] == [1, 52])
        #expect(table.kind(of: 51) == .battle(mission: "_C_100") && table.kind(of: 52) == .battle(mission: "_C_101"))
        #expect(table.kind(of: 55) == .battle(mission: "_C_105") && table.kind(of: 58) == .battle(mission: "_C_104"), "two places are swapped in the mission order")
        // The executable's table (0x45c538, every case read): the power-station places run 55 `_C_105` (Enter the Power Station), 56 `_C_106` (Find Dr. Reich), 57 `_C_107` (Escort Dr. Reich), 58 `_C_104` (The Portal).
        #expect(table.mission(of: 56) == "_C_106" && table.mission(of: 57) == "_C_107" && table.mission(of: 59) == "_C_108" && table.mission(of: 87) == "_C_136")
        #expect(Set((51...87).compactMap { table.mission(of: $0) }).count == 37, "every mission once")
        #expect(table.kind(of: 10) == .dialogue(sequence: 2) && table.kind(of: 1) == .upgrade(1) && table.kind(of: 90) == .battle(mission: "_C_140"))
    }

    @Test func everyOpenBattlePlaceIsOnTheCampaignMapAndHasAMission() throws {
        guard FileManager.default.fileExists(atPath: GameData.defaultRoot.path) else { return }
        let data = try GameData(root: GameData.defaultRoot)
        let first = try data.loadLevelMap("Missions/_C_XXX.lev"), second = try data.loadLevelMap("Missions/_C_YYY.lev")
        let onMap = Set(first.cells.map { Int($0.actionPoints) }).union(second.cells.map { Int($0.actionPoints) })
        for (step, places) in CampaignTable.standard.steps {
            for place in places {
                #expect(onMap.contains(place), "step \(step): place \(place)")
                if let mission = CampaignTable.standard.mission(of: place) { #expect(FileManager.default.fileExists(atPath: data.root.appendingPathComponent("Missions/\(mission).lev").path), "\(mission)") }
            }
        }
    }

    @Test func aWonBattleMovesTheCampaignOneStepOn() {
        var roster = Roster(squad: [])
        roster.begin(campaign: 1)
        #expect(roster.step == 1)
        let over = roster.completeBattle(at: 51)
        #expect(!over && roster.step == 2 && roster.done == [51])
        roster.step = 34
        let last = roster.completeBattle(at: 84)
        #expect(last, "step 34 is the last of the first campaign")
        roster.begin(campaign: 2)
        #expect(roster.step == 40 && roster.done.isEmpty)
    }

    /// The missions follow each other as their scripts chain them (`EnterNameOfNextMap`): the alternatives with one follow-up lead to it, and *The Portal* (place 58, step 8) comes before *Enter the Power Station* (place 55, step 5).
    @Test func theNextStepIsTheOneThatOffersTheScriptsFollowUp() {
        let chain = ["_C_102": "_C_104", "_C_103": "_C_104", "_C_104": "_C_105", "_C_107": "_C_108", "_C_108": "_C_110", "_C_109": "_C_111", "_C_110": "_C_112", "_C_111": "_C_112"]
        func after(_ place: Int, from step: Int) -> Int {
            var roster = Roster(squad: [])
            roster.begin(campaign: 1)
            roster.step = step
            _ = roster.completeBattle(at: place, nextMission: { chain[$0] })
            return roster.step
        }
        #expect(after(53, from: 3) == 8 && after(54, from: 3) == 8, "Way to the Power Station and Street Fight Area: The Portal")
        #expect(after(58, from: 8) == 5, "The Portal: Enter the Power Station")
        #expect(after(57, from: 7) == 9, "Escort Dr. Reich: Advance to the Fort")
        #expect(after(59, from: 9) == 11 && after(60, from: 9) == 12, "the two ways")
        #expect(after(61, from: 11) == 13 && after(62, from: 12) == 13, "In Front of the Fort")
        #expect(after(56, from: 6) == 7, "no follow-up in the table: the next step")
    }

    /// A mission's level carries its campaign step (file offset `0x223`), and every follow-up the scripts name is reached: the step after a won battle is the named mission's own.
    @Test func theStepAfterAWinIsTheFollowUpMissionsOwnStep() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let table = CampaignTable.standard
        func step(of mission: String) throws -> Int { try LevelMap(data: Data(contentsOf: data.root.appendingPathComponent("Missions/\(mission).lev"))).campaignStep }
        var checked = 0
        for place in Array(51...87) + Array(90...129) {
            // Places 85-87 name missions that are not on the disc.
            guard let mission = table.mission(of: place), FileManager.default.fileExists(atPath: data.root.appendingPathComponent("Missions/\(mission).lev").path) else { continue }
            let own = try step(of: mission)
            #expect(table.steps[own]?.contains(place) == true, "\(mission): its own step offers its place")
            guard let name = try data.loadMissionScript(forMap: "Missions/\(mission).lev").nextMission, table.steps.values.joined().contains(where: { table.mission(of: $0) == name }) else { continue }
            let next = try step(of: name)
            #expect(table.stepAfterWin(at: place, step: own, nextMission: { _ in name }) == next, "\(mission) -> \(name)")
            checked += 1
        }
        #expect(checked > 60)
    }
}

@Suite struct TechLevelTests {
    @Test func eachUpgradePlaceOffersItsOwnRangeOfTechLevels() {
        var roster = Roster(squad: [])
        #expect(roster.techRange == 0...0 && Roster.startingPoints == 100)
        roster.visitUpgradePlace(number: 2)
        #expect(roster.techRange == 0...3)
        roster.visitUpgradePlace(number: 4)
        #expect(roster.techRange == 1...1, "the range is the place's own, not a level that only rises")
        roster.visitUpgradePlace(number: 216)
        #expect(roster.techRange == 0...9 && !roster.recruitAllowed)
        roster.visitUpgradePlace(number: 6)
        #expect(!roster.recruitAllowed, "no place but 8 sets the flag")
        roster.visitUpgradePlace(number: 8)
        #expect(roster.recruitAllowed, "place 8 sets the flag of the Unit Menu's Recruit unit button")
        roster.visitUpgradePlace(number: 3)
        #expect(roster.recruitAllowed, "and the other places leave it as it was")
        roster.visitUpgradePlace(number: 216)
        #expect(!roster.recruitAllowed, "only place 216 clears it")
    }

    @Test func atTechLevelZeroOnlyTheScanModuleAndTheLightArmourAreOnOffer() throws {
        guard FileManager.default.fileExists(atPath: GameData.defaultRoot.path) else { return }
        let rules = try GameData(root: GameData.defaultRoot).loadRules()
        let names = Roster.equipmentIDs(rules, tech: 0...0).compactMap { rules.equipment[$0]?.name }
        #expect(names == ["Scan Module", "Light Armor"], "as in a real item list at the start of a campaign")
    }
}

@Suite struct CommendationTests {
    @Test func theMissionScriptsGameControl11IsTheNumberOfCommendationsAndTheRecordKeepsThem() {
        var roster = Roster(squad: [], points: 0)
        let report = MissionReport(soldiers: [], equipmentGained: 10, commendations: 2)
        roster.finish(report)
        #expect(roster.record.commendations == 2 && roster.points == 10)
        roster.finish(MissionReport(soldiers: [], equipmentGained: 0))
        #expect(roster.record.commendations == 2, "a mission without any adds none")
    }

    @Test func aCampaignStartsBrattWith17ExperienceAndTheOthersWith12ThenMissionsAddToIt() {
        var roster = Roster(squad: [GameState.heroTypeID, 0, 0])
        #expect((0..<3).map { roster.experience(of: $0) } == [17, 12, 12], "a list from before the figure was kept falls back to the starting values")
        roster.finish(MissionReport(soldiers: [.init(name: "A", kills: 2, experience: 5, survived: true), .init(name: "B", kills: 0, experience: 0, survived: false), .init(name: "C", kills: 1, experience: 3, survived: true)], equipmentGained: 0))
        #expect(roster.count == 2 && roster.experience(of: 0) == 22 && roster.experience(of: 1) == 15, "the dead soldier's figure leaves with him: \(roster.count) \(String(describing: roster.experienceList))")
    }
}

@Suite struct MissionSkillGainTests {
    /// A mission's experience is in the code's units (`+0x17` and `+0x18` take the same kill gain, `0x47b090`): the skill points to spend are `+0x18 / 12`, so 30 units are two levels and 6 left over, not 30 levels (which kept
    /// "Commend Unit" away: it needs fewer than 120 units).
    @Test func aMissionsExperienceGivesTwelfthsAsSkillLevels() {
        var roster = Roster(squad: [0, 0])
        roster.experienceList = [60, 60]
        roster.record.commendations = 2
        roster.finish(MissionReport(soldiers: [.init(name: "A", kills: 5, experience: 30, survived: true), .init(name: "B", kills: 0, experience: 5, survived: true)], equipmentGained: 0))
        #expect(roster.skillPoints == [2, 0] && roster.experience(of: 0) == 90)
        roster.finish(MissionReport(soldiers: [.init(name: "A", kills: 1, experience: 6, survived: true), .init(name: "B", kills: 0, experience: 7, survived: true)], equipmentGained: 0))
        #expect(roster.skillPoints == [3, 1], "the remainders (6 + 6, 5 + 7) are kept")
        #expect(roster.canCommend(slot: 0) && roster.canCommend(slot: 1))
    }

    @Test func theSkillPointsStopAt144Units() {
        var roster = Roster(squad: [0])
        roster.finish(MissionReport(soldiers: [.init(name: "A", kills: 9, experience: 500, survived: true)], equipmentGained: 0))
        #expect(roster.skillPoints == [12])
    }
}

@Suite struct SoldierCommendationTests {
    @Test func rankFollowsTheExperienceThresholds() {
        #expect([0, 39, 40, 59, 60, 99, 100, 144].map { Roster.rank(experience: $0) } == [0, 0, 1, 1, 2, 2, 3, 3])
    }

    @Test func aCommendationNeedsADecorationAndARank() {
        var roster = Roster(squad: [0, 0])
        roster.experienceList = [60, 20]
        #expect(!roster.canCommend(slot: 0), "no decoration to spend")
        roster.record.commendations = 3
        #expect(roster.canCommend(slot: 0) && !roster.canCommend(slot: 1), "a soldier below rank 1 cannot be commended")
        #expect(roster.commend(slot: 0) && roster.commend(slot: 0))
        #expect(!roster.canCommend(slot: 0), "two commendations for rank 2")
        #expect(roster.commendations(of: 0) == 2 && roster.commendations(of: 1) == 0)
        #expect(roster.record.commendations == 1 && roster.skillPoints[0] == 2, "each one costs a decoration and gives a skill point (12 of the executable's)")
    }

    @Test func skillPointsStopItAt120() {
        var roster = Roster(squad: [0])
        roster.experienceList = [144]
        roster.record.commendations = 5
        roster.skillPoints[0] = Roster.skillPointCap
        #expect(!roster.canCommend(slot: 0))
    }

    @Test func aDeadSoldiersCommendationsLeaveWithHim() {
        var roster = Roster(squad: [0, 0])
        roster.experienceList = [100, 100]
        roster.record.commendations = 2
        roster.commend(slot: 1)
        roster.add(type: 0, name: "New", skills: Skills(condition: 0, lightWeapon: 0, heavyWeapon: 0, technical: 0, medical: 0, leadership: 0))
        #expect(roster.commendationList == [0, 1, 0])
    }
}
