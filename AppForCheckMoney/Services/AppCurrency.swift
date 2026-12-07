import Foundation
import SwiftUI

/// Supported currencies. Each transaction stores its own code; Settings only
/// sets **display** currency (totals) and the **default entry** currency for new ops.
enum AppCurrency: String, CaseIterable, Identifiable, Codable {
    case byn
    case rub
    case usd
    case eur
    case gbp

    var id: String { rawValue }

    var code: String {
        switch self {
        case .byn: return "BYN"
        case .rub: return "RUB"
        case .usd: return "USD"
        case .eur: return "EUR"
        case .gbp: return "GBP"
        }
    }

    /// Compact UI symbol (BYN uses the graphic sign at U+E000 — see `BynCurrencySymbol`).
    var displaySymbol: String {
        switch self {
        case .byn: return BynCurrencySymbol.character
        case .rub: return "₽"
        case .usd: return "$"
        case .eur: return "€"
        case .gbp: return "£"
        }
    }

    /// Plain-text symbol for CSV, notifications, Siri, search (never PUA).
    var plainSymbol: String {
        switch self {
        case .byn: return BynCurrencySymbol.plainText
        default: return displaySymbol
        }
    }

    var localizedTitle: String {
        switch self {
        case .byn: return L10n.string("currency.byn")
        case .rub: return L10n.string("currency.rub")
        case .usd: return L10n.string("currency.usd")
        case .eur: return L10n.string("currency.eur")
        case .gbp: return L10n.string("currency.gbp")
        }
    }

    /// Menu / Picker / navigationTitle–safe label (no U+E000 — native controls drop custom fonts).
    var menuSafeTitle: String {
        localizedTitle.replacingOccurrences(of: BynCurrencySymbol.character, with: code)
    }

    /// Collapsed Settings summary: symbol + code, still may contain U+E000 (render with `BynText`).
    var settingsSummary: String {
        "\(displaySymbol) · \(code)"
    }

    static func parse(_ raw: String?) -> AppCurrency {
        guard let raw, let value = AppCurrency(rawValue: raw.lowercased()) else {
            return .byn
        }
        return value
    }
}

/// Conversion for **display totals only**.
/// Stored transaction amounts are never rewritten when the user changes Settings.
///
/// Live rates via `ExchangeRateStore` (НБРБ → currency-api → ExchangeRate-API → cache → static).
enum CurrencyConverter {
    static func convert(_ amount: Double, from: AppCurrency, to: AppCurrency) -> Double {
        guard from != to else { return amount }
        let rates = ExchangeRateStore.currentRates()
        let inByn = amount * (rates[from] ?? ExchangeRateStore.staticBynPerUnit[from] ?? 1)
        let rateTo = rates[to] ?? ExchangeRateStore.staticBynPerUnit[to] ?? 1
        guard rateTo > 0 else { return amount }
        return (inByn / rateTo * 100).rounded() / 100
    }

    /// Short footnote for Settings / Stats (source + last updated; ER-API attribution when used).
    @MainActor
    static var ratesFootnote: String {
        ExchangeRateStore.shared.ratesFootnote
    }
}

@MainActor
final class CurrencySettings: ObservableObject {
    static let shared = CurrencySettings()

    private static let displayKey = "app.currency.display"
    private static let entryKey = "app.currency.entry"
    /// Legacy key from the global-currency era — migrates to both display + entry once.
    private static let legacyKey = "app.currency.code"

    /// Skip Watch push while restoring defaults in `init`.
    private var publishesWatchUpdates = false

    /// Currency used for Home / Stats totals (converts each tx; does not mutate storage).
    @Published var displayCurrency: AppCurrency {
        didSet {
            UserDefaults.standard.set(displayCurrency.rawValue, forKey: Self.displayKey)
            guard publishesWatchUpdates else { return }
            PhoneWatchSync.shared.pushSnapshot()
        }
    }

    /// Default currency stamped onto new manual / voice transactions.
    @Published var entryCurrency: AppCurrency {
        didSet { UserDefaults.standard.set(entryCurrency.rawValue, forKey: Self.entryKey) }
    }

    /// How voice maps bare «руб» / «р» / «рублей» (BYN or RUB). Explicit qualifiers always win.
    @Published var bareRubleCurrency: AppCurrency {
        didSet {
            let normalized: AppCurrency = bareRubleCurrency == .rub ? .rub : .byn
            if bareRubleCurrency != normalized {
                bareRubleCurrency = normalized
                return
            }
            SharedBareRubleCurrency.set(normalized == .rub ? .rub : .byn)
            guard publishesWatchUpdates else { return }
            PhoneWatchSync.shared.pushSnapshot()
        }
    }

    private init() {
        let defaults = UserDefaults.standard
        if let display = defaults.string(forKey: Self.displayKey).flatMap(AppCurrency.init(rawValue:)) {
            displayCurrency = display
        } else if let legacy = defaults.string(forKey: Self.legacyKey).flatMap(AppCurrency.init(rawValue:)) {
            displayCurrency = legacy
        } else {
            displayCurrency = .byn
        }

        if let entry = defaults.string(forKey: Self.entryKey).flatMap(AppCurrency.init(rawValue:)) {
            entryCurrency = entry
        } else if let legacy = defaults.string(forKey: Self.legacyKey).flatMap(AppCurrency.init(rawValue:)) {
            entryCurrency = legacy
        } else {
            entryCurrency = .byn
        }

        switch SharedBareRubleCurrency.current {
        case .rub: bareRubleCurrency = .rub
        case .byn: bareRubleCurrency = .byn
        }
        publishesWatchUpdates = true
    }

    /// Back-compat alias used by older call sites.
    var currency: AppCurrency {
        get { displayCurrency }
        set { displayCurrency = newValue }
    }

    /// Whether the quiet first-run «руб/р» sheet should appear.
    var shouldAskBareRubleMeaning: Bool {
        !SharedBareRubleCurrency.promptDone
            && (displayCurrency == .byn || displayCurrency == .rub)
    }

    /// Non-BYN/RUB display: default bare «руб» to BYN and skip the prompt.
    func applyBareRubleDefaultIfNeeded() {
        guard !SharedBareRubleCurrency.promptDone else { return }
        if displayCurrency == .byn || displayCurrency == .rub {
            bareRubleCurrency = displayCurrency
            return
        }
        bareRubleCurrency = .byn
        SharedBareRubleCurrency.promptDone = true
    }

    func completeBareRublePrompt(selection: AppCurrency) {
        bareRubleCurrency = selection == .rub ? .rub : .byn
        SharedBareRubleCurrency.promptDone = true
    }
}
