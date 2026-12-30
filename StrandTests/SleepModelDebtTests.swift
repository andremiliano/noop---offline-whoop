import XCTest
import WhoopStore
@testable import Strand

final class SleepModelDebtTests: XCTestCase {
    private func day(_ value: String, sleep: Double?) -> DailyMetric {
        DailyMetric(day: value, totalSleepMin: sleep, efficiency: nil,
                    deepMin: nil, remMin: nil, lightMin: nil, disturbances: nil,
                    restingHr: nil, avgHrv: nil, recovery: nil, strain: nil,
                    exerciseCount: nil, spo2Pct: nil, skinTempDevC: nil, respRateBpm: nil)
    }

    func testLocalFallbackLatestAgreesWithLedger() {
        let days = [day("2026-06-01", sleep: 360), day("2026-06-02", sleep: 480)]
        let metric = SleepModel.sleepDebtSeries(
            days: days, importedSleep: [:], napSleepMinByDay: [:])
        let ledger = SleepModel.debtLedger(days: days, napSleepMinByDay: [:])
        XCTAssertEqual(metric.latest ?? -1, ledger.magnitudeMin, accuracy: 1e-9)
    }

    func testImportedWhoopDebtRemainsVerbatim() {
        let days = [day("2026-06-01", sleep: 480)]
        let imported = ["2026-06-01": ImportedSleepFigures(
            performancePct: nil, consistencyPct: nil, needMin: nil, debtMin: 17.25)]
        let metric = SleepModel.sleepDebtSeries(
            days: days, importedSleep: imported, napSleepMinByDay: [:])
        XCTAssertEqual(metric.latest ?? -1, 17.25, accuracy: 1e-9)
    }

    // MARK: - Consistency and Hours vs Needed

    private func block(_ day: Int, _ hour: Int, _ minute: Int, hours: Double) -> CachedSleepSession {
        let start = Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour, minute: minute))!
        let ts = Int(start.timeIntervalSince1970)
        return CachedSleepSession(startTs: ts, endTs: ts + Int(hours * 3600), efficiency: nil,
                                  restingHr: nil, avgHrv: nil, stagesJSON: nil)
    }

    /// Naps at midday and in the evening are not bedtimes: with them the same regular nights read 0%.
    func testNapsDoNotMoveConsistency() throws {
        let nights = (1...14).map { block($0, 1, $0 % 2 == 0 ? 0 : 30, hours: 8) }
        let naps = [block(5, 11, 0, hours: 1), block(9, 17, 30, hours: 2), block(12, 20, 10, hours: 1.1)]
        let plain = SleepModel.consistencySeries(days: [], sleeps: nights, importedSleep: [:])
        let withNaps = SleepModel.consistencySeries(days: [], sleeps: (nights + naps).sorted { $0.startTs < $1.startTs },
                                                    importedSleep: [:])
        // Onsets alternate by 30 min: SD 15 min, so 100 * (1 - 15 / 120).
        XCTAssertEqual(try XCTUnwrap(plain.latest), 87.5, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(withNaps.latest), 87.5, accuracy: 0.01)
        XCTAssertEqual(withNaps.series.count, plain.series.count)
    }

    /// Irregular bedtimes still score low, so the fix did not just raise the number.
    func testIrregularBedtimesStillScoreLow() throws {
        let nights = (1...14).map { block($0, $0 % 2 == 0 ? 0 : 4, 0, hours: 7) }
        let score = try XCTUnwrap(SleepModel.consistencySeries(days: [], sleeps: nights, importedSleep: [:]).latest)
        XCTAssertEqual(score, 0, accuracy: 0.01)
    }

    /// "Hours vs Needed" divides by the need the debt ledger and Tonight state, not by the wearer's mean.
    func testHoursVsNeededUsesTheLedgerNeed() throws {
        let today = Date(), f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        let slept: [Double] = [540, 420, 540, 420, 540, 420, 540, 420]
        let days = slept.enumerated().map { i, m in
            day(f.string(from: Calendar.current.date(byAdding: .day, value: i - slept.count + 1, to: today)!), sleep: m)
        }
        let need = SleepModel.debtLedger(days: days, napSleepMinByDay: [:]).needMin
        let metric = SleepModel.hoursVsNeededSeries(days: days, importedSleep: [:])
        XCTAssertEqual(try XCTUnwrap(metric.series.last), 420 / need * 100, accuracy: 0.01)
        XCTAssertGreaterThan(need, 480)
    }
}
