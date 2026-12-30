import XCTest
@testable import Strand

final class WorkoutSectionsTests: XCTestCase {
    private let t0 = 1_700_000_000

    /// 30-second bins from (seconds, steps-per-minute) stretches.
    private func bins(_ parts: [(sec: Int, spm: Double?)]) -> [WorkoutSections.Bin] {
        var out: [WorkoutSections.Bin] = []
        var t = t0
        for p in parts {
            for _ in 0..<(p.sec / WorkoutSections.binSec) {
                out.append(.init(start: t, steps: p.spm.map { $0 / 2 }))
                t += WorkoutSections.binSec
            }
        }
        return out
    }

    func testMovementSectionsAreRunWalkAndOnTheSpot() {
        let b = bins([(300, 165), (240, 10), (300, 165), (240, 90)])
        let end = t0 + 1080
        let s = WorkoutSections.sections(workoutStart: t0, workoutEnd: end, timerRuns: [], bins: b)
        XCTAssertEqual(s.map(\.label), [.move(.run), .move(.still), .move(.run), .move(.walk)])
    }

    func testAShortBlipFoldsIntoItsNeighbour() {
        // A 30-second stop at a crossing inside a run is not a section.
        let b = bins([(300, 165), (30, 0), (300, 165), (300, 10)])
        let s = WorkoutSections.sections(workoutStart: t0, workoutEnd: t0 + 930, timerRuns: [], bins: b)
        XCTAssertEqual(s.map(\.label), [.move(.run), .move(.still)])
        XCTAssertEqual(s[0].end, t0 + 630)
    }

    func testNoCadenceMeansNoEstimatedSections() {
        let b = bins([(600, nil)])
        XCTAssertEqual(WorkoutSections.sections(workoutStart: t0, workoutEnd: t0 + 600, timerRuns: [], bins: b), [])
    }

    func testAHyroxOutOfOrderStaysMovementOnly() {
        // Stations in any order: the sections are how the wearer moved, never a guessed station.
        let b = bins([(300, 165), (240, 90), (300, 165), (240, 10)])
        let s = WorkoutSections.sections(workoutStart: t0, workoutEnd: t0 + 1080, timerRuns: [], bins: b)
        XCTAssertEqual(s.map(\.label), [.move(.run), .move(.walk), .move(.run), .move(.still)])
    }

    func testTimerSectionsUseTheirNamesThenMovementThenTheIntervalNumber() {
        let run = WorkoutTimerRun(startTs: t0, endTs: t0 + 420, marks: [
            .init(ts: t0, kind: "work", name: "Ski", step: 1, block: 1),
            .init(ts: t0 + 60, kind: "work", name: nil, step: 2, block: 1),
            .init(ts: t0 + 120, kind: "work", name: nil, step: 3, block: 1),
            .init(ts: t0 + 300, kind: "blockRest", name: nil, step: 3, block: 1),
        ])
        // Cadence only for the first three minutes: running in minute 2, nothing measured after.
        let b = bins([(60, 10), (60, 170)])
        let s = WorkoutSections.sections(workoutStart: t0 - 30, workoutEnd: t0 + 600, timerRuns: [run], bins: b)
        XCTAssertEqual(s.map(\.label), [.named("Ski"), .move(.run), .interval(3), .rest])
        XCTAssertEqual(s.map(\.seconds), [60, 60, 180, 120])
        XCTAssertFalse(s.contains(where: \.estimated))
    }

    func testTimerWinsOverMovementAndIsClippedToTheWorkout() {
        let run = WorkoutTimerRun(startTs: t0 - 120, endTs: t0 + 240, marks: [
            .init(ts: t0 - 120, kind: "work", name: "A", step: 1, block: 1),
            .init(ts: t0 + 60, kind: "rest", name: nil, step: 1, block: 1),
            .init(ts: t0 + 120, kind: "work", name: "B", step: 2, block: 1),
        ])
        let b = bins([(600, 165)])
        let s = WorkoutSections.sections(workoutStart: t0, workoutEnd: t0 + 600, timerRuns: [run], bins: b)
        XCTAssertEqual(s.map(\.label), [.named("A"), .rest, .named("B")])
        XCTAssertEqual(s.first?.start, t0)
        XCTAssertEqual(s.last?.end, t0 + 240)
    }
}

@MainActor
final class WorkoutTimerLogTests: XCTestCase {
    func testTheLogRecordsWhenEachSectionReallyBeganThroughAPause() {
        let defaults = UserDefaults(suiteName: "WorkoutTimerLogTests")!
        defaults.removePersistentDomain(forName: "WorkoutTimerLogTests")
        let timer = WorkoutTimer(defaults: defaults)
        var c = WorkoutTimerConfig()
        c.mode = .intervals; c.workSec = 40; c.restSec = 20; c.rounds = 2; c.warningSec = 0
        c.names = [["Burpees", "Squats"]]
        let t0 = Date(timeIntervalSince1970: 2_000_000)
        timer.start(c, at: t0)
        timer.tick(now: t0.addingTimeInterval(10))
        timer.togglePause(at: t0.addingTimeInterval(10))
        timer.togglePause(at: t0.addingTimeInterval(40))        // 30 s paused
        timer.tick(now: t0.addingTimeInterval(72))              // elapsed 42: rest began 2 s ago
        // The phone sleeps through the rest's end; the next tick is 25 s into round 2.
        timer.tick(now: t0.addingTimeInterval(115))             // elapsed 85: work 2 began at 60
        timer.tick(now: t0.addingTimeInterval(131))             // elapsed 101: finished at 100
        let runs = WorkoutTimerLog.all(defaults)
        XCTAssertEqual(runs.count, 1)
        let r = runs[0]
        XCTAssertEqual(r.marks.map(\.kind), ["work", "rest", "work"])
        XCTAssertEqual(r.marks.map(\.name), ["Burpees", nil, "Squats"])
        XCTAssertEqual(r.marks.map(\.ts), [2_000_000, 2_000_070, 2_000_090])
        XCTAssertEqual(r.endTs, 2_000_130)
    }
}
