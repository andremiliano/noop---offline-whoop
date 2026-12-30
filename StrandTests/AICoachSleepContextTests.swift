import XCTest
@testable import Strand
import WhoopStore

/// The sleep detail the coach could not see (#1817), and the normalisation that stops it reading
/// nonsense. Twin of the Kotlin `AiCoachContextTest` cases; the formatters are pure, so this runs
/// headlessly with no repo reads.
@MainActor
final class AICoachSleepContextTests: XCTestCase {

    private func engine() -> AICoachEngine {
        AICoachEngine(repo: Repository(deviceId: "test-aicoach-sleep"))
    }

    private func day(deep: Double? = nil, rem: Double? = nil,
                     light: Double? = nil, efficiency: Double? = nil) -> DailyMetric {
        DailyMetric(day: "2026-06-01", totalSleepMin: 450, efficiency: efficiency,
                    deepMin: deep, remMin: rem, lightMin: light, disturbances: nil,
                    restingHr: 52, avgHrv: 65, recovery: 67, strain: 12.3, exerciseCount: nil)
    }

    /// `rest 7.5h` used to be every word the coach got about a night.
    func testStagesReachTheContextLine() {
        let line = engine().dayLine(day(deep: 84, rem: 114, light: 252, efficiency: 0.94))
        XCTAssertTrue(line.contains("deep 1.4h"), line)
        XCTAssertTrue(line.contains("REM 1.9h"), line)
        XCTAssertTrue(line.contains("light 4.2h"), line)
        XCTAssertTrue(line.contains("eff 94%"), line)
    }

    /// A night with no staging says so rather than the field vanishing, so the model cannot read a
    /// missing stage as a zero.
    func testUnstagedNightReportsDashesNotSilence() {
        let line = engine().dayLine(day())
        XCTAssertTrue(line.contains("deep —"), line)
        XCTAssertTrue(line.contains("REM —"), line)
        XCTAssertTrue(line.contains("light —"), line)
        XCTAssertTrue(line.contains("eff —"), line)
    }

    /// Breathing rate and skin temperature are what move first when someone is ill; the coach saw neither.
    func testIllnessVitalsReachTheContextLine() {
        func line(_ skin: Double?) -> String {
            engine().dayLine(DailyMetric(day: "2026-06-01", totalSleepMin: 450, efficiency: nil, deepMin: nil,
                                         remMin: nil, lightMin: nil, disturbances: nil, restingHr: 52, avgHrv: 65,
                                         recovery: 67, strain: 12.3, exerciseCount: nil,
                                         skinTempDevC: skin, respRateBpm: 15.24))
        }
        XCTAssertTrue(line(0.62).contains("breaths 15.2, skin +0.6"), line(0.62))
        XCTAssertTrue(line(33.4).hasSuffix("skin —"), "an imported absolute temperature is not a deviation")
        XCTAssertTrue(line(nil).hasSuffix("skin —"))
    }

    private func marker(_ key: String, _ day: String, _ value: Double, unit: String = "ng/mL") -> LabMarkerRow {
        LabMarkerRow(id: key + day, deviceId: "d", markerKey: key, category: "bloodPanel", day: day,
                     takenAt: 0, value: value, valueText: nil, unit: unit, source: "lab-csv", note: nil, referenceText: nil)
    }

    /// Each lab result is dated, so an old one is not offered as the reason for how today feels.
    func testLabResultsCarryTheirDateAndAge() {
        let lines = AICoachEngine.labBookLines([marker("ferritin", "2026-08-01", 100), marker("ldl", "2026-12-22", 3.0)],
                                               todayKey: "2026-12-25")
        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines[1].hasPrefix("  Taken 2026-12-22, 3 days ago: "), lines[1])
        XCTAssertTrue(lines[2].hasPrefix("  Taken 2026-08-01, 146 days ago: Ferritin 100 ng/mL"), lines[2])
        XCTAssertEqual(AICoachEngine.labBookLines([], todayKey: "2026-12-25"), [])
    }

    /// The same results give the same text whatever order they are read in, and none is dropped silently.
    func testLabResultsAreStableAndSayWhenCut() {
        let rows = (0..<45).map { marker("custom_\(String(format: "%02d", $0))", "2026-08-01", Double($0)) }
        let a = AICoachEngine.labBookLines(rows, todayKey: "2026-12-25")
        XCTAssertEqual(a, AICoachEngine.labBookLines(rows.reversed(), todayKey: "2026-12-25"))
        XCTAssertEqual(a.last, "  (5 older results not listed)")
    }

    /// Efficiency arrives as a PERCENTAGE on some import paths, which `SleepView` and `StagesCard`
    /// each guard against inline. Without the same guard a bare `* 100` sends "eff 9400%".
    func testEfficiencyStoredAsPercentageIsNotMultipliedAgain() {
        let e = engine()
        XCTAssertEqual(e.efficiencyPercentOrDash(0.94), "94%")
        XCTAssertEqual(e.efficiencyPercentOrDash(94.0), "94%")
        XCTAssertEqual(e.efficiencyPercentOrDash(nil), "—")
        XCTAssertEqual(e.efficiencyPercentOrDash(0), "—")
        // Above a fraction but below the percentage split: not a value this can honestly render.
        XCTAssertEqual(e.efficiencyPercentOrDash(1.2), "—")
    }
}
