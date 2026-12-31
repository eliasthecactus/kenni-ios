import Foundation
import Testing
@testable import kenni

@MainActor
struct LanguageTests {
    private struct Catalog: Decodable {
        struct Entry: Decodable { let localizations: [String: Localization]? }
        struct Localization: Decodable { let stringUnit: Unit }
        struct Unit: Decodable { let value: String }
        let strings: [String: Entry]
    }

    private let project = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    /// Every text in the code exists in every language, with the same placeholders.
    @Test func everyTextIsTranslated() throws {
        let catalog = try JSONDecoder().decode(Catalog.self, from: Data(
            contentsOf: project.appending(path: "kenni/Resources/Localizable.xcstrings"))).strings
        let files = try #require(FileManager.default.enumerator(
            at: project.appending(path: "kenni"), includingPropertiesForKeys: nil))
        var texts = Set<String>()
        for case let file as URL in files where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            for match in source.matches(of: /\bL\(\s*"((?:[^"\\]|\\.)*)"/) {
                texts.insert(match.1.replacingOccurrences(of: "\\\"", with: "\""))
            }
        }
        #expect(texts.count > 400)
        for text in texts {
            for language in ["de", "fr", "it", "es"] {
                let translation = catalog[text]?.localizations?[language]?.stringUnit.value
                #expect(translation.map(placeholders) == placeholders(text), "\(language): \(text)")
            }
        }
        let unused = catalog.keys.filter { !texts.contains($0) && !$0.hasPrefix("push.") }
        #expect(unused.isEmpty, "Not used any more: \(unused)")
    }

    /// The types in the order the code passes them.
    private func placeholders(_ text: String) -> [String] {
        let found = text.matches(of: /%(?:(\d)\$)?([@d])/)
        guard found.contains(where: { $0.1 != nil }) else { return found.map { String($0.2) } }
        return found.sorted { ($0.1 ?? "") < ($1.1 ?? "") }.map { String($0.2) }
    }

    @Test func germanIsSwiss() throws {
        let catalog = try JSONDecoder().decode(Catalog.self, from: Data(
            contentsOf: project.appending(path: "kenni/Resources/Localizable.xcstrings"))).strings
        for (key, entry) in catalog {
            let german = entry.localizations?["de"]?.stringUnit.value ?? ""
            #expect(german.firstMatch(of: /[ß–—«»„“”]/) == nil, "\(key)")
        }
        let before = LanguageStore.shared.language
        defer { LanguageStore.shared.language = before }
        LanguageStore.shared.language = .german
        let date = try #require(Calendar.current.date(from: DateComponents(
            year: 2026, month: 11, day: 5, hour: 13, minute: 30)))
        #expect(DateText.day(date) == "05.11.2026")
        #expect(DateText.time(date) == "13.30 Uhr")
    }
}
