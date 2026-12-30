import XCTest
import WhoopStore
import StrandAnalytics
@testable import Strand

/// #2463 Glance and the strap setup guide. The pure parts — what the guide tells each strap to turn on,
/// the Effort target and the usual-range reads — are pinned here rather than read off the screen.
final class GlanceTests: XCTestCase {

    // MARK: - StrapSetupGuide

    private func defaults() -> UserDefaults {
        let name = "GlanceTests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    func testFamilyFromSelectedModel() {
        XCTAssertEqual(StrapSetupGuide.Family.forSelectedModel(WhoopModel.whoop5mg.rawValue), .whoop5)
        XCTAssertEqual(StrapSetupGuide.Family.forSelectedModel(WhoopModel.whoop4.rawValue), .whoop4)
        XCTAssertEqual(StrapSetupGuide.Family.forSelectedModel(""), .whoop4)
    }

    /// The finding behind #2464: on 5/MG the strap alarm needs Protocol probes in Test Centre; on 4.0 it
    /// needs nothing switched on.
    func testAlarmRequirementDiffersByGeneration() {
        let five = StrapSetupGuide.items(for: .whoop5, includesAppleHealth: true).first { $0.id == "alarm" }
        let four = StrapSetupGuide.items(for: .whoop4, includesAppleHealth: true).first { $0.id == "alarm" }
        XCTAssertEqual(five?.requirement,
                       .toggle(key: PuffinExperiment.defaultsKey, place: .testCentre, control: "Protocol probes"))
        XCTAssertEqual(four?.requirement, .builtIn(place: .alarms))
    }

    func testBroadcastHeartRateOnlyForFiveSeries() {
        XCTAssertTrue(StrapSetupGuide.items(for: .whoop5, includesAppleHealth: true).contains { $0.id == "broadcastHr" })
        XCTAssertFalse(StrapSetupGuide.items(for: .whoop4, includesAppleHealth: true).contains { $0.id == "broadcastHr" })
    }

    func testBloodOxygenIsUnavailableOnFiveSeriesAndBuiltInOnFour() {
        let five = StrapSetupGuide.items(for: .whoop5, includesAppleHealth: true).first { $0.id == "bloodOxygen" }
        let four = StrapSetupGuide.items(for: .whoop4, includesAppleHealth: true).first { $0.id == "bloodOxygen" }
        if case .unavailable = five?.requirement {} else { XCTFail("5/MG SpO2 must read as unavailable") }
        XCTAssertEqual(four?.requirement, .builtIn(place: nil))
    }

    func testAppleHealthGoalOnlyWhereHealthExists() {
        XCTAssertTrue(StrapSetupGuide.items(for: .whoop5, includesAppleHealth: true).contains { $0.id == "healthWater" })
        XCTAssertFalse(StrapSetupGuide.items(for: .whoop5, includesAppleHealth: false).contains { $0.id == "healthWater" })
    }

    func testStatusReadsTheControlsOwnKeys() {
        let d = defaults()
        let items = StrapSetupGuide.items(for: .whoop5, includesAppleHealth: true)
        let hrv = items.first { $0.id == "overnightHrv" }!
        let scale = items.first { $0.id == "effortScale" }!

        XCTAssertEqual(StrapSetupGuide.status(of: hrv, defaults: d), .off)
        d.set(true, forKey: PuffinExperiment.keepRealtimeForDataKey)
        XCTAssertEqual(StrapSetupGuide.status(of: hrv, defaults: d), .on)

        XCTAssertEqual(StrapSetupGuide.status(of: scale, defaults: d), .off)
        d.set(EffortScale.whoop.rawValue, forKey: UnitPrefs.effortScaleKey)
        XCTAssertEqual(StrapSetupGuide.status(of: scale, defaults: d), .on)
    }

    /// Built-in and unavailable goals are not counted: the wearer has nothing to switch on for them.
    func testProgressCountsOnlySwitchableGoals() {
        let d = defaults()
        let items = StrapSetupGuide.items(for: .whoop5, includesAppleHealth: true)
        let switchable = items.filter {
            switch $0.requirement {
            case .toggle, .choice: return true
            default: return false
            }
        }.count
        XCTAssertEqual(StrapSetupGuide.progress(items, defaults: d).of, switchable)
        XCTAssertEqual(StrapSetupGuide.progress(items, defaults: d).on, 0)
        d.set(true, forKey: PuffinExperiment.defaultsKey)
        XCTAssertEqual(StrapSetupGuide.progress(items, defaults: d).on, 1)
    }

    // MARK: - EffortTarget

    func testTargetBandFollowsTheApprovedRecoveryMapping() {
        XCTAssertEqual(EffortTarget.band(charge: 80, scale: .whoop), 14...18)
        XCTAssertEqual(EffortTarget.band(charge: 50, scale: .whoop), 10...14)
        XCTAssertEqual(EffortTarget.band(charge: 20, scale: .whoop), 4...10)
        XCTAssertNil(EffortTarget.band(charge: nil, scale: .whoop))
    }

    /// The 0–100 band is the 0–21 band divided back out of the display factor, so a value shown on
    /// either scale sits at the same place against its band.
    func testHundredScaleBandIsTheExactInverseOfTheDisplayFactor() throws {
        let b = try XCTUnwrap(EffortTarget.band(charge: 80, scale: .hundred))
        XCTAssertEqual(b.lowerBound * UnitFormatter.effortScaleFactor, 14, accuracy: 1e-9)
        XCTAssertEqual(b.upperBound * UnitFormatter.effortScaleFactor, 18, accuracy: 1e-9)
    }

    /// With enough history the band is a slice of the wearer's own Effort, from days before the one judged.
    func testTargetBandIsPersonalOnceThereIsHistory() throws {
        func days(_ n: Int) -> [DailyMetric] {
            (0..<n).map { scored(String(format: "2026-10-%02d", $0 + 1), charge: 50, strain: 40 + Double($0)) }
        }
        let own = days(21) // 40...60
        func band(_ c: Double) throws -> ClosedRange<Double> {
            try XCTUnwrap(EffortTarget.band(charge: c, scale: .hundred, day: "2026-10-22", days: own))
        }
        for (c, lo, hi) in [(80.0, 52.0, 58.0), (50, 46, 52), (20, 4 / UnitFormatter.effortScaleFactor, 46)] {
            XCTAssertEqual(try band(c).lowerBound, lo, accuracy: 1e-9)
            XCTAssertEqual(try band(c).upperBound, hi, accuracy: 1e-9)
        }
        XCTAssertNil(EffortTarget.band(charge: nil, scale: .hundred, day: "2026-10-22", days: own))
        // The judged day and later ones never count, so 13 earlier days fall back to the fixed band.
        XCTAssertEqual(EffortTarget.band(charge: 80, scale: .whoop, day: "2026-10-14", days: own), 14...18)
    }

    func testStanding() {
        XCTAssertEqual(EffortTarget.standing(effort: 6, band: 10...14), .below(toGo: 4))
        XCTAssertEqual(EffortTarget.standing(effort: 10, band: 10...14), .within)
        XCTAssertEqual(EffortTarget.standing(effort: 14, band: 10...14), .within)
        XCTAssertEqual(EffortTarget.standing(effort: 15, band: 10...14), .above)
        XCTAssertNil(EffortTarget.standing(effort: nil, band: 10...14))
        XCTAssertNil(EffortTarget.standing(effort: 6, band: nil))
    }

    // MARK: - UsualRange

    func testNoBandWithLessThanAWeekOfHistory() {
        let r = UsualRange.evaluate(value: 50, history: [40, 45, 50, 55, 60, 65])
        XCTAssertNil(r.band)
        XCTAssertEqual(r.status, .notEnoughHistory)
    }

    /// The band is the middle 80% of the history: 1…11 gives 2…10.
    func testBandIsTheMiddleEightyPercent() throws {
        let b = try XCTUnwrap(UsualRange.band([9, 1, 8, 2, 7, 3, 6, 4, 5, 10, 11]))
        XCTAssertEqual(b.lowerBound, 2, accuracy: 1e-9)
        XCTAssertEqual(b.upperBound, 10, accuracy: 1e-9)
    }

    func testStatusAgainstTheBand() {
        let h: [Double] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
        XCTAssertEqual(UsualRange.evaluate(value: 5, history: h).status, .usual)
        XCTAssertEqual(UsualRange.evaluate(value: 2, history: h).status, .usual)
        XCTAssertEqual(UsualRange.evaluate(value: 10.5, history: h).status, .above)
        XCTAssertEqual(UsualRange.evaluate(value: 1.5, history: h).status, .below)
        XCTAssertEqual(UsualRange.evaluate(value: nil, history: h).status, .noData)
    }

    /// The displayed value ends the sparkline and is judged against the days BEFORE it only, so a day
    /// is never part of its own "usual".
    func testTrendEndsOnTheDisplayedValueAndExcludesItsOwnDay() {
        let pts: [(day: String, value: Double)] = (1...9).map { (String(format: "2026-09-%02d", $0), Double($0)) }
            + [("2026-09-10", 100)]
        let t = GlanceHistory.trend(pts, through: "2026-09-10", value: 5)
        XCTAssertEqual(t.values.last, 5)
        XCTAssertEqual(t.values.count, 10)
        XCTAssertEqual(t.result.status, .usual)
        XCTAssertEqual(t.result.band?.upperBound ?? 0, 8.2, accuracy: 1e-9)
    }
}

extension GlanceTests {
    /// The marker sits inside the shaded band exactly when the value is inside the range.
    func testMonitorGaugePlacesValueAndRangeOnOneAxis() throws {
        let g = try XCTUnwrap(GlanceMonitorTile.gauge(value: 60, values: [50, 70, 55], range: 55...65))
        XCTAssertEqual(g.marker, 0.5, accuracy: 1e-9)
        XCTAssertEqual(g.band?.lowerBound ?? -1, 0.25, accuracy: 1e-9)
        XCTAssertEqual(g.band?.upperBound ?? -1, 0.75, accuracy: 1e-9)
        let out = try XCTUnwrap(GlanceMonitorTile.gauge(value: 80, values: [50, 70], range: 55...65))
        XCTAssertFalse(out.band!.contains(out.marker))
        XCTAssertNil(GlanceMonitorTile.gauge(value: nil, values: [50, 70], range: nil))
        XCTAssertNil(GlanceMonitorTile.gauge(value: 60, values: [60], range: nil))
    }

    /// The range the Glance words cite and the banding the Health tab shows come from the same inputs:
    /// across a trusted personal baseline and a cold start, a plausible value is inside
    /// `BodyVitalSigns.normalRange` exactly when `VitalBands.band` calls it in range.
    func testNormalRangeAgreesWithVitalBandsEverywhere() {
        let trusted: [Double?] = (0..<40).map { 50 + Double($0 % 5) }
        let cold: [Double?] = [50, 52, 51]
        for history in [trusted, cold] {
            let range = BodyVitalSigns.normalRange(history: history, populationRange: 40...60, cfg: Baselines.restingHRCfg)
            for v in stride(from: 30.0, through: 80.0, by: 0.25) {
                let band = VitalBands.band(value: v, history: history, populationRange: 40...60, cfg: Baselines.restingHRCfg)
                XCTAssertEqual(band.band == .inRange, range.contains(v), "value \(v)")
            }
        }
    }
}

// MARK: - ActivityConsistency

extension GlanceTests {
    private func utcMonday() -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        return c
    }

    private func ts(_ y: Int, _ m: Int, _ d: Int, _ cal: Calendar) -> Int {
        Int(cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!.timeIntervalSince1970)
    }

    func testMonthsCountWorkoutsPerDayAndPlaceDayOneUnderItsWeekday() {
        let cal = utcMonday()
        let now = cal.date(from: DateComponents(year: 2026, month: 9, day: 25, hour: 16))!
        let months = ActivityConsistency.months(
            workoutStarts: [ts(2026, 9, 1, cal), ts(2026, 9, 1, cal), ts(2026, 8, 31, cal)], now: now, calendar: cal)
        XCTAssertEqual(months.count, 2)
        let (aug, sep) = (months[0], months[1])
        XCTAssertEqual(aug.cells.count, 31)
        XCTAssertEqual(aug.cells[30].workouts, 1)
        XCTAssertEqual(sep.cells.count, 30)
        XCTAssertEqual(sep.cells[0].workouts, 2)
        // 1 September 2026 is a Tuesday: one blank under a Monday-first header.
        XCTAssertEqual(sep.leadingBlanks, 1)
        XCTAssertTrue(sep.cells[24].isToday)
        XCTAssertTrue(sep.cells[25].isFuture)
        XCTAssertFalse(aug.cells.contains { $0.isFuture })
    }

    private func scored(_ key: String, charge: Double?, strain: Double?) -> DailyMetric {
        DailyMetric(day: key, totalSleepMin: nil, efficiency: nil, deepMin: nil, remMin: nil,
                    lightMin: nil, disturbances: nil, restingHr: nil, avgHrv: nil,
                    recovery: charge, strain: strain, exerciseCount: nil)
    }

    /// Charge 80 sets 14–18 on the 0–21 axis, so stored Effort 70 (14.7) is within, 50 (10.5) below and
    /// 95 (19.95) above. Today and half-scored days are not counted.
    func testTargetDaysJudgeEachDayAgainstItsOwnCharge() {
        let days = [
            scored("2026-09-20", charge: 80, strain: 70),
            scored("2026-09-21", charge: 80, strain: 50),
            scored("2026-09-22", charge: 80, strain: 95),
            scored("2026-09-23", charge: nil, strain: 60),
            scored("2026-09-24", charge: 20, strain: 30),   // 4–10 band, 6.3 → within
            scored("2026-09-25", charge: 80, strain: 10),   // today: still accruing
        ]
        let t = ActivityConsistency.targetDays(days, before: "2026-09-25")
        XCTAssertEqual(t, ActivityConsistency.TargetDays(below: 1, within: 2, above: 1))
        XCTAssertEqual(t.total, 4)
    }
}

// MARK: - EnergyEstimate (experimental)

extension GlanceTests {
    /// Charge 80, 5 h awake (−10), one hour at stress 2.5 (−2), one calm hour at 0.5 (+0.5), Effort 20
    /// (−6): 62.5.
    func testEnergyAddsUpItsStatedTerms() throws {
        let now = Date(timeIntervalSince1970: 1_000_000 + 5 * 3600)
        let r = try XCTUnwrap(EnergyEstimate.estimate(charge: 80, wakeTs: 1_000_000,
                                                      stressLevels: [2.5, 0.5, nil, 1.2], effort: 20, now: now))
        XCTAssertEqual(r.awake, 10, accuracy: 1e-9)
        XCTAssertEqual(r.stress, 1.5, accuracy: 1e-9)
        XCTAssertEqual(r.effort, 6, accuracy: 1e-9)
        XCTAssertEqual(r.energy, 62.5, accuracy: 1e-9)
    }

    func testEnergyNeedsAChargeAndAWakeTimeAndStaysInBounds() {
        let now = Date(timeIntervalSince1970: 1_000_000 + 30 * 3600)
        XCTAssertNil(EnergyEstimate.estimate(charge: nil, wakeTs: 1_000_000, stressLevels: [], effort: nil, now: now))
        XCTAssertNil(EnergyEstimate.estimate(charge: 80, wakeTs: nil, stressLevels: [], effort: nil, now: now))
        XCTAssertEqual(EnergyEstimate.estimate(charge: 20, wakeTs: 1_000_000, stressLevels: [3, 3],
                                               effort: 100, now: now)?.energy, 0)
    }
}

// MARK: - TrendAnalysis

extension GlanceTests {
    private func days(_ values: [Double], endingOn last: Int = 30) -> [(day: String, value: Double)] {
        values.enumerated().map { (String(format: "2026-09-%02d", last - values.count + 1 + $0.offset), $0.element) }
    }

    /// Last 3 days average 10, the 3 before average 4: +6. A 30-day period with no earlier days is nil.
    func testChangeIsRecentAverageMinusThePriorStretch() {
        let pts = days([4, 4, 4, 10, 10, 10])
        let c = TrendAnalysis.changes(pts, periods: [3, 30])
        XCTAssertEqual(c[0].delta ?? 0, 6, accuracy: 1e-9)
        XCTAssertNil(c[1].delta)
    }

    /// Calendar days, not points: a missing day shortens a stretch rather than borrowing an older one.
    func testChangeCountsCalendarDaysAcrossGaps() {
        let pts: [(day: String, value: Double)] = [("2026-09-24", 1), ("2026-09-27", 5), ("2026-09-30", 9)]
        let c = TrendAnalysis.changes(pts, periods: [3])
        // Last 3 days (28–30) = 9; the 3 before (25–27) = 5.
        XCTAssertEqual(c[0].delta ?? 0, 4, accuracy: 1e-9)
    }

    func testWindowKeepsTheLastCalendarDays() {
        let pts = days([1, 2, 3, 4, 5])
        XCTAssertEqual(TrendAnalysis.window(pts, days: 2).map(\.value), [4, 5])
    }

    /// 2026-09-21 is a Monday; with a Monday-first week it lands in slot 0, Sunday the 27th in slot 6.
    func testWeekdayMeansFollowTheFirstWeekday() {
        let pts: [(day: String, value: Double)] = [("2026-09-21", 2), ("2026-09-28", 4), ("2026-09-27", 7)]
        let m = TrendAnalysis.weekdayMeans(pts, firstWeekday: 2)
        XCTAssertEqual(m[0], 3)
        XCTAssertEqual(m[6], 7)
        XCTAssertNil(m[1])
    }
}

// MARK: - TonightPlan

extension GlanceTests {
    private func ledger(balance: Double, need: Double) -> SleepDebtLedger {
        SleepDebtLedger(balanceMin: balance, nights: [], needMin: need)
    }

    /// Debt adds to tonight's need; a balance inside the on-target band adds nothing.
    func testTonightNeedAddsDebtOutsideTheDeadband() throws {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let owed = try XCTUnwrap(TonightPlan.plan(ledger: ledger(balance: -45, need: 480), wakeMinutes: nil, now: now))
        XCTAssertEqual(owed.needMin, 525)
        XCTAssertEqual(owed.makeUpMin, 45)
        XCTAssertNil(owed.asleepBy)
        let even = try XCTUnwrap(TonightPlan.plan(ledger: ledger(balance: -(SleepDebt.onTargetBandMin - 1), need: 480),
                                                  wakeMinutes: nil, now: now))
        XCTAssertEqual(even.needMin, 480)
        XCTAssertNil(TonightPlan.plan(ledger: nil, wakeMinutes: { _ in 420 }, now: now))
    }

    /// One night is asked to repay at most an hour, however large the debt.
    func testTonightCapsTheMakeUp() throws {
        let now = Date(timeIntervalSince1970: 1_000_000)
        for debt in [61.0, 84, 200] {
            let plan = try XCTUnwrap(TonightPlan.plan(ledger: ledger(balance: -debt, need: 510), wakeMinutes: nil, now: now))
            XCTAssertEqual(plan.makeUpMin, 60)
            XCTAssertEqual(plan.needMin, 570)
        }
    }

    /// The tile, the Health card and the metric page all state whole numbers.
    func testVo2MaxPrintsWholeNumbers() {
        XCTAssertEqual(GlanceVO2.text(60.7), GlanceVO2.text(60.9))
        XCTAssertEqual(MetricCatalog.all.first { $0.key == "vo2max_est" }?.decimals, 0)
        XCTAssertTrue(GlanceVO2.dayText("2026-06-15").contains("2026"))
    }

    /// The next wake is today's while it is still ahead, else tomorrow's, per weekday; asleep-by is that
    /// wake minus the need.
    func testAsleepByCountsBackFromTheNextWake() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        // Friday 25 September 2026, 17:00 UTC. Saturday (weekday 7) wakes at 09:00, other days 07:00.
        let now = cal.date(from: DateComponents(year: 2026, month: 9, day: 25, hour: 17))!
        let plan = try XCTUnwrap(TonightPlan.plan(ledger: ledger(balance: 0, need: 480),
                                                  wakeMinutes: { $0 == 7 ? 540 : 420 }, now: now, calendar: cal))
        XCTAssertEqual(plan.wake, cal.date(from: DateComponents(year: 2026, month: 9, day: 26, hour: 9)))
        XCTAssertEqual(plan.asleepBy, cal.date(from: DateComponents(year: 2026, month: 9, day: 26, hour: 1)))
        // Before today's 07:00 wake, today's wake is next.
        let early = cal.date(from: DateComponents(year: 2026, month: 9, day: 25, hour: 5))!
        XCTAssertEqual(TonightPlan.nextWake(after: early, wakeMinutes: { _ in 420 }, calendar: cal),
                       cal.date(from: DateComponents(year: 2026, month: 9, day: 25, hour: 7)))
    }
}

// MARK: - Usual wake time

extension GlanceTests {
    private func utc() -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    /// The median end of recent main sleeps; naps and afternoon ends are left out.
    func testUsualWakeIsTheMedianEndOfMainSleeps() {
        let cal = utc()
        func night(_ d: Int, wakeH: Int, wakeM: Int, hours: Int = 8) -> (startTs: Int, endTs: Int) {
            let end = cal.date(from: DateComponents(year: 2026, month: 9, day: d, hour: wakeH, minute: wakeM))!
            return (Int(end.timeIntervalSince1970) - hours * 3600, Int(end.timeIntervalSince1970))
        }
        let sleeps = [night(20, wakeH: 7, wakeM: 0), night(21, wakeH: 7, wakeM: 30), night(22, wakeH: 6, wakeM: 50),
                      night(22, wakeH: 15, wakeM: 0, hours: 1),   // a nap: too short to count
                      night(23, wakeH: 8, wakeM: 10)]
        // Main-sleep ends 06:50, 07:00, 07:30, 08:10 → median (420 + 450) / 2 = 435 = 07:15.
        XCTAssertEqual(TonightPlan.usualWakeMinutes(sleeps, calendar: cal), 435)
        XCTAssertNil(TonightPlan.usualWakeMinutes(Array(sleeps.prefix(2)), calendar: cal))
    }

    /// With no wind-down setting the plan wakes at the usual time and says so; a setting wins over it.
    func testPlanFallsBackToTheUsualWakeTime() throws {
        let cal = utc()
        let now = cal.date(from: DateComponents(year: 2026, month: 9, day: 25, hour: 17))!
        let ledger = SleepDebtLedger(balanceMin: 0, nights: [], needMin: 480)
        let usual = try XCTUnwrap(TonightPlan.plan(ledger: ledger, wakeMinutes: nil, usualWake: 435, now: now, calendar: cal))
        XCTAssertEqual(usual.wakeSource, .usual)
        XCTAssertEqual(usual.asleepBy, cal.date(from: DateComponents(year: 2026, month: 9, day: 25, hour: 23, minute: 15)))
        let set = try XCTUnwrap(TonightPlan.plan(ledger: ledger, wakeMinutes: { _ in 420 }, usualWake: 435, now: now, calendar: cal))
        XCTAssertEqual(set.wakeSource, .setting)
        let none = try XCTUnwrap(TonightPlan.plan(ledger: ledger, wakeMinutes: nil, usualWake: nil, now: now, calendar: cal))
        XCTAssertNil(none.wakeSource)
        XCTAssertNil(none.asleepBy)
        // An estimate reads as one: 571 min and a 06:52 habit give 9 h 30 min, 06:50 and 21:20.
        let rough = try XCTUnwrap(TonightPlan.plan(ledger: SleepDebtLedger(balanceMin: 0, nights: [], needMin: 571),
                                                   wakeMinutes: nil, usualWake: 412, now: now, calendar: cal))
        XCTAssertEqual(rough.needMin, 570)
        XCTAssertEqual(rough.wake, cal.date(from: DateComponents(year: 2026, month: 9, day: 26, hour: 6, minute: 50)))
        XCTAssertEqual(rough.asleepBy, cal.date(from: DateComponents(year: 2026, month: 9, day: 25, hour: 21, minute: 20)))
    }
}

// MARK: - Vo2MaxNorms

extension GlanceTests {
    func testVo2NormsPickTheAgeAndSexRow() {
        XCTAssertEqual(Vo2MaxNorms.cutoffs(age: 34, sex: "male"),
                       Vo2MaxNorms.Cutoffs(fair: 40.5, good: 44.0, excellent: 48.3, superior: 54.0))
        XCTAssertEqual(Vo2MaxNorms.cutoffs(age: 34, sex: "Female")?.fair, 34.4)
        // 18 and 19 read against the first row, older than 79 against the last; an unset age has none.
        XCTAssertEqual(Vo2MaxNorms.cutoffs(age: 18, sex: "male")?.fair, 41.7)
        XCTAssertNil(Vo2MaxNorms.cutoffs(age: 0, sex: "male"))
        XCTAssertNil(Vo2MaxNorms.cutoffs(age: 17, sex: "female"))
        XCTAssertEqual(Vo2MaxNorms.cutoffs(age: 85, sex: "female")?.superior, 36.7)
        XCTAssertNil(Vo2MaxNorms.cutoffs(age: 34, sex: "nonbinary"))
        XCTAssertEqual(Vo2MaxNorms.bandLabel(age: 34), "30-39")
        XCTAssertEqual(Vo2MaxNorms.bandLabel(age: 85), "70-79")
    }

    /// Each cutoff belongs to the category it opens; one tick below belongs to the one beneath.
    func testVo2CategoriesChangeAtTheirCutoffs() throws {
        let c = try XCTUnwrap(Vo2MaxNorms.cutoffs(age: 34, sex: "male"))
        XCTAssertEqual(Vo2MaxNorms.category(40.4, cutoffs: c), .low)
        XCTAssertEqual(Vo2MaxNorms.category(40.5, cutoffs: c), .fair)
        XCTAssertEqual(Vo2MaxNorms.category(44.0, cutoffs: c), .good)
        XCTAssertEqual(Vo2MaxNorms.category(48.3, cutoffs: c), .excellent)
        XCTAssertEqual(Vo2MaxNorms.category(54.0, cutoffs: c), .superior)
        XCTAssertEqual(Vo2MaxNorms.category(53.9, cutoffs: c), .excellent)
        XCTAssertNil(c.lowerEdge(.low))
        XCTAssertEqual(c.lowerEdge(.good), 44.0)
    }
}

extension GlanceTests {
    func testVo2ZonesAndCategoryNameAgree() throws {
        let z = try XCTUnwrap(GlanceVO2.zones(age: 34, sex: "male")).zones
        XCTAssertEqual(z.count, 5)
        XCTAssertNil(z.first?.lower)
        XCTAssertNil(z.last?.upper)
        // Zones tile the line: each one's upper edge is the next one's lower edge, so a value is in exactly one.
        for i in 0..<4 { XCTAssertEqual(z[i].upper, z[i + 1].lower) }
        for v in [30.0, 40.5, 44.0, 48.3, 54.0, 70.0] { XCTAssertEqual(z.filter { $0.contains(v) }.count, 1) }
        XCTAssertEqual(GlanceVO2.categoryName(58.5, age: 34, sex: "male"), z.last?.name)
        XCTAssertEqual(GlanceVO2.categoryName(30, age: 34, sex: "male"), z.first?.name)
        XCTAssertNil(GlanceVO2.categoryName(58.5, age: 0, sex: "male"))
        XCTAssertNil(GlanceVO2.zones(age: 34, sex: "nonbinary"))
    }
}

final class WorkoutZoneTimeTests: XCTestCase {
    func testText() {
        XCTAssertEqual(WorkoutZoneTime.text(0), "")
        XCTAssertEqual(WorkoutZoneTime.text(45), "45s")
        XCTAssertEqual(WorkoutZoneTime.text(720), "12m")
        XCTAssertEqual(WorkoutZoneTime.text(3900), "1h05")
    }
}

final class HealthWorkoutTypeTests: XCTestCase {
    func testEveryCatalogSportButTheUnmappableOnesKeepTheirOwnType() {
        // Sports Health has no activity type for stay "Other"; everything else must not.
        let unmapped: Set<String> = ["padel", "motocross", "paintball", "parkour", "polo", "skydiving", "netball", "horseback riding", "wheelchair", "gaming", "motor racing", "nordic walking", "ballet", "billiards", "breakdancing", "cheerleading", "darts", "disc golf", "gaelic football", "spikeball", "other"]
        for sport in WorkoutCatalog.all where !unmapped.contains(sport.name.lowercased()) {
            XCTAssertNotEqual(HealthWorkoutType.activityType(forSport: sport.name), .other, sport.name)
        }
    }
    func testTheSportsThatShowedUpAsOtherExercise() {
        XCTAssertEqual(HealthWorkoutType.activityType(forSport: "Weightlifting"), .traditionalStrengthTraining)
        XCTAssertEqual(HealthWorkoutType.activityType(forSport: "Strength"), .traditionalStrengthTraining)
        XCTAssertEqual(HealthWorkoutType.activityType(forSport: "HIIT"), .highIntensityIntervalTraining)
        XCTAssertEqual(HealthWorkoutType.activityType(forSport: "Activity"), .other)
    }
}

final class AutoWorkoutNotifierTests: XCTestCase {
    func testAnOldWorkoutIsAddedQuietly() {
        XCTAssertTrue(AutoWorkoutNotifier.isNews(end: 100_000, now: 100_000 + 11 * 3600))
        XCTAssertFalse(AutoWorkoutNotifier.isNews(end: 100_000, now: 100_000 + 13 * 3600))
    }
    func testWhatEachButtonMeans() {
        typealias N = AutoWorkoutNotifier
        XCTAssertEqual(N.answer(action: N.removeAction, start: 7), .remove(start: 7))
        XCTAssertEqual(N.answer(action: N.typeActionPrefix + "Row machine", start: 7), .type(start: 7, sport: "Row machine"))
        XCTAssertEqual(N.answer(action: "com.apple.UNNotificationDefaultActionIdentifier", start: 7), .open)
        XCTAssertEqual(N.answer(action: N.removeAction, start: nil), .open, "nothing is removed without knowing which")
    }
}

final class AutoWorkoutPlanTests: XCTestCase {
    private typealias P = AutoWorkoutPlan
    private let now = 100_000
    private func span(_ s: Int, _ e: Int) -> P.DetectedSpan { .init(start: s, end: e, avgBpm: 140) }
    private func entry(_ s: Int, _ e: Int, reviewed: Bool = false, removed: Bool = false) -> AutoWorkoutEntry {
        .init(start: s, end: e, sport: "Running", alternatives: [], addedAt: e, reviewed: reviewed, removed: removed)
    }
    private func plan(_ found: [P.DetectedSpan], rows: [(start: Int, end: Int, sport: String, manual: Bool)] = [],
                      _ entries: [AutoWorkoutEntry] = []) -> P.Changes {
        P.plan(found: found, rows: rows, entries: entries, now: now)
    }

    func testAddsEveryNewWorkoutOnceItHasSettled() {
        XCTAssertEqual(plan([span(50_000, 53_000), span(90_000, 93_000)]).add.count, 2)
        XCTAssertTrue(plan([span(96_000, now - 120)]).add.isEmpty, "it may still be going")
    }
    func testNeverTheSameOneTwiceWhenItsEdgesMove() {
        let row = (start: 90_000, end: 93_000, sport: "Running", manual: true)
        XCTAssertEqual(plan([span(89_900, 93_100)], rows: [row], [entry(90_000, 93_000)]), .init())
        XCTAssertEqual(plan([span(89_900, 93_100)], rows: [], [entry(90_000, 93_000, removed: true)]), .init(), "removed stays removed")
        XCTAssertEqual(plan([span(89_900, 93_100)], rows: [], [entry(90_000, 93_000)]), .init(), "deleted from the list stays deleted")
        XCTAssertEqual(plan([span(89_900, 93_100)], rows: [row]), .init(), "one the wearer logged is theirs")
    }
    func testOneThatCarriedOnGrowsUntilTheWearerHasAnswered() {
        let row = (start: 90_000, end: 93_000, sport: "Running", manual: true)
        XCTAssertEqual(plan([span(90_000, 94_000)], rows: [row], [entry(90_000, 93_000)]).extend, [span(90_000, 94_000)])
        XCTAssertEqual(plan([span(90_000, 94_000)], rows: [row], [entry(90_000, 93_000, reviewed: true)]), .init())
    }
    func testGivesWayToAnotherRecordingOfTheSameWorkout() {
        let mine = (start: 90_000, end: 93_000, sport: "Running", manual: true)
        let watch = (start: 89_700, end: 93_100, sport: "HIIT", manual: false)
        XCTAssertEqual(plan([], rows: [mine, watch], [entry(90_000, 93_000)]).retire, [90_000])
        XCTAssertEqual(plan([], rows: [watch], [entry(90_000, 93_000)]).retire, [90_000], "also when the list already hides ours")
        XCTAssertEqual(plan([], rows: [mine, watch], [entry(90_000, 93_000, reviewed: true)]), .init(), "not one the wearer kept")
        XCTAssertEqual(plan([], rows: [mine, (start: 92_900, end: 95_000, sport: "Walking", manual: false)], [entry(90_000, 93_000)]), .init())
    }
}

final class WorkoutTypeGuessTests: XCTestCase {
    private typealias G = WorkoutTypeGuess
    private let run = G.Features(still: 0.05, walk: 0.1, run: 0.85, coverage: 1, motion: 0.9, above: 105)
    private let lift = G.Features(still: 0.8, walk: 0.2, run: 0, coverage: 1, motion: 0.12, above: 50)
    private let row = G.Features(still: 0.3, walk: 0.7, run: 0, coverage: 1, motion: 0.4, above: 85)
    private let day = 86_400
    private func history(_ sets: [(String, G.Features)]) -> [G.Past] {
        (0..<4).flatMap { i in sets.map { G.Past(sport: $0.0, start: i * day, features: $0.1) } }
    }

    func testNamesItAfterTheWearersOwnLikeSessions() {
        let past = history([("Running", run), ("Weightlifting", lift), ("Row machine", row)])
        let names = ["Row machine", "Weightlifting", "Running"]
        for (f, name) in [(run, "Running"), (lift, "Weightlifting"), (row, "Row machine")] {
            XCTAssertEqual(G.ranked(f, start: 10 * day, history: past, names: names).first, name)
        }
    }
    func testOffersFourDifferentChoices() {
        for f in [run, lift, row] {
            for past in [[], history([("Running", run), ("Strength Training", lift)])] {
                let r = G.ranked(f, start: 10 * day, history: past, names: ["Strength Training", "Strength", "Running"])
                XCTAssertEqual(r.count, 4)
                XCTAssertEqual(Set(r.map(G.family)).count, 4)
            }
        }
    }
    func testANewWearerStillGetsRunsAndLifting() {
        XCTAssertEqual(G.ranked(run, start: day, history: [], names: []).first, "Running")
        XCTAssertEqual(G.ranked(lift, start: day, history: [], names: []).first, "Strength")
        XCTAssertEqual(G.ranked(row, start: day, history: [], names: []).first, G.unknown)
    }
    func testAStrapWithoutMovementReadingsDoesNotGuess() {
        var f = run; f.coverage = 0
        XCTAssertEqual(G.ranked(f, start: 10 * day, history: history([("Running", run)]), names: ["Running"]), ["Workout", "Running", "Strength", "HIIT"])
    }
    func testNothingLikeItIsNotForcedIntoAName() {
        let odd = G.Features(still: 0, walk: 0.7, run: 0, coverage: 1, motion: 3, above: 20)
        XCTAssertEqual(G.ranked(odd, start: 10 * day, history: history([("Weightlifting", lift), ("Row machine", row)]), names: []).first, G.unknown)
    }
}

final class AutoWorkoutGateTests: XCTestCase {
    private let rest = 50
    /// One reading per second: each part is (minutes, bpm).
    private func hr(_ parts: [(min: Int, bpm: Int)], from start: Int = 0) -> [(ts: Int, bpm: Int)] {
        parts.flatMap { Array(repeating: $0.bpm, count: $0.min * 60) }.enumerated().map { (start + $0.offset, $0.element) }
    }
    private func offered(_ hr: [(ts: Int, bpm: Int)], restingBpm: Int? = 50) -> [DetectedWorkout] {
        AutoWorkoutDetector.detect(hr: hr, restingBpm: restingBpm)
            .flatMap { AutoWorkoutGate.workouts(in: $0, hr: hr, restingBpm: restingBpm) }
    }

    /// The reason for the cut: 16 minutes of walking there and 50 of cooling down used to be part of the workout.
    func testTheWalkThereAndTheCoolDownAreCutOff() throws {
        for (level, length) in [(140, 40), (155, 30), (130, 60)] {
            let found = offered(hr([(16, 84), (length, level), (50, 85), (30, 60)]))
            XCTAssertEqual(found.count, 1)
            let w = try XCTUnwrap(found.first)
            XCTAssertEqual(Double(w.startSec) / 60, 16, accuracy: 4, "start at \(level)")
            XCTAssertEqual(Double(w.endSec) / 60, Double(16 + length), accuracy: 4, "end at \(level)")
        }
    }

    func testABriskWalkIsNotAWorkout() {
        XCTAssertTrue(offered(hr([(5, 60), (45, 93), (2, 118), (5, 60)])).isEmpty)
    }

    func testAShortRestStaysInsideOneWorkoutAndALongOneSplitsTwo() {
        XCTAssertEqual(offered(hr([(25, 145), (7, 85), (25, 145)])).count, 1)
        XCTAssertEqual(offered(hr([(25, 145), (9, 85), (25, 145)])).count, 2)
    }

    func testAShortEffortCountsOnlyWhenItIsHard() {
        XCTAssertEqual(offered(hr([(3, 60), (15, 160), (3, 60)])).count, 1)
        XCTAssertTrue(offered(hr([(3, 60), (6, 115), (1, 135), (6, 115), (3, 60)])).isEmpty)
    }

    /// Lifting averages too little for a bar on the average alone, but lasts and swings with every set.
    func testALongLiftingSessionCountsAndTheSameAverageHeldFlatDoesNot() {
        let sets = Array(repeating: [(min: 1, bpm: 118), (min: 2, bpm: 86)], count: 20).flatMap { $0 }
        XCTAssertEqual(offered(hr([(5, 60)] + sets + [(5, 60)])).count, 1)
        XCTAssertTrue(offered(hr([(5, 60), (60, 97), (5, 60)])).isEmpty)
    }

    /// The false alarms this removes: a busy afternoon with the heart rate still up from the morning's workout.
    func testAStretchAfterAWorkoutNeedsMoreUnlessItIsARun() {
        func afterglow(_ minutes: Int, _ bpm: Int, hoursSince: Double, running: Bool = false) -> Bool {
            let w = DetectedWorkout(startSec: 100_000, endSec: 100_000 + minutes * 60, avgBpm: bpm, peakBpm: bpm, durationMin: minutes)
            return AutoWorkoutGate.isAfterglow(w, hr: hr([(minutes, bpm)], from: 100_000), restingBpm: rest,
                                               earlierEnds: [100_000 - Int(hoursSince * 3600)], running: running)
        }
        for (minutes, bpm) in [(88, 104), (107, 97), (17, 145)] {
            XCTAssertTrue(afterglow(minutes, bpm, hoursSince: 2), "\(minutes) min at \(bpm)")
            XCTAssertFalse(afterglow(minutes, bpm, hoursSince: 9), "too long ago to be the reason")
            XCTAssertFalse(afterglow(minutes, bpm, hoursSince: 2, running: true), "a run is a run")
            XCTAssertFalse(afterglow(minutes, bpm, hoursSince: -1), "a later workout explains nothing")
        }
        XCTAssertFalse(afterglow(50, 155, hoursSince: 2), "a hard second session still counts")
    }

    func testAppleHealthWaitsForAnAnswerOrAnHour() {
        var e = AutoWorkoutEntry(start: 0, end: 3000, sport: "HIIT", alternatives: [], addedAt: 10_000)
        XCTAssertTrue(e.waitsForHealth(now: 10_600))
        XCTAssertFalse(e.waitsForHealth(now: 13_600))
        e.reviewed = true
        XCTAssertFalse(e.waitsForHealth(now: 10_600))
    }

    func testAnUnknownRestingUsesTheDetectorsDefault() {
        XCTAssertEqual(offered(hr([(40, 142)]), restingBpm: nil).count, 1)   // rest 60: peak needs 140
        XCTAssertTrue(offered(hr([(40, 138)]), restingBpm: nil).isEmpty)
    }

    func testGapsInTheReadingsDoNotCrash() {
        let holes = hr([(40, 145)]).filter { ($0.ts / 60) % 3 != 1 }
        XCTAssertEqual(offered(holes).count, 1)
        XCTAssertTrue(AutoWorkoutGate.workouts(
            in: DetectedWorkout(startSec: 0, endSec: 1320, avgBpm: 140, peakBpm: 150, durationMin: 22),
            hr: [], restingBpm: rest).isEmpty)
    }

    func testADismissedStretchStaysDismissedWhenItsEdgesMove() {
        let w = DetectedWorkout(startSec: 1_000, endSec: 3_000, avgBpm: 140, peakBpm: 150, durationMin: 33)
        XCTAssertEqual(Repository.undismissedCandidates([w], autoDismissedTokens: ["200:6000"], detectedDismissedTokens: []), [])
        XCTAssertEqual(Repository.undismissedCandidates([w], autoDismissedTokens: ["3000:6000"], detectedDismissedTokens: []), [w])
    }
}

@MainActor
final class ScoreRevealMemoryTests: XCTestCase {
    func testAScoreSweepsOnlyWhenItIsNew() {
        let key = "test.\(UUID().uuidString)"
        XCTAssertTrue(ScoreRevealMemory.isNew(0.32, key: key), "the first showing sweeps")
        XCTAssertFalse(ScoreRevealMemory.isNew(0.32, key: key), "coming back to the same score does not")
        XCTAssertTrue(ScoreRevealMemory.isNew(0.40, key: key), "a changed score sweeps again")
        XCTAssertTrue(ScoreRevealMemory.isNew(0.40, key: nil), "an unnamed ring keeps sweeping every time")
    }
}
