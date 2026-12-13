import Foundation
import SwiftUI

/// App UI language. Voice input detects the spoken language separately (see `SpeechLanguagePicker`).
enum AppLanguage: String, CaseIterable, Identifiable, Hashable {
    case system
    case ru
    case be
    case en

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .system: return "language.system"
        case .ru: return "language.ru"
        case .be: return "language.be"
        case .en: return "language.en"
        }
    }

    /// Language names are always autonyms (not translated with the UI language).
    /// "System" still follows the active UI language via `L10n`.
    var menuTitle: String {
        switch self {
        case .system: return L10n.string("language.system")
        case .ru: return "Русский"
        case .be: return "Беларуская"
        case .en: return "English"
        }
    }

    /// Bundle / Locale code used for UI strings (`nil` = follow system).
    var localizationCode: String? {
        switch self {
        case .system: return nil
        case .ru: return "ru"
        case .be: return "be"
        case .en: return "en"
        }
    }

    var locale: Locale {
        if let code = localizationCode {
            return Locale(identifier: code)
        }
        return .autoupdatingCurrent
    }

    static func parse(_ raw: String?) -> AppLanguage {
        guard let raw, let value = AppLanguage(rawValue: raw) else { return .system }
        return value
    }
}

/// Thin wrapper over Localizable.strings (en / ru / be). Respects Profile language switch.
/// Single source of truth for in-app locale + bundle — use `string` / `text` / `uiLocale`
/// instead of `String(localized:)`, bare `Text("key")`, or `Locale.current`.
enum L10n {
    static let languageDefaultsKey = "settings.language"

    static var preferredLanguage: AppLanguage {
        AppLanguage.parse(UserDefaults.standard.string(forKey: languageDefaultsKey))
    }

    /// Resolved BCP-47 language code for UI (`ru` / `be` / `en` / …).
    static var languageCode: String {
        if let explicit = preferredLanguage.localizationCode {
            return explicit
        }
        return Locale.autoupdatingCurrent.language.languageCode?.identifier ?? "en"
    }

    /// Normalized UI language for seed categories (`ru` / `be` / `en`).
    static func resolvedLanguageCode(fallbackLocale: Locale = .autoupdatingCurrent) -> String {
        if preferredLanguage.localizationCode != nil {
            return SharedCategoryLocalization.normalizeLanguageCode(languageCode)
        }
        let system = fallbackLocale.language.languageCode?.identifier
            ?? languageCode
        return SharedCategoryLocalization.normalizeLanguageCode(system)
    }

    /// Locale for dates, numbers, currency speech — always follows the in-app language.
    static var uiLocale: Locale {
        preferredLanguage.locale
    }

    /// Look up `key` in the bundle for the active in-app language (not the device locale).
    static func string(_ key: String) -> String {
        string(key, languageCode: languageCode)
    }

    /// Look up `key` in an explicit language bundle (`ru` / `be` / `en` / …).
    static func string(_ key: String, languageCode explicit: String) -> String {
        let bundle = localizationBundle(languageCode: explicit)
        let value = bundle.localizedString(forKey: key, value: nil, table: nil)
        // If the key is missing in the chosen bundle, `localizedString` returns the key.
        if value != key { return value }
        if let enPath = Bundle.main.path(forResource: "en", ofType: "lproj"),
           let enBundle = Bundle(path: enPath) {
            return enBundle.localizedString(forKey: key, value: key, table: nil)
        }
        return key
    }

    /// SwiftUI text that must not be re-localized by Menu / Picker / UIKit chrome.
    /// Form menus resolve `LocalizedStringKey` against the **device** locale, which mixes
    /// languages when the in-app language differs from the system language.
    static func text(_ key: String) -> Text {
        Text(verbatim: string(key))
    }

    /// Same as `text`, for already-resolved copy (autonyms, formatted strings).
    static func verbatim(_ value: String) -> Text {
        Text(verbatim: value)
    }

    /// Bundle for the active in-app language (tests / widgets / debug).
    static func localizationBundle() -> Bundle {
        localizationBundle(languageCode: languageCode)
    }

    static func localizationBundle(languageCode explicit: String) -> Bundle {
        let short = String(explicit.prefix(2)).lowercased()
        if let path = Bundle.main.path(forResource: short, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        if let path = Bundle.main.path(forResource: "en", ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        return .main
    }

    /// Russian / Belarusian UI → Slavic plural forms. Voice NLP stays RU-first separately.
    static var isRussian: Bool {
        let code = languageCode
        return code.hasPrefix("ru") || code.hasPrefix("be")
    }

    /// True when the UI language is Belarusian (explicit or system).
    static var isBelarusian: Bool {
        languageCode.hasPrefix("be")
    }

    /// Russian / Belarusian one / few / many picker (1 / 2–4 / 5+ with teens).
    static func slavicPlural(_ count: Int, one: String, few: String, many: String) -> String {
        let n = abs(count)
        let mod100 = n % 100
        let mod10 = n % 10
        let word: String
        if mod100 >= 11 && mod100 <= 14 {
            word = many
        } else {
            switch mod10 {
            case 1: word = one
            case 2, 3, 4: word = few
            default: word = many
            }
        }
        return "\(count) \(word)"
    }

    /// Backward-compatible alias.
    static func russianPlural(_ count: Int, one: String, few: String, many: String) -> String {
        slavicPlural(count, one: one, few: few, many: many)
    }

    /// «N запись / записи / записей» / «N запіс / запісы / запісаў» / «N entry / entries».
    static func batchEntryCount(_ count: Int) -> String {
        if isBelarusian {
            return slavicPlural(count, one: "запіс", few: "запісы", many: "запісаў")
        }
        if isRussian {
            return slavicPlural(count, one: "запись", few: "записи", many: "записей")
        }
        let word = abs(count) == 1 ? "entry" : "entries"
        return "\(count) \(word)"
    }

    static func goalsCount(_ count: Int) -> String {
        if isBelarusian {
            return slavicPlural(count, one: "мэта", few: "мэты", many: "мэт")
        }
        if isRussian {
            return slavicPlural(count, one: "цель", few: "цели", many: "целей")
        }
        return String(format: string("goals.countFormat"), count)
    }

    static func openDebtsCount(_ count: Int) -> String {
        if isBelarusian {
            return slavicPlural(count, one: "адкрыты", few: "адкрытых", many: "адкрытых")
        }
        if isRussian {
            return slavicPlural(count, one: "открытый", few: "открытых", many: "открытых")
        }
        return String(format: string("debt.openFormat"), count)
    }

    static func activeAccountsCount(_ count: Int) -> String {
        if isBelarusian {
            return slavicPlural(count, one: "актыўны", few: "актыўных", many: "актыўных")
        }
        if isRussian {
            return slavicPlural(count, one: "активный", few: "активных", many: "активных")
        }
        return String(format: string("accounts.countFormat"), count)
    }

    /// Category delete: «1 операция перейдет…» / Belarusian / English.
    static func deleteReassignCount(_ count: Int) -> String {
        if isBelarusian {
            let n = abs(count)
            let mod100 = n % 100
            let mod10 = n % 10
            let noun: String
            let verb: String
            if mod100 >= 11 && mod100 <= 14 {
                noun = "аперацый"
                verb = "пяройдуць"
            } else {
                switch mod10 {
                case 1:
                    noun = "аперацыя"
                    verb = "пяройдзе"
                case 2, 3, 4:
                    noun = "аперацыі"
                    verb = "пяройдуць"
                default:
                    noun = "аперацый"
                    verb = "пяройдуць"
                }
            }
            return "\(count) \(noun) \(verb) у «Іншае» (або «Іншы даход»). Базавыя катэгорыі выдаліць нельга."
        }
        if isRussian {
            let n = abs(count)
            let mod100 = n % 100
            let mod10 = n % 10
            let noun: String
            let verb: String
            if mod100 >= 11 && mod100 <= 14 {
                noun = "операций"
                verb = "перейдут"
            } else {
                switch mod10 {
                case 1:
                    noun = "операция"
                    verb = "перейдет"
                case 2, 3, 4:
                    noun = "операции"
                    verb = "перейдут"
                default:
                    noun = "операций"
                    verb = "перейдут"
                }
            }
            return "\(count) \(noun) \(verb) в «Другое» (или «Прочий доход»). Базовые категории удалить нельзя."
        }
        return String(format: string("categories.deleteReassignCount"), count)
    }
}

enum MoneyFormat {
    /// Formats a **native** amount for on-screen UI (BYN uses U+E000 graphic sign).
    /// Always pair with `BynText` — never put this string in a plain `Text` / notification.
    static func currency(_ value: Double, code: AppCurrency) -> String {
        CurrencyAmountFormat.format(value, code: code.code)
    }

    /// CSV / notifications / Siri / accessibility — BYN stays plain `"Br"` (never PUA).
    static func plainCurrency(_ value: Double, code: AppCurrency) -> String {
        CurrencyAmountFormat.plainFormat(value, code: code.code)
    }

    /// VoiceOver: full currency name with the right plural («5 белорусских рублей»), never the PUA sign.
    static func spoken(_ value: Double, code: AppCurrency) -> String {
        value.formatted(.currency(code: code.code).presentation(.fullName).locale(L10n.uiLocale))
    }

    /// Totals / balance in the Settings **display** currency.
    @MainActor
    static func displayCurrency(_ value: Double) -> String {
        currency(value, code: CurrencySettings.shared.displayCurrency)
    }

    @MainActor
    static func signed(_ value: Double, type: TransactionType, code: AppCurrency) -> String {
        let sign = type == .income ? "+" : "−"
        return sign + currency(value, code: code)
    }

    /// Transaction row: always show the tx’s own currency.
    @MainActor
    static func signed(transaction: MoneyTransaction) -> String {
        signed(transaction.amount, type: transaction.type, code: transaction.currency)
    }

    static func dayLabel(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) {
            return L10n.string("date.today")
        }
        if cal.isDateInYesterday(date) {
            return L10n.string("date.yesterday")
        }
        return DateFormatCache.mediumDay(date, locale: L10n.uiLocale)
    }

    /// Absolute calendar day for section headers / rows (never relative).
    static func absoluteDayLabel(_ date: Date) -> String {
        DateFormatCache.mediumDay(date, locale: L10n.uiLocale)
    }
}

/// Cached medium day labels so History headers and rows never drift
/// (`11 дек. 2026 г.` vs `11 дек. 2026г.`).
enum DateFormatCache {
    private static let lock = NSLock()
    private static var localeId = ""
    private static var mediumDayFormatter: DateFormatter?

    static func mediumDay(_ date: Date, locale: Locale) -> String {
        lock.lock()
        defer { lock.unlock() }
        if locale.identifier != localeId || mediumDayFormatter == nil {
            localeId = locale.identifier
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.calendar = Calendar(identifier: .gregorian)
            // Localized template keeps day/month/year order; DateFormatter
            // consistently inserts the Russian year suffix space (`г.`).
            formatter.setLocalizedDateFormatFromTemplate("dMMMyyyy")
            mediumDayFormatter = formatter
        }
        return mediumDayFormatter?.string(from: date) ?? date.formatted(
            .dateTime.year().month().day().locale(locale)
        )
    }
}

/// Period helpers for Stats / Home.
enum StatsPeriod: String, CaseIterable, Identifiable {
    case week
    case month
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .week: return L10n.string("stats.week")
        case .month: return L10n.string("stats.month")
        case .all: return L10n.string("stats.all")
        }
    }

    func contains(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> Bool {
        switch self {
        case .all:
            return true
        case .week:
            guard let start = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)),
                  let endExclusive = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
            else {
                return calendar.isDate(date, equalTo: now, toGranularity: .weekOfYear)
            }
            return date >= start && date < endExclusive
        case .month:
            let comps = calendar.dateComponents([.year, .month], from: now)
            guard let start = calendar.date(from: comps),
                  let endExclusive = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
            else { return false }
            return date >= start && date < endExclusive
        }
    }

    /// Prior window of the **same elapsed length** (MTD/WTD vs prior MTD/WTD). Nil for `.all`.
    func previousRange(now: Date = .now, calendar: Calendar = .current) -> (start: Date, end: Date)? {
        switch self {
        case .all:
            return nil
        case .week:
            guard let thisStart = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)),
                  let prevStart = calendar.date(byAdding: .weekOfYear, value: -1, to: thisStart)
            else { return nil }
            let elapsed = max(0, now.timeIntervalSince(thisStart))
            return (prevStart, prevStart.addingTimeInterval(elapsed))
        case .month:
            let comps = calendar.dateComponents([.year, .month], from: now)
            guard let thisStart = calendar.date(from: comps),
                  let prevStart = calendar.date(byAdding: .month, value: -1, to: thisStart)
            else { return nil }
            let elapsed = max(0, now.timeIntervalSince(thisStart))
            return (prevStart, prevStart.addingTimeInterval(elapsed))
        }
    }
}

