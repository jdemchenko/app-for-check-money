import Foundation

/// Thin wrapper over String Catalog / Localizable.strings.
enum L10n {
    static func string(_ key: String) -> String {
        String(localized: String.LocalizationValue(key))
    }

    static var isRussian: Bool {
        let code = Locale.current.language.languageCode?.identifier ?? "en"
        return code.hasPrefix("ru")
    }

    /// Russian one / few / many picker (1 / 2–4 / 5+ with teens).
    static func russianPlural(_ count: Int, one: String, few: String, many: String) -> String {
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

    /// «N запись / записи / записей» or «N entry / entries».
    static func batchEntryCount(_ count: Int) -> String {
        if isRussian {
            return russianPlural(count, one: "запись", few: "записи", many: "записей")
        }
        let word = abs(count) == 1 ? "entry" : "entries"
        return "\(count) \(word)"
    }

    static func goalsCount(_ count: Int) -> String {
        if isRussian {
            return russianPlural(count, one: "цель", few: "цели", many: "целей")
        }
        return String(format: string("goals.countFormat"), count)
    }

    static func openDebtsCount(_ count: Int) -> String {
        if isRussian {
            return russianPlural(count, one: "открытый", few: "открытых", many: "открытых")
        }
        return String(format: string("debt.openFormat"), count)
    }

    static func activeAccountsCount(_ count: Int) -> String {
        if isRussian {
            return russianPlural(count, one: "активный", few: "активных", many: "активных")
        }
        return String(format: string("accounts.countFormat"), count)
    }

    /// Category delete: «1 операция перейдёт…» / «2 операции перейдут…».
    static func deleteReassignCount(_ count: Int) -> String {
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
                    verb = "перейдёт"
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
    /// Formats a **native** amount in the given currency (row display).
    static func currency(_ value: Double, code: AppCurrency) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = value.truncatingRemainder(dividingBy: 1) == 0 ? 0 : 2
        formatter.maximumFractionDigits = 2
        formatter.locale = Locale.current
        let number = formatter.string(from: NSNumber(value: value)) ?? "\(value)"
        switch code {
        case .byn: return "\(number) Br"
        case .rub: return "\(number) ₽"
        case .usd: return "$\(number)"
        case .eur: return "\(number) €"
        case .gbp: return "£\(number)"
        }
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
        if Calendar.current.isDateInToday(date) {
            return L10n.string("date.today")
        }
        if Calendar.current.isDateInYesterday(date) {
            return L10n.string("date.yesterday")
        }
        return date.formatted(date: .abbreviated, time: .omitted)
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
            guard let start = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)) else {
                return calendar.isDate(date, equalTo: now, toGranularity: .weekOfYear)
            }
            return date >= start && date <= now.addingTimeInterval(86400)
        case .month:
            let comps = calendar.dateComponents([.year, .month], from: now)
            guard let start = calendar.date(from: comps) else { return false }
            return date >= start && date <= now.addingTimeInterval(86400)
        }
    }

    /// Prior window of the same length (for quiet “vs last …” comparisons). Nil for `.all`.
    func previousRange(now: Date = .now, calendar: Calendar = .current) -> (start: Date, end: Date)? {
        switch self {
        case .all:
            return nil
        case .week:
            guard let thisStart = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)),
                  let prevStart = calendar.date(byAdding: .weekOfYear, value: -1, to: thisStart)
            else { return nil }
            return (prevStart, thisStart)
        case .month:
            let comps = calendar.dateComponents([.year, .month], from: now)
            guard let thisStart = calendar.date(from: comps),
                  let prevStart = calendar.date(byAdding: .month, value: -1, to: thisStart)
            else { return nil }
            return (prevStart, thisStart)
        }
    }
}
