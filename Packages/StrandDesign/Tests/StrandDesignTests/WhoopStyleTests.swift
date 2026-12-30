import XCTest
import SwiftUI
@testable import StrandDesign

/// The WHOOP-like style changes only how things look, and only while it is chosen.
final class WhoopStyleTests: XCTestCase {
    override func tearDown() {
        StrandPalette.chartStyle = .titanium
        super.tearDown()
    }

    func testRecoveryIsThreeStepsNotABlend() {
        StrandPalette.chartStyle = .whoop
        let stops = StrandPalette.recoveryStops
        XCTAssertEqual(stops.map(\.location), [0.00, 0.33, 0.34, 0.66, 0.67, 1.00])
        // Each band holds one colour from its start to its end.
        XCTAssertEqual(stops[0].color, stops[1].color)
        XCTAssertEqual(stops[2].color, stops[3].color)
        XCTAssertEqual(stops[4].color, stops[5].color)
    }

    func testShapesTightenOnlyInTheWhoopStyle() {
        StrandPalette.chartStyle = .titanium
        XCTAssertEqual(NoopMetrics.cardRadius, 22)
        XCTAssertEqual(NoopVisualStyle.compactRadius, 16)
        StrandPalette.chartStyle = .whoop
        XCTAssertEqual(NoopMetrics.cardRadius, 14)
        XCTAssertEqual(NoopVisualStyle.compactRadius, 12)
    }

    func testTheOtherStylesAreUntouched() {
        StrandPalette.chartStyle = .titanium
        let titanium = StrandPalette.recoveryStops.map(\.location)
        StrandPalette.chartStyle = .classic
        let classic = StrandPalette.recoveryStops.map(\.location)
        XCTAssertEqual(titanium, [0.00, 0.30, 0.55, 0.78, 1.00])
        XCTAssertEqual(classic.count, 5)
        XCTAssertFalse(StrandPalette.isWhoop)
    }

    func testTheStyleRoundTripsThroughItsStoredValue() {
        XCTAssertEqual(ChartStyle.resolve("whoop"), .whoop)
        XCTAssertEqual(ChartStyle.resolve("nonsense"), .titanium)
    }

    /// The one-tap preset sets the WHOOP chart style, the WHOOP-blue accent, a plain canvas, solid cards and Dark,
    /// and the live combination reads back as that preset.
    func testWhoopPresetIsOneTap() throws {
        let r = try XCTUnwrap(ThemePreset.whoop.recipe)
        XCTAssertEqual(r.chart, .whoop)
        XCTAssertEqual(r.accent, .whoopBlue)
        XCTAssertFalse(r.backdrop)
        XCTAssertEqual(r.cardOpacity, 100)
        XCTAssertTrue(ThemePreset.whoop.forcesDark)
        XCTAssertFalse(ThemePreset.mint.forcesDark)
        XCTAssertEqual(ThemePreset.matching(accent: .whoopBlue, chart: .whoop, backdrop: false, cardOpacity: 100), .whoop)
        XCTAssertTrue(ThemePreset.selectable.contains(.whoop))
    }
}
