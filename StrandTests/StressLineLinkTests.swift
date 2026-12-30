import XCTest
import SwiftUI
import StrandAnalytics
@testable import Strand

@MainActor
final class StressLineLinkTests: XCTestCase {

    private func series(_ levels: [Double?]) -> [StressPoint] {
        levels.enumerated().map { StressPoint(ts: Int64($0.offset * 1800), level: $0.element, moving: $0.element == nil) }
    }

    func testBridgedJoinsAcrossUnscoredHoursAndHoldsTheEnds() {
        let line = StressTrace.bridged(series([nil, 1.0, nil, nil, 2.5, nil]))
        XCTAssertEqual(line.map { $0.level ?? -1 }, [1.0, 1.0, 1.5, 2.0, 2.5, 2.5])
        XCTAssertEqual(line.map(\.moving), [true, false, true, true, false, true])
        XCTAssertEqual(StressTrace.segments(line, width: 100, height: 100).count, 1)
    }

    func testNothingScoredDrawsNoLine() {
        XCTAssertTrue(StressTrace.segments(StressTrace.bridged(series([nil, nil])), width: 100, height: 100).isEmpty)
    }

    func testDraws() throws {
        let levels: [Double?] = [nil, 1.9, 0.9, 1.5, 2.4, nil, nil, 1.9, 1.6, 2.1, 2.4, nil]
        let hours = levels.enumerated().map { i, level in
            DaytimeStress.HourPoint(hour: 8 + i / 2, startTs: i * 1800, level: level, meanHR: 70, rmssd: nil,
                                    maskedForActivity: level == nil)
        }
        let r = ImageRenderer(content: DaytimeLoadLine(hours: hours).frame(width: 380).padding().background(Color.black))
        r.scale = 2
        let image = try XCTUnwrap(r.cgImage)
        if let dir = ProcessInfo.processInfo.environment["NOOP_SHOT_DIR"] {
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent("stressline.png"))
        }
    }
}
