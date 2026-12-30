import XCTest
import WhoopProtocol
@testable import Strand

final class StressSleepFilterTests: XCTestCase {

    /// Samples inside a sleep window are dropped ([start, end)); the rest are kept in order.
    func testAwakeDropsSamplesInsideSleepWindows() {
        let hr = stride(from: 0, to: 100, by: 10).map { HRSample(ts: $0, bpm: 60) }
        let kept = StressDayCurve.awake(hr, sleep: [(start: 20, end: 50), (start: 80, end: 85)]) { $0.ts }
        XCTAssertEqual(kept.map(\.ts), [0, 10, 50, 60, 70, 90])
        XCTAssertEqual(StressDayCurve.awake(hr, sleep: []) { $0.ts }.count, hr.count)
    }
}
