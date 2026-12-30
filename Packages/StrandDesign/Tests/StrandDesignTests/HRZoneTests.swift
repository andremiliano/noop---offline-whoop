import XCTest
@testable import StrandDesign

final class HRZoneTests: XCTestCase {
    func testBands() {
        XCTAssertEqual(HRZone.zone(bpm: 113, hrMax: 190), 1)   // 59%
        XCTAssertEqual(HRZone.zone(bpm: 114, hrMax: 190), 2)   // 60%
        XCTAssertEqual(HRZone.zone(bpm: 152, hrMax: 190), 4)   // 80%
        XCTAssertEqual(HRZone.zone(bpm: 250, hrMax: 190), 5)
        XCTAssertNil(HRZone.zone(bpm: nil, hrMax: 190))
        XCTAssertNil(HRZone.zone(bpm: 120, hrMax: 0))
    }
}
