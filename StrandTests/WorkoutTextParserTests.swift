import XCTest
@testable import Strand

final class WorkoutTextParserTests: XCTestCase {
    /// Exactly what Vision's text recognition reads off a screenshot of an invented "session A" in a coach's app (the
    /// backtick in "EMOM 10`" came back as "*", the status bar and the app's chrome came along too).
    private let sessionAScreenshot = """
    65
    09:41 ฿
    !!!!
    coach.example.com
    =
    Treinos
    Meus Treinos
    session A (G • 2/5)
    1 exercícios
    EMOM 10*
    Ultima vez: peso corporal x 1 reps
    Odd: 250/200m Ski
    Even: 8 a 12m burpee broad jump
    Rest 2'
    EMOM 10'
    Odd:250/200m Row
    Even: 12 a 16 Wall Balls (8/5Kg)
    Rest 2'
    EMOM 10'
    Odd: 350/280m Air Bike
    Even: 30 a 40m Farmer Carry (DB 20/12,5kg)
    *tem de sobrar 10-15 segundos para trocar de
    exercício
    MATCHEDEXERCISEDEMOS
    • Farmer carry
    • Burpee broad jump
    • wall balls
    """

    func testReadsSessionAFromItsScreenshot() throws {
        let c = try XCTUnwrap(WorkoutTextParser.parse(sessionAScreenshot))
        XCTAssertEqual(c.mode, .emom)
        XCTAssertEqual(c.emomEverySec, 60)
        XCTAssertEqual(c.emomTotalSec, 600)
        XCTAssertEqual(c.blocks, 3)
        XCTAssertEqual(c.blockRestSec, 120)
        XCTAssertEqual(c.warningSec, 10)                  // "10-15 segundos para trocar"
        XCTAssertEqual(c.names, [
            ["250/200m Ski", "8 a 12m burpee broad jump"],
            ["250/200m Row", "12 a 16 Wall Balls (8/5Kg)"],
            ["350/280m Air Bike", "30 a 40m Farmer Carry (DB 20/12,5kg)"],
        ])
        // And the timer it makes is the session: 34 minutes, a switch every minute.
        XCTAssertEqual(WorkoutTimerPlan.totalSeconds(c), 2_040)
        XCTAssertEqual(WorkoutTimerPlan.segments(c).filter { $0.kind == .work }[11].name,
                       "12 a 16 Wall Balls (8/5Kg)")
    }

    func testOtherNotations() throws {
        let e2 = try XCTUnwrap(WorkoutTextParser.parse("E2MOM 12\nMin 1: 15 cal row\nMin 2: 10 thrusters"))
        XCTAssertEqual(e2.emomEverySec, 120)
        XCTAssertEqual(e2.emomTotalSec, 720)
        XCTAssertEqual(e2.names, [["15 cal row", "10 thrusters"]])

        let every = try XCTUnwrap(WorkoutTextParser.parse("Every 90s for 12 min\n5 pull ups"))
        XCTAssertEqual(every.emomEverySec, 90)
        XCTAssertEqual(every.emomTotalSec, 720)

        let amrap = try XCTUnwrap(WorkoutTextParser.parse("AMRAP 15'\n10 burpees\n20 KB swings"))
        XCTAssertEqual(amrap.mode, .countdown)
        XCTAssertEqual(amrap.countdownSec, 900)

        let tabata = try XCTUnwrap(WorkoutTextParser.parse("Tabata air squats"))
        XCTAssertEqual(tabata.mode, .intervals)
        XCTAssertEqual([tabata.workSec, tabata.restSec, tabata.rounds], [20, 10, 8])

        let rounds = try XCTUnwrap(WorkoutTextParser.parse("10 rounds\n40s on / 20s off"))
        XCTAssertEqual([rounds.workSec, rounds.restSec, rounds.rounds], [40, 20, 10])
    }

    func testNothingTimedIsNil() {
        XCTAssertNil(WorkoutTextParser.parse("Back squat 5x5 @ 80%\nBench press 3x8"))
        XCTAssertNil(WorkoutTextParser.parse(""))
    }
}
