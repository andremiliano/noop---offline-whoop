import XCTest
@testable import Strand

/// Strap cadence in the workout type guess: lifting and HIIT move alike by the movement shares but not by steps.
final class WorkoutTypeCadenceTests: XCTestCase {
    private typealias G = WorkoutTypeGuess
    private let day = 86_400

    func testCounterRestartsAreNotSteps() {
        XCTAssertEqual(G.steps([100, 130, 160, 5, 35]), 90)
        XCTAssertEqual(G.steps([]), 0)
        XCTAssertEqual(G.steps([7]), 0)
    }

    func testCadenceIsStepsPerMinute() throws {
        // One counter sample a second for 10 minutes, rising 2 700 in all.
        let counters = (0...600).map { $0 * 9 / 2 }
        let f = try XCTUnwrap(G.features(bpms: Array(repeating: 120, count: 600), classes: Array(repeating: 0, count: 600),
                                         counters: counters, dynAccel: [0.2], seconds: 600, resting: 60))
        XCTAssertEqual(f.cadence, 270, accuracy: 0.01)
    }

    func testCadenceTellsLiftingFromHIITWhenTheyOtherwiseLookAlike() {
        func f(_ cadence: Double) -> G.Features {
            G.Features(still: 0.6, walk: 0.38, run: 0.02, coverage: 1, motion: 0.3, above: 60, cadence: cadence)
        }
        let past = (0..<4).flatMap { i in
            [G.Past(sport: "Weightlifting", start: i * day, features: f(27)),
             G.Past(sport: "HIIT", start: i * day + 3600, features: f(63))]
        }
        let names = ["HIIT", "Weightlifting"]
        XCTAssertEqual(G.ranked(f(25), start: 10 * day, history: past, names: names).first, "Weightlifting")
        XCTAssertEqual(G.ranked(f(66), start: 10 * day, history: past, names: names).first, "HIIT")
    }
}
