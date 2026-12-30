import XCTest
@testable import Strand

final class RouteSplitsTests: XCTestCase {
    /// Points due north from the equator: 0.001° of latitude is ~111.2 m.
    private func path(_ legs: [(meters: Double, seconds: Double)]) -> [WorkoutRoutePoint] {
        var lat = 0.0, t: Int64 = 1_000_000
        var out = [WorkoutRoutePoint(lat: 0, lon: 0, accuracyM: 5, tMs: t)]
        for leg in legs {
            lat += leg.meters / 111_194.9
            t += Int64(leg.seconds * 1000)
            out.append(WorkoutRoutePoint(lat: lat, lon: 0, accuracyM: 5, tMs: t))
        }
        return out
    }

    func testEvenPaceGivesWholeKilometres() {
        // 2.5 km at exactly 5:00 /km in 100 m steps of 30 s.
        let splits = RouteSplits.compute(path(Array(repeating: (100, 30), count: 25)))
        XCTAssertEqual(splits.count, 3)
        XCTAssertEqual(splits[0].seconds, 300, accuracy: 0.5)
        XCTAssertEqual(splits[1].seconds, 300, accuracy: 0.5)
        XCTAssertEqual(splits[2].meters, 500, accuracy: 1)
        XCTAssertEqual(splits[2].secondsPerUnit(1000), 300, accuracy: 0.5)
    }

    func testPauseIsNotCountedAsTime() {
        // 1 km at 5:00, a 3-minute stand still, then 1 km at 4:00: the stop belongs to neither split.
        let legs = Array(repeating: (100.0, 30.0), count: 10) + [(2.0, 180.0)]
            + Array(repeating: (100.0, 24.0), count: 10)
        let splits = RouteSplits.compute(path(legs))
        XCTAssertEqual(splits.count, 2)
        XCTAssertEqual(splits[0].seconds, 300, accuracy: 0.5)
        XCTAssertEqual(splits[1].seconds, 240, accuracy: 1)
    }

    func testSegmentCrossingABoundaryIsInterpolated() {
        // One 1.5 km segment in 450 s: the first km closes at 300 s.
        let splits = RouteSplits.compute(path([(1_500, 450)]))
        XCTAssertEqual(splits[0].seconds, 300, accuracy: 0.5)
        XCTAssertEqual(splits[1].meters, 500, accuracy: 1)
    }

    func testMileSplitsAndTinyTailDropped() {
        let splits = RouteSplits.compute(path(Array(repeating: (100, 30), count: 17)), unitMeters: 1_609.344)
        XCTAssertEqual(splits.count, 1)                       // 1.7 km: one mile + a 91 m tail, dropped
        XCTAssertEqual(splits[0].seconds, 482.8, accuracy: 1)
    }

    func testWalkingWhileTheWatchIsPausedIsNotCounted() {
        // 1 km at 5:00, 90 m walked in a 2-minute pause, then 1 km at 5:00.
        let run = Array(repeating: (meters: 100.0, seconds: 30.0), count: 10)
        let splits = RouteSplits.compute(path(run + [(90, 120)] + run))
        XCTAssertEqual(splits.count, 2)
        XCTAssertEqual(splits[1].seconds, 300, accuracy: 1)
    }

    func testLostGpsAtRunningPaceStillCounts() {
        // The signal drops for 200 m at the same pace: that distance and time are the run's own.
        let run = Array(repeating: (meters: 100.0, seconds: 30.0), count: 8)
        let splits = RouteSplits.compute(path(run + [(200, 60)]))
        XCTAssertEqual(splits.count, 1)
        XCTAssertEqual(splits[0].seconds, 300, accuracy: 1)
    }
}
