import XCTest
@testable import Strand

/// Garmin Connect sends a workout's highest and lowest heart rate to Apple Health, never the trace.
final class GarminHealthTests: XCTestCase {
    func testHighAndLowAreNotATrace() {
        XCTAssertFalse(HealthWorkoutDetail.isTrace(count: 0, seconds: 3600))
        XCTAssertFalse(HealthWorkoutDetail.isTrace(count: 2, seconds: 3600))
        XCTAssertFalse(HealthWorkoutDetail.isTrace(count: 2, seconds: 60))
        XCTAssertFalse(HealthWorkoutDetail.isTrace(count: 12, seconds: 3600))
    }

    func testWatchRecordingIsATrace() {
        XCTAssertTrue(HealthWorkoutDetail.isTrace(count: 720, seconds: 3600))
        XCTAssertTrue(HealthWorkoutDetail.isTrace(count: 30, seconds: 3600))
        XCTAssertTrue(HealthWorkoutDetail.isTrace(count: 15, seconds: 480))
    }

    /// The strap's automatic workout gives way to the Garmin's own record of it, even when they start
    /// a few minutes apart and call the sport something else.
    func testGarminWorkoutReplacesTheAutomaticOne() {
        let auto = AutoWorkoutEntry(start: 1_000, end: 4_600, sport: "Workout", alternatives: [], addedAt: 5_000)
        let rows = [(start: 1_000, end: 4_600, sport: "Workout", manual: true),
                    (start: 1_240, end: 4_500, sport: "Running", manual: false)]
        XCTAssertEqual(AutoWorkoutPlan.plan(found: [], rows: rows, entries: [auto], now: 9_000).retire, [1_000])
    }
}
