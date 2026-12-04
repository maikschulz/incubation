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
        #expect(roster.weapon(of: 0, rules: rules) == 2, "the first slot carries the assault rifle (cost 30)")
        let cheaper = roster.buyWeapon(0, slot: 0, rules: rules)
        #expect(cheaper, "the Light Combat Gun costs 10")
        #expect(roster.points == 40 && roster.weapon(of: 0, rules: rules) == 0)
        let again = roster.buyWeapon(0, slot: 0, rules: rules)
        #expect(!again, "it is carried already")
        let back = roster.buyWeapon(2, slot: 0, rules: rules)
        #expect(back && roster.points == 20, "and back: 40 + 10 - 30")
    }

    @Test func equipmentIsAddedOnceUpToTheLimitAndSoldForItsCost() {
        var roster = Roster(squad: [0, 0], points: 50)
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
