import XCTest
@testable import Strand

@MainActor
final class WorkoutTimerTests: XCTestCase {
    private func sessionA() -> WorkoutTimerConfig {
        var c = WorkoutTimerConfig()
        c.mode = .emom; c.emomEverySec = 60; c.emomTotalSec = 600
        c.blocks = 3; c.blockRestSec = 120; c.warningSec = 10
        c.startBuzz = .triple; c.switchBuzz = .double; c.warningBuzz = .tap; c.restBuzz = .tap; c.finishBuzz = .long
        return c
    }

    func testBuzzesAtTheRightSecondsThroughPauseAndSleep() {
        let timer = WorkoutTimer(defaults: UserDefaults(suiteName: "WorkoutTimerTests")!)
        var buzzes: [UInt8] = []
        timer.buzz = { buzzes.append($0) }
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

        timer.start(sessionA(), at: t0)
        XCTAssertEqual(buzzes, [3])                               // start: triple
        timer.tick(now: at(49)); XCTAssertEqual(buzzes, [3])
        timer.tick(now: at(50)); XCTAssertEqual(buzzes, [3, 1])   // 10 s warning: tap
        timer.tick(now: at(60)); XCTAssertEqual(buzzes, [3, 1, 2]) // switch exercise: double
        XCTAssertEqual(timer.current(at: at(60))?.segment.step, 2)
        XCTAssertEqual(timer.current(at: at(61))?.remaining, 59)

        // Paused 100 s: the clock holds still and nothing fires.
        timer.togglePause(at: at(65))
        timer.tick(now: at(150)); XCTAssertEqual(buzzes.count, 3)
        XCTAssertEqual(timer.elapsed(at: at(150)), 65)
        timer.togglePause(at: at(165))
        timer.tick(now: at(215))                                   // elapsed 115: warning at 110, 5 s late → still fires
        XCTAssertEqual(buzzes, [3, 1, 2, 1])

        // The phone slept from elapsed 115 to 300: everything in between is skipped, the cue due now fires.
        timer.tick(now: at(400))                                   // elapsed 300 → switch at 300
        XCTAssertEqual(buzzes, [3, 1, 2, 1, 2])

        // Block rest at 10:00, then the finish at 34:00 with its long buzz.
        timer.tick(now: at(700)); XCTAssertEqual(buzzes.last, 1)  // elapsed 600 → rest: tap
        XCTAssertEqual(timer.current(at: at(700))?.segment.kind, .blockRest)
        timer.tick(now: at(2_100 + 30)); XCTAssertEqual(buzzes.last, 1) // elapsed 2030 → final warning
        timer.tick(now: at(2_140)); XCTAssertEqual(buzzes.last, 5)      // elapsed 2040 → finish: long
        XCTAssertTrue(timer.finished)
        XCTAssertFalse(timer.isActive)
    }

    func testOffSendsNothing() {
        let timer = WorkoutTimer(defaults: UserDefaults(suiteName: "WorkoutTimerTests")!)
        var buzzes: [UInt8] = []
        timer.buzz = { buzzes.append($0) }
        var c = sessionA(); c.startBuzz = .off; c.warningBuzz = .off
        let t0 = Date(timeIntervalSince1970: 2_000_000)
        timer.start(c, at: t0)
        timer.tick(now: t0.addingTimeInterval(50))
        XCTAssertEqual(buzzes, [])
        timer.tick(now: t0.addingTimeInterval(60))
        XCTAssertEqual(buzzes, [2])
    }
}
