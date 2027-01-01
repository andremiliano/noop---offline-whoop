import XCTest
@testable import Strand

/// Pins the Settings "Advanced" disclosure defaults (S3). The fact that must never regress is the
/// DEFAULT: a fresh install lands COLLAPSED, so a first-run user sees the everyday handful of sections
/// instead of the full wall of cards. Also guards the @AppStorage key stays in lockstep with the Android
/// `SettingsDisclosurePrefs.KEY` suffix so a backup/restore round-trip carries the choice across platforms.
final class SettingsDisclosureDefaultsTests: XCTestCase {

    func testFreshInstallDefaultsCollapsed() {
        XCTAssertFalse(SettingsDisclosureDefaults.advancedOpenDefault,
                       "The Advanced disclosure must default collapsed so first-run isn't a wall of cards.")
    }

    func testKeyMatchesAndroidSuffix() {
        // iOS @AppStorage("settingsAdvancedOpen"); Android persists "noop.settingsAdvancedOpen".
        XCTAssertEqual(SettingsDisclosureDefaults.advancedOpenKey, "settingsAdvancedOpen")
    }

    func testDefaultRoundTripsThroughUserDefaults() {
        // Registering the default value reads back as collapsed when nothing has been written.
        let defaults = UserDefaults(suiteName: "SettingsDisclosureDefaultsTests")!
        defaults.removePersistentDomain(forName: "SettingsDisclosureDefaultsTests")
        defaults.register(defaults: [SettingsDisclosureDefaults.advancedOpenKey: SettingsDisclosureDefaults.advancedOpenDefault])
        XCTAssertFalse(defaults.bool(forKey: SettingsDisclosureDefaults.advancedOpenKey))

        // A user opening it persists true and reads back true.
        defaults.set(true, forKey: SettingsDisclosureDefaults.advancedOpenKey)
        XCTAssertTrue(defaults.bool(forKey: SettingsDisclosureDefaults.advancedOpenKey))
        defaults.removePersistentDomain(forName: "SettingsDisclosureDefaultsTests")
    }

    /// Every Settings page is reachable from the index, once.
    func testIndexListsEveryPageOnce() {
        let listed = SettingsPage.groups.flatMap { $0 }
        XCTAssertEqual(listed.count, SettingsPage.allCases.count)
        XCTAssertEqual(Set(listed), Set(SettingsPage.allCases))
    }

    /// The strap setup guide opens the page that holds each Settings control it names.
    func testSetupGuideKeysOpenTheirPage() {
        XCTAssertEqual(SettingsPage.holding(key: PuffinExperiment.keepRealtimeForDataKey), .scores)
        XCTAssertEqual(SettingsPage.holding(key: PuffinExperiment.banisterEffortKey), .language)
        XCTAssertEqual(SettingsPage.holding(key: UnitPrefs.effortScaleKey), .language)
        XCTAssertEqual(SettingsPage.holding(key: PuffinExperiment.autoDetectWorkoutsKey), .features)
        XCTAssertEqual(SettingsPage.holding(key: HydrationStore.enabledKey), .features)
        XCTAssertNil(SettingsPage.holding(key: "unknown"))
    }

    func testSearchFindsEveryPageAndMatchesWordsInAnyOrder() {
        for page in SettingsPage.allCases {
            XCTAssertTrue(SettingsSearch.matches(page.name).contains { $0.place == .page(page) }, page.name)
        }
        let hits = [SettingsSearch.Hit(name: "Max heart rate", place: .page(.profile)),
                    SettingsSearch.Hit(name: "Heart colours", place: .page(.appearance)),
                    SettingsSearch.Hit(name: "Síri", place: .alarms)]
        XCTAssertEqual(SettingsSearch.matches("heart", in: hits).map(\.name), ["Heart colours", "Max heart rate"])
        XCTAssertEqual(SettingsSearch.matches("rate max", in: hits).map(\.name), ["Max heart rate"])
        XCTAssertEqual(SettingsSearch.matches("siri", in: hits).count, 1)
        XCTAssertTrue(SettingsSearch.matches("  ", in: hits).isEmpty)
        XCTAssertEqual(Set(SettingsSearch.all).count, SettingsSearch.all.count, "the same row listed twice")
    }
}
