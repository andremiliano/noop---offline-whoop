import XCTest
@testable import Strand

final class RenameTests: XCTestCase {
    private func defaults(_ name: String = #function) -> UserDefaults {
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    func testExistingInstallIsToldOnce() {
        let d = defaults()
        d.set(true, forKey: "noop.onboarded")
        RenameNotice.prepare(d)
        XCTAssertTrue(d.bool(forKey: RenameNotice.pendingKey))
        d.set(false, forKey: RenameNotice.pendingKey)   // read
        RenameNotice.prepare(d)
        XCTAssertFalse(d.bool(forKey: RenameNotice.pendingKey))
    }

    func testNewInstallIsNeverTold() {
        let d = defaults()
        RenameNotice.prepare(d)
        d.set(true, forKey: "noop.onboarded")
        RenameNotice.prepare(d)
        XCTAssertFalse(d.bool(forKey: RenameNotice.pendingKey))
    }

    /// The old name stays in the English KEYS, so every language must carry its own value: a missing one
    /// would show the key, old name and all.
    func testNoLanguageShowsTheOldName() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for path in ["Strand/Resources", "StrandiOSWidgets", "NOOPWatch", "NOOPWatchComplications"] {
            let data = try Data(contentsOf: root.appendingPathComponent(path + "/Localizable.xcstrings"))
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let strings = try XCTUnwrap(json["strings"] as? [String: [String: Any]])
            let languages = Set(strings.values.flatMap { ($0["localizations"] as? [String: Any] ?? [:]).keys })
            for (key, entry) in strings where key.contains("NOOP") && key != "NOOP is now Yoop" {
                let values = entry["localizations"] as? [String: Any] ?? [:]
                for language in languages {
                    let text = String(describing: values[language] ?? key)
                        .replacingOccurrences(of: "Yoop/NOOP", with: "")
                    XCTAssertFalse(text.contains("NOOP"), "\(path) \(language): \(key)")
                }
            }
        }
    }

    /// Sixteen sentences once carried their Portuguese text in five other languages. A whole sentence that is
    /// word for word the same in Portuguese and in Russian, Chinese, Polish or Italian is one of those.
    func testNoLanguageCarriesThePortugueseSentence() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Strand/Resources/Localizable.xcstrings"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(json["strings"] as? [String: [String: Any]])
        for (key, entry) in strings {
            func text(_ language: String) -> String? {
                let all = entry["localizations"] as? [String: [String: Any]]
                return (all?[language]?["stringUnit"] as? [String: Any])?["value"] as? String
            }
            guard let portuguese = text("pt-PT"), portuguese.split(separator: " ").filter({ $0.filter(\.isLetter).count > 2 }).count >= 4,
                  portuguese != (text("en") ?? key) else { continue }
            for language in ["ru", "zh-Hans", "zh-Hant", "pl", "it"] {
                XCTAssertNotEqual(text(language), portuguese, "\(language): \(key)")
            }
        }
    }
}
