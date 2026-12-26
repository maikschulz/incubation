import Testing
@testable import IncubationKit

@Suite struct UnitSoundsTests {
    @Test func stepsGoByTheUnitsType() {
        #expect(UnitSounds.step(type: 24) == UnitSounds.Step(name: "mdecther", interval: 2, volumeEntry: 45), "the Spider")
        #expect(UnitSounds.step(type: 66)?.name == "mdecther", "the Bea'Coo")
        #expect(UnitSounds.step(type: 23)?.name == "mhuman")
        #expect(UnitSounds.step(type: 59)?.interval == 7)
        #expect(UnitSounds.step(type: 30) == nil, "a barrel has no walk")
    }

    @Test func theLoudnessEntriesComeFromTheScript() {
        #expect(GameRules(script: "SetVolumeCtrl (92, 50);").soundVolumes[92] == 50)
    }

    @Test func criesTakeTurnsAndFollowTheSpeciesAndTheResult() {
        var cries = Cries()
        #expect(cries.cry(type: 0, species: 0, killed: false) == "s_hum_0")
        #expect(cries.cry(type: 0, species: 0, killed: true) == "sp_hum_1", "a kill takes the next of the same turn")
        #expect(cries.cry(type: 50, species: 1, killed: false) == "s_ali_0")
        #expect(cries.cry(type: 50, species: 1, killed: true) == "sp_hum_1")
        #expect(cries.cry(type: 26, species: 0, killed: false) == nil, "Major Rutherford makes none")
        #expect(cries.cry(type: 0, species: 0, killed: false) == "s_hum_0", "but the turn has moved on")
        #expect(cries.cry(type: 20, species: 3, killed: true) == "explosion" && cries.cry(type: 20, species: 3, killed: false) == nil)
        #expect(cries.cry(type: 30, species: 2, killed: true) == nil)
    }

    @Test func theWeaponsSoundWhereTheShotArrives() {
        #expect(UnitSounds.impact(weapon: 2) == "ricochet")
        #expect(UnitSounds.impact(weapon: 8) == "explosion2")
        #expect(UnitSounds.impact(weapon: 25) == "aexplosion")
        #expect(UnitSounds.impact(weapon: 30) == nil, "a bayonet")
    }
}
