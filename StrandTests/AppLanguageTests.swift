import XCTest
import StrandDesign
@testable import Strand

final class AppLanguageTests: XCTestCase {
    func testUnknownStoredValueFallsBackToSystem() {
        XCTAssertEqual(AppLanguage.resolve("unsupported"), .system)
    }

    func testChineseCatalogTagIsSupported() {
        XCTAssertEqual(AppLanguage.resolve("zh"), .chinese)
        XCTAssertEqual(AppLanguage.chinese.autonym, "简体中文")
        XCTAssertEqual(AppLanguage.resolve("zh-Hant"), .traditionalChinese)
        XCTAssertEqual(AppLanguage.resolve("ru"), .russian)
    }

    func testLocaleKeepsTheScriptAndTakesTheDeviceRegion() {
        func id(_ language: String, _ region: String?) -> String {
            AppLanguage.locale(bundleLanguage: language, region: region).identifier
        }
        XCTAssertEqual(id("zh-Hant", "US"), "zh-Hant_US")
        XCTAssertEqual(id("zh-Hans", "TW"), "zh-Hans_TW")
        XCTAssertEqual(id("pt-PT", "GB"), "pt_GB")
        XCTAssertEqual(id("en", "DE"), "en_DE")
        XCTAssertEqual(id("zh-Hant", nil), "zh-Hant")
    }

    /// Every language the app is translated into can be chosen in the app.
    func testPickerOffersEveryTranslatedLanguage() {
        let offered = Set(AppLanguage.allCases.map { $0 == .chinese ? "zh-Hans" : $0.rawValue })
        let translated = Set(Bundle.main.localizations).subtracting(["Base"])
        XCTAssertEqual(translated.subtracting(offered), [])
    }

    func testItalianCatalogTagIsSupported() {
        XCTAssertEqual(AppLanguage.resolve("it"), .italian)
        XCTAssertEqual(AppLanguage.italian.autonym, "Italiano")
    }

    func testPolishCatalogTagIsSupported() {
        XCTAssertEqual(AppLanguage.resolve("pl"), .polish)
        XCTAssertEqual(AppLanguage.polish.autonym, "Polski")
    }

    func testExplicitLanguageWritesAndSystemRemovesAppleOverride() throws {
        let suiteName = "AppLanguageTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        AppLanguage.apply(AppLanguage.german.rawValue, defaults: defaults)
        XCTAssertEqual(defaults.stringArray(forKey: "AppleLanguages"), ["de"])

        AppLanguage.apply(AppLanguage.system.rawValue, defaults: defaults)
        // Read the suite's OWN persisted domain, not object(forKey:): the latter falls through to
        // NSGlobalDomain, where a CI runner (and most devices) has AppleLanguages set to the system
        // language — so the app-override removal must be checked against this suite alone.
        XCTAssertNil(defaults.persistentDomain(forName: suiteName)?["AppleLanguages"])
    }

    func testCoachReplyLanguage() {
        XCTAssertNil(AICoachEngine.replyLanguageLine(for: "en"))
        XCTAssertTrue(AICoachEngine.replyLanguageLine(for: "pt-PT")?.contains("European Portuguese") == true)
        XCTAssertTrue(AICoachEngine.replyLanguageLine(for: "de")?.contains("German") == true)
    }

    func testStarterSettingsSeedOnlyAFreshInstall() throws {
        let name = "StarterSettingsTests.\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }

        d.set(true, forKey: "noop.onboarded")
        StarterSettings.seedIfFresh(d)
        XCTAssertNil(d.object(forKey: GlanceLayoutPrefs.enabledKey), "an existing install keeps its settings")

        d.removePersistentDomain(forName: name)
        d.set("light", forKey: AppearanceMode.storageKey)
        StarterSettings.seedIfFresh(d)
        XCTAssertTrue(d.bool(forKey: GlanceLayoutPrefs.enabledKey))
        XCTAssertEqual(d.string(forKey: AppearanceMode.storageKey), "light", "a value already chosen is kept")
        XCTAssertFalse(StarterSettings.values.keys.contains { $0.hasPrefix("ai.") || $0.hasPrefix("profile.") })
        XCTAssertNil(StarterSettings.values[RhythmConsent.enabledKey])
    }

    func testCoachIsToldWhenTheNewestDayIsOld() {
        XCTAssertNil(AICoachEngine.staleDataNote(newestDay: "2026-12-22", todayKey: "2026-12-22"))
        XCTAssertNil(AICoachEngine.staleDataNote(newestDay: "2026-12-21", todayKey: "2026-12-22"))
        XCTAssertTrue(AICoachEngine.staleDataNote(newestDay: "2026-12-15", todayKey: "2026-12-22")?.contains("7 days ago") == true)
    }
}
