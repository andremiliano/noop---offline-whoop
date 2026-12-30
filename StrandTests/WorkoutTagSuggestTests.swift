import XCTest
@testable import Strand

final class WorkoutTagSuggestTests: XCTestCase {
    private let day = 86_400
    private let now = 1_800_000_000

    func testExerciseNamesPointToMuscles() {
        XCTAssertEqual(WorkoutTagSuggest.tags(forName: "Bench press 4x8"), [.chest, .triceps])
        XCTAssertEqual(WorkoutTagSuggest.tags(forName: "Supino inclinado"), [.chest, .triceps])
        XCTAssertEqual(WorkoutTagSuggest.tags(forName: "Barbell row"), [.back, .biceps])
        XCTAssertEqual(WorkoutTagSuggest.tags(forName: "250/200m Ski"), [.skiErg])
        XCTAssertEqual(WorkoutTagSuggest.tags(forName: "15 Burpees"), [.burpees])
        XCTAssertEqual(WorkoutTagSuggest.tags(forName: "Row 500m"), [.row])
        XCTAssertEqual(WorkoutTagSuggest.tags(forName: "Agachamento"), [.legs, .glutes])
        XCTAssertEqual(WorkoutTagSuggest.tags(forName: "Tricep pushdown"), [.triceps])
        XCTAssertEqual(WorkoutTagSuggest.tags(forName: "Leg curl"), [.legs, .glutes])
        XCTAssertEqual(WorkoutTagSuggest.tags(forName: "something else"), [])
    }

    func testStrengthSuggestsTheMuscleThatIsDueAndItsUsualPartner() {
        // Push day every ~4 days (chest + triceps), legs every ~4 days, last legs 1 day ago, last push 5 ago.
        let history: [(ts: Int, tags: [TrainTag])] = [
            (now - 13 * day, [.chest, .triceps]), (now - 9 * day, [.chest, .triceps]), (now - 5 * day, [.chest, .triceps]),
            (now - 9 * day + 3600, [.legs]), (now - 5 * day + 3600, [.legs]), (now - 1 * day, [.legs]),
        ]
        let s = WorkoutTagSuggest.forWorkout(family: .strength, timerNames: [], sectionTags: [], sectionMoves: [],
                                             history: history, now: now)
        XCTAssertEqual(Set(s.prefix(2)), [.chest, .triceps])
        XCTAssertLessThan(s.firstIndex(of: .chest)!, s.firstIndex(of: .legs) ?? 99)
    }

    func testTimerNamesOutrankHabit() {
        let history: [(ts: Int, tags: [TrainTag])] = [(now - 10 * day, [.chest])]
        let s = WorkoutTagSuggest.forWorkout(family: .strength, timerNames: ["Pull-ups", "Curl"], sectionTags: [],
                                             sectionMoves: [], history: history, now: now)
        XCTAssertEqual(Set(s.prefix(2)), [.back, .biceps])
    }

    func testNoEvidenceNoSuggestions() {
        XCTAssertEqual(WorkoutTagSuggest.forWorkout(family: .strength, timerNames: [], sectionTags: [], sectionMoves: [],
                                                    history: [], now: now), [])
    }

    func testHiitWorkoutCollectsItsSections() {
        let s = WorkoutTagSuggest.forWorkout(family: .intervals, timerNames: [], sectionTags: [.bike, .row],
                                             sectionMoves: [.run, .still], history: [], now: now)
        XCTAssertEqual(Set(s.prefix(3)), [.bike, .row, .run])
    }

    func testARunningSectionIsARun() {
        XCTAssertEqual(WorkoutTagSuggest.forSection(move: .run, name: nil, isHyrox: true, isRest: false,
                                                    taggedInWorkout: [], history: []).first, .run)
    }

    func testHyroxStationsAnyOrderButOnceEach() {
        // SkiErg and wall balls already done: they move to the back, and the station after wall balls in
        // race order is the last one, so nothing is nudged; every other station is still offered.
        let s = WorkoutTagSuggest.forSection(move: .still, name: nil, isHyrox: true, isRest: false,
                                             taggedInWorkout: [.skiErg, .wallBalls], history: [])
        XCTAssertFalse(s.contains(.skiErg))
        XCTAssertFalse(s.contains(.wallBalls))
        XCTAssertTrue(s.contains(.row))
        XCTAssertTrue(s.contains(.burpees))
    }

    func testHyroxNudgesTheNextStationAfterTheLastTagged() {
        let s = WorkoutTagSuggest.forSection(move: .still, name: nil, isHyrox: true, isRest: false,
                                             taggedInWorkout: [.burpees], history: [])
        XCTAssertEqual(s.first, .row)
    }

    func testTheWearersOwnHabitForAStillSectionWins() {
        var e = WorkoutTagEntry(startTs: now - day)
        e.sections = [.init(start: 0, tag: .bike, move: "still"), .init(start: 60, tag: .bike, move: "still")]
        let s = WorkoutTagSuggest.forSection(move: .still, name: nil, isHyrox: false, isRest: false,
                                             taggedInWorkout: [], history: [e, e])
        XCTAssertEqual(s.first, .bike)
        let hyrox = WorkoutTagSuggest.forSection(move: .still, name: nil, isHyrox: true, isRest: false,
                                                 taggedInWorkout: [], history: [e, e])
        XCTAssertEqual(hyrox.first, .bike)
    }

    func testANamedSectionUsesItsName() {
        XCTAssertEqual(WorkoutTagSuggest.forSection(move: .still, name: "Wall balls", isHyrox: false, isRest: false,
                                                    taggedInWorkout: [], history: []).first, .wallBalls)
    }

    func testTheStoreRoundTripsAndDropsEmptyEntries() {
        let d = UserDefaults(suiteName: "WorkoutTagSuggestTests")!
        d.removePersistentDomain(forName: "WorkoutTagSuggestTests")
        var e = WorkoutTagEntry(startTs: 42)
        e.tags = [.chest]
        WorkoutTagStore.save(e, sport: "Strength", d)
        XCTAssertEqual(WorkoutTagStore.load(startTs: 42, sport: "Strength", d).tags, [.chest])
        e.tags = []
        WorkoutTagStore.save(e, sport: "Strength", d)
        XCTAssertTrue(WorkoutTagStore.all(d).isEmpty)
    }
}

final class TrainingBalanceTests: XCTestCase {
    private let day = 86_400
    private let now = 1_800_000_000

    func testCountsTheWindowAndNamesMusclesThatFellOut() {
        let h: [(ts: Int, tags: [TrainTag])] = [
            (now - 1 * day, [.chest, .triceps]),
            (now - 4 * day, [.chest, .shoulders, .run]),
            (now - 20 * day, [.legs, .chest]),
            (now - 30 * day, [.back]),
        ]
        let s = TrainingBalance.summary(history: h, now: now)!
        XCTAssertEqual(s.trained.first, .init(tag: .chest, times: 2, daysAgo: 1))
        XCTAssertEqual(Set(s.trained.map(\.tag)), [.chest, .triceps, .shoulders, .run])
        // Longest ago first; cardio is never "missing".
        XCTAssertEqual(s.missing, [.back, .legs])
        XCTAssertTrue(TrainingBalance.coachLine(s).contains("chest 2x, last 1d ago"))
    }

    func testNothingTaggedIsNil() {
        XCTAssertNil(TrainingBalance.summary(history: [], now: now))
    }
}

final class RestDropTests: XCTestCase {
    func testDropFromPeakAtTheStartToTheLastFiveSeconds() {
        let secs: [WorkoutSections.Section] = [
            .init(start: 0, end: 40, label: .named("Bike"), move: nil, estimated: false),
            .init(start: 40, end: 60, label: .rest, move: nil, estimated: false),
            .init(start: 60, end: 100, label: .named("Bike"), move: nil, estimated: false),
            .init(start: 100, end: 110, label: .rest, move: nil, estimated: false), // too short
        ]
        let hr = (0...110).map { t -> (ts: Int, bpm: Double) in
            (t, t < 40 ? 150 + Double(t) / 4 : t < 60 ? 160 - Double(t - 40) : 150)
        }
        XCTAssertEqual(WorkoutSections.restDrops(secs, hr: hr), [17]) // 160 at the start, 143 over 55-59 s
    }

    func testNoReadingsMeansNoDrop() {
        let rest = WorkoutSections.Section(start: 40, end: 70, label: .rest, move: nil, estimated: false)
        XCTAssertEqual(WorkoutSections.restDrops([rest], hr: [(ts: 40, bpm: 160)]), [])
    }
}

final class WorkoutTimerPresetTests: XCTestCase {
    func testSaveReplacesByNameNewestFirstAndDeletes() {
        let d = UserDefaults(suiteName: "presets.\(UUID().uuidString)")!
        var a = WorkoutTimerConfig(); a.emomTotalSec = 420
        var b = WorkoutTimerConfig(); b.mode = .intervals
        WorkoutTimerPresets.save("Session A", a, d)
        WorkoutTimerPresets.save("Push", b, d)
        WorkoutTimerPresets.save(" session A ", b, d)
        WorkoutTimerPresets.save("   ", a, d)
        XCTAssertEqual(WorkoutTimerPresets.all(d).map(\.name), ["session A", "Push"])
        WorkoutTimerPresets.delete("Push", d)
        XCTAssertEqual(WorkoutTimerPresets.all(d).map(\.name), ["session A"])
    }
}

final class RunSplitDetailTests: XCTestCase {
    /// A straight line north, 1 point a second at `mps`, climbing `climbPerSec` metres a second.
    private func line(seconds: Int, mps: Double, climbPerSec: Double = 0) -> [WorkoutRoutePoint] {
        let degPerM = 1 / 111_195.0
        return (0...seconds).map { t in
            WorkoutRoutePoint(lat: Double(t) * mps * degPerM, lon: 0, accuracyM: 5,
                              tMs: Int64(1_000_000 + t) * 1000, altM: 10 + Double(t) * climbPerSec)
        }
    }

    func testSplitsCarryTheirWallClockSpanAndClimb() {
        let s = RouteSplits.compute(line(seconds: 800, mps: 2.5, climbPerSec: 0.05))
        XCTAssertEqual(s.count, 2)
        XCTAssertEqual(Double(s[0].endMs - s[0].startMs) / 1000, 400, accuracy: 1)
        XCTAssertEqual(s[1].startMs, s[0].endMs)
        XCTAssertEqual(s[0].climbM!, 20, accuracy: 0.5)
        XCTAssertEqual(s[0].descentM!, 0, accuracy: 0.01)
    }

    func testHeartRateAndCadencePerSplit() {
        let s = RouteSplits.compute(line(seconds: 800, mps: 2.5))
        let hr = (1_000_000..<1_000_800).map { (ts: $0, bpm: $0 < 1_000_400 ? 150.0 : 170.0) }
        // One watch step sample per minute at 170 steps a minute.
        let steps = stride(from: 1_000_000, to: 1_000_800, by: 60).map { (start: $0, end: $0 + 60, count: 170.0) }
        let d = RouteSplits.details(s, hr: hr, steps: steps)
        XCTAssertEqual(d.map(\.avgHr), [150, 170])
        XCTAssertEqual(d.map(\.cadence), [170, 170])
    }

    func testDecouplingIsTheHeartRateRiseForTheSamePace() {
        let s = RouteSplits.compute(line(seconds: 1600, mps: 2.5))
        let hr = (1_000_000..<1_001_600).map { (ts: $0, bpm: $0 < 1_000_800 ? 150.0 : 165.0) }
        let d = RouteSplits.details(s, hr: hr, steps: [])
        XCTAssertEqual(RouteSplits.decouplingPct(d)!, 10, accuracy: 0.5)
        XCTAssertNil(RouteSplits.decouplingPct(Array(d.prefix(3))))
    }

    func testStepsInABinAreProRata() {
        let samples = [(start: 0, end: 60, count: 120.0), (start: 60, end: 120, count: 60.0)]
        XCTAssertEqual(WorkoutSections.steps(in: samples, from: 30, to: 90), 90, accuracy: 0.001)
    }
}

final class WorkoutAutoTagTests: XCTestCase {
    func testTimerNamesTagTheirSectionsOnceAndAClearStaysCleared() {
        let d = UserDefaults(suiteName: "autotag.\(UUID().uuidString)")!
        let secs: [WorkoutSections.Section] = [
            .init(start: 0, end: 60, label: .named("Bench press"), move: .still, estimated: false),
            .init(start: 60, end: 120, label: .rest, move: nil, estimated: false),
            .init(start: 120, end: 180, label: .named("Ski"), move: .still, estimated: false),
        ]
        let e = WorkoutTagStore.autofill(WorkoutTagEntry(startTs: 5), sections: secs, sport: "HIIT", d)
        XCTAssertEqual(e.sections.map(\.tag), [.chest, .skiErg])
        XCTAssertEqual(e.tags, [.chest, .triceps, .skiErg])
        WorkoutTagStore.save(WorkoutTagEntry(startTs: 5), sport: "HIIT", d)
        XCTAssertEqual(WorkoutTagStore.autofill(WorkoutTagEntry(startTs: 5), sections: secs, sport: "HIIT", d),
                       WorkoutTagEntry(startTs: 5))
    }

    func testTheSportAndThatSportsHabitLead() {
        let run = WorkoutTagSuggest.forWorkout(family: .run, timerNames: [], sectionTags: [], sectionMoves: [],
                                               history: [], now: 0)
        XCTAssertEqual(run.first, .run)
        let hiit = WorkoutTagSuggest.forWorkout(family: .intervals, timerNames: [], sectionTags: [],
                                                sectionMoves: [], history: [], now: 0,
                                                sameSport: [[.bike, .burpees], [.bike]])
        XCTAssertEqual(hiit.prefix(2), [.bike, .burpees])
    }

    func testAHardSectionOnTheSpotReadsAsAMachine() {
        let s = WorkoutTagSuggest.forSection(move: .still, name: nil, isHyrox: false, isRest: false,
                                             taggedInWorkout: [], history: [], intensity: 0.88)
        XCTAssertEqual(s.first, .bike)
    }
}

final class HeartRateEffortTests: XCTestCase {
    /// Sets: 40 s of work climbing to 160, 80 s of rest falling to 120, five times; a beat of noise.
    func testCountsSetsAndTheRecoveryAfterEach() {
        var hr: [(ts: Int, bpm: Double)] = []
        for set in 0..<5 {
            let t0 = set * 120
            for t in 0..<120 {
                let bpm = t < 40 ? 120 + Double(t) : 160 - Double(t - 40) / 2
                hr.append((t0 + t, bpm + (t % 2 == 0 ? 1 : -1)))
            }
        }
        let e = WorkoutSections.efforts(hr)!
        XCTAssertEqual(e.count, 5)
        XCTAssertEqual(e.medianSpacing!, 120, accuracy: 10)
        XCTAssertEqual(e.drops.count, 5)
        XCTAssertTrue(e.drops.allSatisfy { (30...42).contains($0) }, "\(e.drops)")
    }

    func testASteadySessionHasNoEfforts() {
        let hr = (0..<1800).map { (ts: $0, bpm: 150 + Double($0 % 7) - 3) }
        XCTAssertNil(WorkoutSections.efforts(hr))
    }
}
