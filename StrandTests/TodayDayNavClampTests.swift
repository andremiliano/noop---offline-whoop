import XCTest
import WhoopStore
@testable import Strand

/// #817 - the day-nav swipe / chevron clamp. The same pure bounds back the swipe gesture, the prev/next
/// chevrons and the date jump, so they are pinned here: a swipe or tap can never reach a FUTURE day
/// (offset < 0) or a day OLDER than the earliest banked day (offset > maxOffset). A wrong sign or a
/// drifted bound would let the user strand on an empty day, so the contract is locked by these tests.
final class TodayDayNavClampTests: XCTestCase {

    // MARK: - clampedDayOffset

    func testStepOlderIncrementsOffsetWithinBounds() {
        // From today (0), a left-swipe / older step (+1) reaches yesterday (1).
        XCTAssertEqual(TodayView.clampedDayOffset(current: 0, delta: 1, maxOffset: 30), 1)
    }

    func testStepNewerDecrementsOffset() {
        // From two days back, a right-swipe / newer step (-1) reaches one day back.
        XCTAssertEqual(TodayView.clampedDayOffset(current: 2, delta: -1, maxOffset: 30), 1)
    }

    func testCannotGoNewerThanToday() {
        // Already on today (0); a newer step (-1) is clamped at 0 - no future day.
        XCTAssertEqual(TodayView.clampedDayOffset(current: 0, delta: -1, maxOffset: 30), 0)
    }

    func testCannotGoOlderThanEarliestDay() {
        // On the earliest day (offset == maxOffset); an older step (+1) is clamped at maxOffset.
        XCTAssertEqual(TodayView.clampedDayOffset(current: 5, delta: 1, maxOffset: 5), 5)
    }

    func testZeroMaxOffsetPinsToToday() {
        // No history yet (maxOffset 0): neither direction leaves today.
        XCTAssertEqual(TodayView.clampedDayOffset(current: 0, delta: 1, maxOffset: 0), 0)
        XCTAssertEqual(TodayView.clampedDayOffset(current: 0, delta: -1, maxOffset: 0), 0)
    }

    func testNegativeMaxOffsetTreatedAsZero() {
        // A defensive negative bound collapses to "today only" rather than inverting the clamp.
        XCTAssertEqual(TodayView.clampedDayOffset(current: 0, delta: 1, maxOffset: -3), 0)
    }

    // MARK: - maxDayOffset

    func testMaxDayOffsetCountsWholeDaysBackToEarliest() {
        // Earliest banked day is 4 days before today -> 4 reachable past days.
        XCTAssertEqual(TodayView.maxDayOffset(earliestDayKey: "2026-06-24", todayKey: "2026-06-28"), 4)
    }

    func testMaxDayOffsetZeroWhenEarliestIsToday() {
        XCTAssertEqual(TodayView.maxDayOffset(earliestDayKey: "2026-06-28", todayKey: "2026-06-28"), 0)
    }

    func testMaxDayOffsetZeroWhenNoData() {
        XCTAssertEqual(TodayView.maxDayOffset(earliestDayKey: nil, todayKey: "2026-06-28"), 0)
    }

    func testMaxDayOffsetZeroForUnparseableKey() {
        XCTAssertEqual(TodayView.maxDayOffset(earliestDayKey: "not-a-date", todayKey: "2026-06-28"), 0)
    }

    func testMaxDayOffsetClampsFutureEarliestToZero() {
        // A stray future-dated earliest key must not yield a negative reach.
        XCTAssertEqual(TodayView.maxDayOffset(earliestDayKey: "2026-07-01", todayKey: "2026-06-28"), 0)
    }

    // MARK: - pickedDayOffset (#16 - 00:00-04:00 rollover)

    /// Picking the logical day itself is always offset 0, whatever the wall clock says.
    func testPickedDayOffsetSameLogicalDayIsZero() {
        let cal = Calendar.current
        let logical = cal.date(from: DateComponents(year: 2026, month: 6, day: 28))!
        XCTAssertEqual(TodayView.pickedDayOffset(pickedDate: logical, anchorLogicalDay: logical), 0)
    }

    /// THE rollover case: at 02:00 on the 29th the logical day is still the 28th. Picking the 28th must be
    /// offset 0 (today), and picking the 29th - the calendar day that raw Date() would have used as the
    /// anchor - must clamp to 0, never a negative/future offset.
    func testPickedDayOffsetInRolloverWindowAnchorsToLogicalDay() {
        let cal = Calendar.current
        let logical = cal.date(from: DateComponents(year: 2026, month: 6, day: 28))!          // logical "today"
        let calendarDay = cal.date(from: DateComponents(year: 2026, month: 6, day: 29))!      // wall-clock day at 02:00
        // The logical day reads as today.
        XCTAssertEqual(TodayView.pickedDayOffset(pickedDate: logical, anchorLogicalDay: logical), 0)
        // The wall-clock-ahead day clamps to today rather than going negative.
        XCTAssertEqual(TodayView.pickedDayOffset(pickedDate: calendarDay, anchorLogicalDay: logical), 0)
    }

    /// A genuine past pick counts whole days back from the logical anchor.
    func testPickedDayOffsetCountsWholeDaysBack() {
        let cal = Calendar.current
        let logical = cal.date(from: DateComponents(year: 2026, month: 6, day: 28))!
        let picked = cal.date(from: DateComponents(year: 2026, month: 6, day: 24))!
        XCTAssertEqual(TodayView.pickedDayOffset(pickedDate: picked, anchorLogicalDay: logical), 4)
    }

    // MARK: - daySwipeDelta (#2378)

    /// A rightward drag reveals the past, so it steps OLDER (+1). Twin of the Kotlin
    /// `DayNavTest.rightwardSwipeGoesOlder`, which pins the same direction for `dayNavSwipeTarget`.
    func testRightwardSwipeStepsOlder() {
        XCTAssertEqual(TodayView.daySwipeDelta(dx: 120), 1)
        XCTAssertEqual(TodayView.daySwipeDelta(dx: 51), 1)
    }

    /// A leftward drag brings the later day in from the right, so it steps NEWER (-1). Twin of the
    /// Kotlin `DayNavTest.leftwardSwipeGoesNewerClampedAtToday` (the clamp itself is covered above).
    func testLeftwardSwipeStepsNewer() {
        XCTAssertEqual(TodayView.daySwipeDelta(dx: -120), -1)
        XCTAssertEqual(TodayView.daySwipeDelta(dx: -51), -1)
    }

    /// Composed with the clamp: from today a leftward swipe cannot reach a future day, and a rightward
    /// one reaches yesterday — the two halves the gesture closures actually chain.
    func testSwipeDeltaComposedWithClamp() {
        let older = TodayView.daySwipeDelta(dx: 200)
        XCTAssertEqual(TodayView.clampedDayOffset(current: 0, delta: older, maxOffset: 30), 1)
        let newer = TodayView.daySwipeDelta(dx: -200)
        XCTAssertEqual(TodayView.clampedDayOffset(current: 0, delta: newer, maxOffset: 30), 0)
        XCTAssertEqual(TodayView.clampedDayOffset(current: 5, delta: newer, maxOffset: 30), 4)
    }

    // MARK: - dayPickerRange (the home screen's calendar stops where its arrows stop)

    func testCalendarRangeMatchesArrowBounds() {
        let cal = Calendar.current
        let anchor = cal.date(from: DateComponents(year: 2026, month: 6, day: 28, hour: 9))!
        for maxOffset in [0, 1, 4, 90, 400] {
            let range = LiquidTodayView.dayPickerRange(anchorLogicalDay: anchor, maxOffset: maxOffset)
            XCTAssertEqual(range.upperBound, anchor)
            // Picking the oldest offered day lands on the last offset the back arrow can reach.
            XCTAssertEqual(LiquidTodayView.pickedDayOffset(pickedDate: range.lowerBound, anchorLogicalDay: anchor),
                           LiquidTodayView.clampedDayOffset(current: maxOffset, delta: 1, maxOffset: maxOffset))
        }
        // A negative bound (no data yet) still yields a valid range holding only today.
        let empty = LiquidTodayView.dayPickerRange(anchorLogicalDay: anchor, maxOffset: -3)
        XCTAssertEqual(empty.lowerBound, cal.startOfDay(for: anchor))
    }

    // MARK: - An empty past day gives no advice

    func testADayWithoutANightIsRecognised() {
        func day(hrv: Double?, rhr: Int?, recovery: Double?) -> DailyMetric {
            DailyMetric(day: "2026-06-20", totalSleepMin: nil, efficiency: nil, deepMin: nil, remMin: nil,
                        lightMin: nil, disturbances: nil, restingHr: rhr, avgHrv: hrv, recovery: recovery,
                        strain: 9, exerciseCount: nil)
        }
        XCTAssertTrue(LiquidTodayView.hasNoNight(nil))
        XCTAssertTrue(LiquidTodayView.hasNoNight(day(hrv: nil, rhr: nil, recovery: nil)))   // effort alone
        XCTAssertFalse(LiquidTodayView.hasNoNight(day(hrv: 60, rhr: nil, recovery: nil)))
        XCTAssertFalse(LiquidTodayView.hasNoNight(day(hrv: nil, rhr: 50, recovery: nil)))
        XCTAssertFalse(LiquidTodayView.hasNoNight(day(hrv: nil, rhr: nil, recovery: 40)))
    }
}
