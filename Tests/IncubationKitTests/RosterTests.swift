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
        roster.skillPoints[0] = 36
        #expect(roster.weapon(of: 0, rules: rules) == 2, "the first slot carries the assault rifle (cost 30)")
        let cheaper = roster.buyWeapon(0, slot: 0, rules: rules)
        #expect(cheaper, "the Light Combat Gun costs 10")
        #expect(roster.points == 40 && roster.weapon(of: 0, rules: rules) == 0)
        let again = roster.buyWeapon(0, slot: 0, rules: rules)
        #expect(!again, "it is carried already")
        let back = roster.buyWeapon(2, slot: 0, rules: rules)
        #expect(back && roster.points == 20, "and back: 40 + 10 - 30")
        #expect(roster.skills[0].lightWeapon == 3 && roster.skillPoints[0] == 0, "the rifle needs light weapon 3: three levels at 12 points each")
    }

    @Test func aWeaponAboveTheSoldiersSkillsNeedsTheSkillPoints() {
        var roster = Roster(squad: [0], points: 500)
        roster.loadouts[0].weapon = 0
        roster.skillPoints[0] = 35
        let short = roster.buyWeapon(2, slot: 0, rules: rules)
        #expect(!short && roster.skills[0].lightWeapon == 0 && roster.points == 500, "36 points are needed, 35 are there")
        roster.skillPoints[0] = 12
        let one = roster.buyWeapon(1, slot: 0, rules: rules)
        #expect(one && roster.skills[0].lightWeapon == 1 && roster.skillPoints[0] == 0, "the Advanced Combat Gun needs light weapon 1")
    }

    @Test func equipmentOfAGroupReplacesTheOneCarriedAndTheJetPackBringsTheScanner() {
        var roster = Roster(squad: [0], points: 1000)
        roster.loadouts[0].equipment = []
        roster.skillPoints[0] = 1000
        let a = roster.buyEquipment(10, slot: 0, rules: rules2), b = roster.buyEquipment(11, slot: 0, rules: rules2)
        #expect(a && b && roster.loadouts[0].equipment == [11], "one armour at a time; the first one's cost comes back")
        #expect(roster.points == 1000 - 20)
        let jet = roster.buyEquipment(7, slot: 0, rules: rules2)
        #expect(jet && roster.loadouts[0].equipment.contains(1), "the Jet Pack sets the Long Range Scan flag")
    }

    private let rules2 = GameRules(script: """
        SetEquipInfo ( 1, "Long Range Scan", 100, 0,0,0,4,0,1, 3, "B", 1);
        SetEquipInfo ( 7, "Jet Pack", 190, 4,0,0,3,0,0, 4, "G", 6);
        SetEquipInfo ( 10, "Light Armor", 10, 1,0,0,0,0,0, 0, "J", 9);
        SetEquipInfo ( 11, "Standard Armor", 20, 2,0,0,0,0,0, 1, "K", 10);
        """)

    @Test func equipmentIsAddedOnceUpToTheLimitAndSoldForItsCost() {
        var roster = Roster(squad: [0, 0], points: 50)
        roster.skillPoints[1] = 100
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
        """)

    @Test func theCampaignStartsWithTheThreeSoldiersTheExecutableCreates() {
        let roster = Roster.campaignStart(rules: rules, names: ["Bratt", "West", "Maxon"], places: 4)
        #expect(roster.types == [23, 0, 0] && roster.names == ["Bratt", "West", "Maxon"])
        #expect(roster.skills[0] == Skills(lightWeapon: 1, leadership: 2) && roster.skills[1].medical == 2 && roster.skills[2].heavyWeapon == 1)
        #expect(Roster.campaignStart(rules: rules, names: [], places: 2).count == 2, "a map with two grid positions takes the first two")
        #expect(roster.name(of: 1, rules: rules) == "West")
    }

    @Test func recruitsAreTheSameEveryTimeAndHireOnlyWhileThereIsPlaceAndMoney() {
        var roster = Roster(squad: [], points: 1000)
        let first = roster.candidates(kind: 0, rules: rules)
        #expect(first.count == 5 && first == roster.candidates(kind: 0, rules: rules))
        #expect(first.allSatisfy { $0.cost >= 40 })
        let hired = roster.hire(first[0], places: 1)
        #expect(hired && roster.count == 1 && roster.points == 1000 - first[0].cost && roster.names[0] == first[0].name)
        let full = roster.hire(roster.candidates(kind: 0, rules: rules)[0], places: 1)
        #expect(!full, "no grid position left")
        var poor = Roster(squad: [], points: 10)
        let broke = poor.hire(first[0], places: 3)
        #expect(!broke && poor.count == 0)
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
