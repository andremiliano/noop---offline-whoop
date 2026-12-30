import XCTest
@testable import Strand

final class SportNameTests: XCTestCase {

    func testKnownSportIsTranslatedAndAnythingElseIsLeftAlone() {
        let pt = ["running": "Corrida"]
        let translate: (String) -> String = { pt[$0] ?? $0 }
        XCTAssertEqual(WorkoutSource.localizedSport("Running", translate: translate), "Corrida")
        XCTAssertEqual(WorkoutSource.localizedSport("Sunday 5k", translate: translate), "Sunday 5k")
    }

    /// Two sports sharing one word would make a pick save the wrong one.
    func testEverySportHasItsOwnNameInEveryLanguage() throws {
        for lang in ["de", "es", "fr", "it", "pl", "pt-PT", "ru", "zh-Hans", "zh-Hant"] {
            let path = try XCTUnwrap(Bundle.main.path(forResource: "Sports", ofType: "strings", inDirectory: nil,
                                                      forLocalization: lang), lang)
            let words = try XCTUnwrap(NSDictionary(contentsOfFile: path) as? [String: String])
            var seen: [String: String] = [:]
            for sport in WorkoutCatalog.all {
                let word = try XCTUnwrap(words[sport.name.lowercased()], "\(lang): \(sport.name)")
                XCTAssertNil(seen.updateValue(sport.name, forKey: word.lowercased()), "\(lang): \(word)")
            }
        }
    }

    func testEnglishAndFreeTextAreSavedAsTyped() {
        XCTAssertEqual(WorkoutSource.storedSport("Running"), "Running")
        XCTAssertEqual(WorkoutSource.storedSport("Sunday 5k"), "Sunday 5k")
        XCTAssertEqual(WorkoutSource.editableSport("TraditionalStrengthTraining"), "Traditional Strength Training")
    }
}

final class JournalWordingTests: XCTestCase {
    func testEveryStarterQuestionIsTranslatedAndOtherTextIsNot() throws {
        for lang in ["de", "es", "fr", "it", "pl", "pt-PT", "ru", "zh-Hans", "zh-Hant"] {
            let path = try XCTUnwrap(Bundle.main.path(forResource: "Journal", ofType: "strings", inDirectory: nil,
                                                      forLocalization: lang), lang)
            let words = try XCTUnwrap(NSDictionary(contentsOfFile: path) as? [String: String])
            for q in JournalCatalogStore.starterQuestions { XCTAssertNotNil(words[q], "\(lang): \(q)") }
        }
        XCTAssertEqual(JournalCatalogStore.shown("Did I nap?"), "Did I nap?")
    }
}
