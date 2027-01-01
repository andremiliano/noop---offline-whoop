import XCTest
import StrandAnalytics
import WhoopStore
@testable import Strand

/// PERF (chart-invalidation-and-tooltips): `TrainingLoadCard.result` used to re-run
/// `TrainingLoadEngine.evaluate` (a full-history EWMA scan) on every access, and TWICE per render. It's
/// now memoized behind `modelKey(for:)` + `@State` cache, mirroring `CompareView`'s `modelKey`/
/// `currentModel` idiom. `days` is `Repository.days` — a live-updating array whose LAST entry keeps
/// accumulating strain through the day — so unlike `CompareView.modelKey`'s count+endpoints idiom, this
/// key must change when a value inside the trailing window changes, not just when the day range/count
/// does. These pin that contract directly, without rendering the chart.
final class TrainingLoadCardModelKeyTests: XCTestCase {
    private func metric(day: String, strain: Double?) -> DailyMetric {
        DailyMetric(day: day, totalSleepMin: nil, efficiency: nil, deepMin: nil, remMin: nil,
                    lightMin: nil, disturbances: nil, restingHr: nil, avgHrv: nil, recovery: nil,
                    strain: strain, exerciseCount: nil)
    }

    private func days(_ n: Int, strain: (Int) -> Double?) -> [DailyMetric] {
        (0..<n).map { metric(day: String(format: "2026-01-%02d", $0 + 1), strain: strain($0)) }
    }

    func testEmptyInputIsStable() {
        XCTAssertEqual(TrainingLoadCard.modelKey(for: []), TrainingLoadCard.modelKey(for: []))
    }

    func testIdenticalInputsProduceTheSameKey() {
        let a = days(10) { Double($0) }
        let b = days(10) { Double($0) }
        XCTAssertEqual(TrainingLoadCard.modelKey(for: a), TrainingLoadCard.modelKey(for: b))
    }

    func testLengtheningHistoryChangesTheKey() {
        let short = days(10) { Double($0) }
        let longer = days(11) { Double($0) }
        XCTAssertNotEqual(TrainingLoadCard.modelKey(for: short), TrainingLoadCard.modelKey(for: longer))
    }

    /// The regression this test guards: `days` is `Repository.days`, and its LAST entry (today,
    /// in progress) keeps its `day` string and the array's count fixed while `strain` keeps changing
    /// through the day as new samples arrive. A key built only from count + first/last DAY (the
    /// `CompareView.modelKey` idiom) would never invalidate here, and the training-load card would go
    /// stale until the calendar day rolled over.
    func testALiveUpdateToTodaysStrainWithSameCountAndDayRangeChangesTheKey() {
        var rows = days(5) { Double($0) }
        let beforeKey = TrainingLoadCard.modelKey(for: rows)
        // Same day, same count — only the last row's strain (today's, still accumulating) changes.
        let last = rows[rows.count - 1]
        rows[rows.count - 1] = metric(day: last.day, strain: (last.strain ?? 0) + 1)
        let afterKey = TrainingLoadCard.modelKey(for: rows)
        XCTAssertNotEqual(beforeKey, afterKey)
    }

    /// A day far enough back to fall outside the trailing `establishedDays` window doesn't affect the
    /// key's VALUE component directly — but the overall `days.count` still changes when it's removed
    /// (e.g. a re-import that drops a stale row), so that still invalidates the cache.
    func testDroppingTheOldestDayOutsideTheTrailingWindowStillChangesTheKey() {
        let established = TrainingLoadEngine.Configuration.standard.establishedDays
        let longHistory = days(established + 20) { Double($0) }
        let droppedOldest = Array(longHistory.dropFirst()) // removes the OLDEST day, well outside the tail
        XCTAssertNotEqual(TrainingLoadCard.modelKey(for: longHistory),
                           TrainingLoadCard.modelKey(for: droppedOldest),
                           "dropping a day must always invalidate, even outside the trailing window")
    }

    func testNilStrainIsDistinguishedFromAnyRealValue() {
        let withNil = days(5) { i in i == 2 ? nil : Double(i) }
        let withZero = days(5) { i in i == 2 ? 0 : Double(i) }
        XCTAssertNotEqual(TrainingLoadCard.modelKey(for: withNil), TrainingLoadCard.modelKey(for: withZero))
    }

    /// Today's Effort is still growing, so the model ends on the last finished day that has one.
    @MainActor func testTodayAndDaysWithoutEffortDoNotMoveTheModel() {
        let finished = days(28) { 40 + Double($0 % 5) }
        let base = TrainingLoadCard.computeResult(days: finished, today: "2026-01-29")
        XCTAssertTrue(base.isAvailable)
        let withToday = finished + [metric(day: "2026-01-29", strain: 2)]
        XCTAssertEqual(TrainingLoadCard.computeResult(days: withToday, today: "2026-01-29").balance, base.balance)
        let withBlank = finished + [metric(day: "2026-01-29", strain: nil), metric(day: "2026-01-30", strain: nil)]
        XCTAssertEqual(TrainingLoadCard.computeResult(days: withBlank, today: "2026-01-30").balance, base.balance)
    }

    @MainActor func testBodyAgeWeekIsSevenCalendarDaysAndSkipsTodaysSteps() {
        func night(_ day: String, steps: Int) -> DailyMetric {
            DailyMetric(day: day, totalSleepMin: 420, efficiency: 0.9, deepMin: nil, remMin: nil, lightMin: nil,
                        disturbances: nil, restingHr: 50, avgHrv: 60, recovery: nil, strain: nil,
                        exerciseCount: nil, steps: steps)
        }
        let rows = [night("2026-01-01", steps: 1_000), night("2026-01-10", steps: 8_000), night("2026-01-12", steps: 300)]
        XCTAssertEqual(VitalityBreakdown.week(rows).map(\.day), ["2026-01-10", "2026-01-12"])
        XCTAssertEqual(VitalityBreakdown.inputs(days: rows, age: 30, today: "2026-01-12").steps, 8_000)
        // The card names the newest night and the dates it covers, never a day outside the week.
        XCTAssertEqual(VitalityBreakdown.latestNight(rows)?.day, "2026-01-12")
        let span = VitalityBreakdown.spanText(rows) ?? ""
        XCTAssertTrue(span.contains("10") && span.contains("12"), span)
        XCTAssertNil(VitalityBreakdown.spanText([]))
        XCTAssertEqual(rows[0].efficiencyPct ?? 0, 90, accuracy: 0.001)
    }

    /// The Trends / Training Load fast day parse must resolve every day exactly as the
    /// `yyyy-MM-dd` UTC DateFormatter it replaced, including the strings that formatter rejects.
    func testDayDateMatchesFormatter() {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        let start = f.date(from: "1990-01-01")!
        var strings = (0..<(60 * 366)).map { f.string(from: start.addingTimeInterval(Double($0) * 86_400)) }
        strings += ["2024-02-29", "2023-02-29", "2024-02-30", "2024-13-01", "2024-00-10", "2024-1-5", "", "nope"]
        for s in strings { XCTAssertEqual(HostedTrendData.dayDate(s), f.date(from: s), s) }
    }
}
