import XCTest
@testable import Strand

/// The workout timer against a typical session: "session A", three EMOM 10′ blocks, each alternating two
/// exercises every minute, 2′ rest between blocks, and a switch needing 10–15 s of warning.
final class WorkoutTimerPlanTests: XCTestCase {
    private var sessionA: WorkoutTimerConfig {
        var c = WorkoutTimerConfig()
        c.mode = .emom
        c.emomEverySec = 60
        c.emomTotalSec = 600
        c.blocks = 3
        c.blockRestSec = 120
        c.warningSec = 10
        c.names = [["250/200m Ski", "Burpee broad jump"],
                   ["250/200m Row", "Wall balls"],
                   ["350/280m Air Bike", "Farmer carry"]]
        return c
    }

    func testSessionAShape() {
        let segs = WorkoutTimerPlan.segments(sessionA)
        XCTAssertEqual(segs.count, 32)                                   // 3 × 10 minutes + 2 block rests
        XCTAssertEqual(WorkoutTimerPlan.totalSeconds(sessionA), 2_040)    // 34 minutes
        XCTAssertEqual(segs.filter { $0.kind == .blockRest }.map(\.start), [600, 1_320])
        XCTAssertEqual(segs.filter { $0.kind == .blockRest }.map(\.seconds), [120, 120])
    }

    func testSessionANamesAlternatePerBlock() {
        let work = WorkoutTimerPlan.segments(sessionA).filter { $0.kind == .work }
        XCTAssertEqual(work[0].name, "250/200m Ski")          // block 1, minute 1 (odd)
        XCTAssertEqual(work[1].name, "Burpee broad jump")     // block 1, minute 2 (even)
        XCTAssertEqual(work[9].name, "Burpee broad jump")     // block 1, minute 10
        XCTAssertEqual(work[10].name, "250/200m Row")         // block 2, minute 1
        XCTAssertEqual(work[11].name, "Wall balls")
        XCTAssertEqual(work[20].name, "350/280m Air Bike")    // block 3, minute 1
        XCTAssertEqual(work[29].name, "Farmer carry")         // block 3, minute 10
        XCTAssertEqual(work[10].step, 1)
        XCTAssertEqual(work[10].block, 2)
        XCTAssertEqual(work[10].stepsInBlock, 10)
    }

    func testSessionACues() {
        let cues = WorkoutTimerPlan.cues(sessionA)
        func at(_ cue: WorkoutTimerPlan.Cue) -> [Int] { cues.filter { $0.cue == cue }.map(\.at) }
        // Start: the very beginning and after each block rest.
        XCTAssertEqual(at(.start), [0, 720, 1_440])
        // Switch: every minute inside a block, 9 per block.
        XCTAssertEqual(at(.switchExercise).count, 27)
        XCTAssertEqual(Array(at(.switchExercise).prefix(3)), [60, 120, 180])
        XCTAssertFalse(at(.switchExercise).contains(600))     // 10:00 is the block rest, not a switch
        XCTAssertFalse(at(.switchExercise).contains(720))     // 12:00 starts block 2
        // Rest at the end of blocks 1 and 2; finish at 34:00.
        XCTAssertEqual(at(.rest), [600, 1_320])
        XCTAssertEqual(at(.finish), [2_040])
        // A warning 10 s before every change: 30 minutes + 2 rests, the last one ahead of the finish.
        XCTAssertEqual(at(.warning).count, 32)
        XCTAssertEqual(Array(at(.warning).prefix(2)), [50, 110])
        XCTAssertTrue(at(.warning).contains(710))             // 10 s before block 2 starts
        XCTAssertEqual(at(.warning).last, 2_030)
        // In time order, nothing twice at one moment.
        XCTAssertEqual(cues.map(\.at), cues.map(\.at).sorted())
    }

    func testBuzzChoicesAreTheOnesConfigured() {
        var c = sessionA
        c.switchBuzz = .double
        c.warningBuzz = .off
        XCTAssertEqual(WorkoutTimerPlan.buzz(for: .switchExercise, in: c).loops, 2)
        XCTAssertEqual(WorkoutTimerPlan.buzz(for: .warning, in: c).loops, 0)
        XCTAssertEqual(WorkoutTimerPlan.buzz(for: .finish, in: c).loops, 5)
    }

    func testIntervalsAndCountdown() {
        var c = WorkoutTimerConfig()
        c.mode = .intervals; c.workSec = 40; c.restSec = 20; c.rounds = 3; c.warningSec = 0
        let cues = WorkoutTimerPlan.cues(c)
        XCTAssertEqual(cues.map(\.cue), [.start, .rest, .start, .rest, .start, .finish])
        XCTAssertEqual(cues.map(\.at), [0, 40, 60, 100, 120, 160])

        var d = WorkoutTimerConfig()
        d.mode = .countdown; d.countdownSec = 300; d.warningSec = 60
        XCTAssertEqual(WorkoutTimerPlan.cues(d).map(\.cue), [.start, .warning, .finish])
        XCTAssertEqual(WorkoutTimerPlan.cues(d).map(\.at), [0, 240, 300])
    }

    func testOneNameListCarriesToLaterBlocks() {
        var c = sessionA
        c.names = [["A", "B"]]
        let work = WorkoutTimerPlan.segments(c).filter { $0.kind == .work }
        XCTAssertEqual(work[20].name, "A")
        XCTAssertEqual(work[21].name, "B")
    }
}
