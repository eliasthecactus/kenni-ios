import Foundation
import Observation

/// Supported app languages. Auto-picked from the device, overridable in onboarding/settings.
enum AppLanguage: String, CaseIterable, Identifiable {
    case english = "en"
    case german = "de"
    case spanish = "es"
    case french = "fr"
    case italian = "it"

    var id: String { rawValue }

    var nativeName: String {
        switch self {
        case .english: "English"
        case .german: "Deutsch"
        case .spanish: "Español"
        case .french: "Français"
        case .italian: "Italiano"
        }
    }

    /// English name — shown as a secondary label so the list is searchable
    /// even when the user can't read the native script.
    var englishName: String {
        switch self {
        case .english: "English"
        case .german: "German"
        case .spanish: "Spanish"
        case .french: "French"
        case .italian: "Italian"
        }
    }

    var flag: String {
        switch self {
        case .english: "🇬🇧"
        case .german: "🇩🇪"
        case .spanish: "🇪🇸"
        case .french: "🇫🇷"
        case .italian: "🇮🇹"
        }
    }

    static var deviceDefault: AppLanguage {
        for preferred in Locale.preferredLanguages {
            let code = String(preferred.prefix(2)).lowercased()
            if let match = AppLanguage(rawValue: code) { return match }
        }
        return .english
    }
}

@Observable
final class LanguageStore {
    static let shared = LanguageStore()
    private static let defaultsKey = "kenni.language"

    var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Self.defaultsKey)
            // Also steer the system per-app language (permission dialogs, plurals)
            // from the next launch on.
            UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages")
        }
    }

    private init() {
        if let saved = UserDefaults.standard.string(forKey: Self.defaultsKey),
           let lang = AppLanguage(rawValue: saved) {
            language = lang
        } else {
            language = .deviceDefault
        }
    }

    /// For dates, lists and "4 seconds ago".
    var locale: Locale {
        let region = Locale.current.region?.identifier
        return Locale(identifier: region.map { "\(language.rawValue)_\($0)" } ?? language.rawValue)
    }

    /// English source strings double as keys; missing translations fall back to English.
    func localized(_ key: String) -> String {
        guard let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj"),
              let bundle = Bundle(path: path) else {
            return NSLocalizedString(key, comment: "")
        }
        let text = bundle.localizedString(forKey: key, value: key, table: nil)
        // The catalog uses plain apostrophes, which are easier to type and search.
        return language == .german ? text : text.replacingOccurrences(of: "'", with: "\u{2019}")
    }
}

/// Dates and times the way people write them. German follows Swiss usage:
/// 05.11.2026 and 13.30 Uhr.
enum DateText {
    static func day(_ date: Date) -> String {
        let store = LanguageStore.shared
        return store.language == .german
            ? date.formatted(swiss("\(day: .twoDigits).\(month: .twoDigits).\(year: .defaultDigits)"))
            : date.formatted(.dateTime.day().month(.wide).year().locale(store.locale))
    }

    /// Without the year, for lists.
    static func shortDay(_ date: Date) -> String {
        let store = LanguageStore.shared
        return store.language == .german
            ? date.formatted(swiss("\(day: .twoDigits).\(month: .twoDigits)."))
            : date.formatted(.dateTime.day().month(.abbreviated).locale(store.locale))
    }

    static func time(_ date: Date) -> String {
        let store = LanguageStore.shared
        return store.language == .german
            ? date.formatted(swiss("\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits)")) + " Uhr"
            : date.formatted(.dateTime.hour().minute().locale(store.locale))
    }

    private static func swiss(_ format: Date.FormatString) -> Date.VerbatimFormatStyle {
        .init(format: format, timeZone: .current, calendar: Calendar(identifier: .gregorian))
    }
}

/// Shorthand used throughout the UI. Reading it inside a view body makes SwiftUI
/// re-render when the language changes.
func L(_ key: String) -> String {
    LanguageStore.shared.localized(key)
}

func L(_ key: String, _ args: CVarArg...) -> String {
    let store = LanguageStore.shared
    let format = store.localized(key)
    return String(format: store.language == .french ? French.elided(format, args) : format, arguments: args)
}

nonisolated enum French {
    /// "de" and "que" lose their e before a name that starts with a vowel: d'Elias, qu'Elias.
    static func elided(_ format: String, _ args: [any CVarArg]) -> String {
        var result = ""
        var position = format.startIndex
        for (count, match) in format.matches(of: /%(?:(\d)\$)?[@d]/).enumerated() {
            var before = String(format[position..<match.range.lowerBound])
            let index = match.1.flatMap { Int($0) }.map { $0 - 1 } ?? count
            if args.indices.contains(index), startsWithVowel(args[index]),
               before.firstMatch(of: /\b(?:[Dd]|[Qq]u)e $/) != nil {
                before = before.dropLast(2) + "\u{2019}"
            }
            result += before + match.0
            position = match.range.upperBound
        }
        return result + format[position...]
    }

    private static func startsWithVowel(_ value: any CVarArg) -> Bool {
        guard let first = (value as? String)?.first else { return false }
        let plain = String(first).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        return ["a", "e", "i", "o", "u"].contains(plain)
    }
}
