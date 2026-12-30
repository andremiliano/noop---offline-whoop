import XCTest
@testable import Strand

final class AutoWorkoutMarksTests: XCTestCase {

    /// Marks outlive the month-long entry log, fold in live entries, follow an edited start, and clear on removal.
    func testMarksPersistFollowEditsAndClear() {
        let d = UserDefaults(suiteName: "AutoWorkoutMarksTests")!
        d.removePersistentDomain(forName: "AutoWorkoutMarksTests")
        let e = AutoWorkoutEntry(start: 1_000, end: 2_000, sport: "Walk", alternatives: [], addedAt: 1_000)
        AutoWorkoutLog.save([e], now: 2_000, d)
        XCTAssertEqual(AutoWorkoutLog.marks(d), [1_000], "a live entry is folded into the marks")
        AutoWorkoutLog.save([], now: 2_000, d)                       // the entry log pruned it
        XCTAssertEqual(AutoWorkoutLog.marks(d), [1_000], "the mark outlives the entry")
        AutoWorkoutLog.moveMark(from: 1_000, to: 1_300, d)
        XCTAssertEqual(AutoWorkoutLog.marks(d), [1_300], "an edited start keeps the workout automatic")
        AutoWorkoutLog.moveMark(from: 5_000, to: 6_000, d)
        XCTAssertEqual(AutoWorkoutLog.marks(d), [1_300], "editing a manual workout marks nothing")
        AutoWorkoutLog.setMarked(1_300, false, d)
        XCTAssertTrue(AutoWorkoutLog.marks(d).isEmpty)
    }
}
