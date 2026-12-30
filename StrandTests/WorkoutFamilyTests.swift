import XCTest
import WhoopStore
@testable import Strand

final class WorkoutFamilyTests: XCTestCase {
    func testFamilies() {
        XCTAssertEqual(WorkoutFamily.of("Treadmill run"), .run)
        XCTAssertEqual(WorkoutFamily.of("Hiking"), .walk)
        XCTAssertEqual(WorkoutFamily.of("Indoor cycle"), .ride)
        XCTAssertEqual(WorkoutFamily.of("Pool swim"), .swim)
        XCTAssertEqual(WorkoutFamily.of("Row machine"), .row)
        XCTAssertEqual(WorkoutFamily.of("Weightlifting"), .strength)
        XCTAssertEqual(WorkoutFamily.of("Hyrox"), .intervals)
        XCTAssertEqual(WorkoutFamily.of("Yoga"), .mindBody)
        XCTAssertEqual(WorkoutFamily.of("Triathlon"), .multisport)
        XCTAssertEqual(WorkoutFamily.of("Tennis"), .sport)
        XCTAssertEqual(WorkoutFamily.of("detected"), .other)
        XCTAssertEqual(WorkoutFamily.of("Morning trail run"), .run)       // free-typed
    }

    func testPaces() {
        // 1500 m in 30:00 → 2:00 per 100 m; 2000 m on the erg in 8:00 → 2:00 per 500 m.
        XCTAssertEqual(WorkoutFamily.swimPace(seconds: 1800, meters: 1500, imperial: false), "2:00 /100m")
        XCTAssertEqual(WorkoutFamily.rowSplit(seconds: 480, meters: 2000), "2:00 /500m")
        XCTAssertNil(WorkoutFamily.swimPace(seconds: 600, meters: 0, imperial: false))
    }

    private func w(_ start: Int, _ end: Int, _ sport: String, _ source: String = "manual") -> WorkoutRow {
        WorkoutRow(startTs: start, endTs: end, sport: sport, source: source, durationS: Double(end - start),
                   energyKcal: nil, avgHr: nil, maxHr: nil, strain: nil, distanceM: nil,
                   zonesJSON: nil, notes: nil, steps: nil)
    }

    func testSessionPartsChainBackToBackManualWorkouts() {
        let run = w(1_000, 1_600, "Running")
        let wall = w(1_608, 1_900, "HIIT")
        let run2 = w(1_905, 2_500, "Running")
        let later = w(9_000, 9_600, "Yoga")                 // hours later: its own session
        let watch = w(2_500, 3_000, "Running", "apple-health") // not a NOOP part
        let rows = [later, run2, watch, run, wall]
        XCTAssertEqual(WorkoutFamily.sessionParts(around: wall, in: rows).map(\.startTs), [1_000, 1_608, 1_905])
        XCTAssertEqual(WorkoutFamily.sessionParts(around: later, in: rows), [])
    }
}
