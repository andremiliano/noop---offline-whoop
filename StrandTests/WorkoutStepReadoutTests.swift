import XCTest
@testable import Strand

final class WorkoutStepReadoutTests: XCTestCase {
    private func read(_ strap: Int?, _ phone: Int?, minutes: Double = 30) -> WorkoutStepReadout? {
        .resolve(strap: strap, phone: phone, seconds: minutes * 60)
    }

    func testTheHigherCountWinsAndNamesItsSource() {
        // A hand on the rail, the phone in a pocket.
        XCTAssertEqual(read(600, 3_200), .init(count: 3_200, fromStrap: false, tooLow: false))
        // The phone left on the treadmill.
        XCTAssertEqual(read(3_300, 40), .init(count: 3_300, fromStrap: true, tooLow: false))
        XCTAssertEqual(read(3_000, 3_000)?.fromStrap, true)
    }

    func testOneSourceAloneIsUsedAndNoneIsNotZero() {
        XCTAssertEqual(read(nil, 3_000), .init(count: 3_000, fromStrap: false, tooLow: false))
        XCTAssertEqual(read(3_000, nil), .init(count: 3_000, fromStrap: true, tooLow: false))
        XCTAssertNil(read(nil, nil))
        XCTAssertNil(read(0, 0))
    }

    func testACountNoWalkCanProduceIsFlagged() {
        for perMinute in [5, 20, 35, 49] { XCTAssertEqual(read(perMinute * 30, 0)?.tooLow, true, "\(perMinute)") }
        for perMinute in [50, 80, 110, 165] { XCTAssertEqual(read(perMinute * 30, 0)?.tooLow, false, "\(perMinute)") }
        // Too short to judge.
        XCTAssertEqual(read(20, nil, minutes: 1)?.tooLow, false)
    }
}
