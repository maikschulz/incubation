import Testing
@testable import IncubationKit

@Suite struct BestUnitsTests {
    private func soldier(_ name: String, kills: Int, survived: Bool = true) -> MissionReport.Soldier {
        MissionReport.Soldier(name: name, kills: kills, experience: 0, survived: survived)
    }

    /// `0x45eb90` lists three units at most; `0x47b1e0` takes live records only, the most kills first, the lower record on a tie, and none without a kill.
    @Test func theBestUnitsAreThreeLiveOnesWithKills() {
        let report = MissionReport(soldiers: [soldier("A", kills: 3), soldier("B", kills: 7, survived: false), soldier("C", kills: 3), soldier("D", kills: 0), soldier("E", kills: 5), soldier("F", kills: 1)], equipmentGained: 0)
        #expect(report.best.map(\.name) == ["E", "A", "C"])
    }
}
