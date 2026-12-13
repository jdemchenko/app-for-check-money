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
    case pln
    case uah
    case cny
    case `try`
    case kzt

    var id: String { rawValue }

    static func fromStorageRaw(_ raw: String) -> AppCurrency? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }
        return AppCurrency(rawValue: trimmed)
    }

    var code: String {
        switch self {
        case .byn: return "BYN"
        case .rub: return "RUB"
        case .usd: return "USD"
        case .eur: return "EUR"
        case .gbp: return "GBP"
        case .pln: return "PLN"
        case .uah: return "UAH"
        case .cny: return "CNY"
        case .`try`: return "TRY"
        case .kzt: return "KZT"
        }
    }

    /// Compact UI symbol (BYN uses the graphic sign at U+E000 — see `BynCurrencySymbol`).
    var displaySymbol: String { CurrencyAmountFormat.uiSymbol(code: code) }

    /// Plain-text symbol for CSV, notifications, Siri, search (never PUA).
    var plainSymbol: String { CurrencyAmountFormat.plainSymbol(code: code) }

    var localizedTitle: String {
        switch self {
        case .byn: return L10n.string("currency.byn")
        case .rub: return L10n.string("currency.rub")
        case .usd: return L10n.string("currency.usd")
        case .eur: return L10n.string("currency.eur")
        case .gbp: return L10n.string("currency.gbp")
        case .pln: return L10n.string("currency.pln")
        case .uah: return L10n.string("currency.uah")
        case .cny: return L10n.string("currency.cny")
        case .`try`: return L10n.string("currency.try")
        case .kzt: return L10n.string("currency.kzt")
        }
    }

    /// Menu / Picker / navigationTitle–safe label (no U+E000 — native controls drop custom fonts).
    var menuSafeTitle: String {
        CurrencyAmountFormat.plainifying(localizedTitle)
    }

    /// Compact native-control label (`Br · BYN`) — never PUA.
    var pickerLabel: String {
        CurrencyAmountFormat.pickerLabel(code: code)
    }

    /// Collapsed Settings summary: symbol + code, still may contain U+E000 (render with `BynText`).
    var settingsSummary: String {
        "\(displaySymbol) · \(code)"
    }

    static func parse(_ raw: String?) -> AppCurrency {
        guard let raw else { return .byn }
        return fromStorageRaw(raw) ?? .byn
    }
}

/// Conversion for **display totals only**.
/// Stored transaction amounts are never rewritten when the user changes Settings.
///
/// Live rates via `ExchangeRateStore` (НБРБ → currency-api → ExchangeRate-API → cache → static).
enum CurrencyConverter {
    static func convert(_ amount: Double, from: AppCurrency, to: AppCurrency) -> Double {
        guard amount.isFinite else { return 0 }
        guard from != to else { return amount }
        let rates = ExchangeRateStore.currentRates()
        let inByn = amount * (rates[from] ?? ExchangeRateStore.staticBynPerUnit[from] ?? 1)
        let rateTo = rates[to] ?? ExchangeRateStore.staticBynPerUnit[to] ?? 1
        guard rateTo > 0, inByn.isFinite else { return amount }
        let converted = (inByn / rateTo * 100).rounded() / 100
        return converted.isFinite ? converted : amount
    }

    /// Short footnote for Settings / Stats (source + last updated; ER-API attribution when used).
    @MainActor
    static var ratesFootnote: String {
        ExchangeRateStore.shared.ratesFootnote
    }
}

/// UserDefaults keys for currency prefs (outside `@MainActor` type so intents can read them).
private enum CurrencySettingsKeys {
    static let display = "app.currency.display"
    static let entry = "app.currency.entry"
    /// Legacy key from the global-currency era — migrates to both display + entry once.
    static let legacy = "app.currency.code"
}

@MainActor
final class CurrencySettings: ObservableObject {
    static let shared = CurrencySettings()

    private static let displayKey = CurrencySettingsKeys.display
    private static let entryKey = CurrencySettingsKeys.entry
    private static let legacyKey = CurrencySettingsKeys.legacy

    /// Nonisolated UserDefaults read for App Intents / background helpers.
    nonisolated static func readEntryCurrency(
        defaults: UserDefaults = .standard
    ) -> AppCurrency {
        if let entry = defaults.string(forKey: CurrencySettingsKeys.entry) {
            return AppCurrency.parse(entry)
        }
        if let legacy = defaults.string(forKey: CurrencySettingsKeys.legacy) {
            return AppCurrency.parse(legacy)
        }
        return .byn
    }

    /// Nonisolated UserDefaults read for widget / intent snapshot publishers.
    nonisolated static func readDisplayCurrency(
        defaults: UserDefaults = .standard
    ) -> AppCurrency {
        if let display = defaults.string(forKey: CurrencySettingsKeys.display) {
            return AppCurrency.parse(display)
        }
        if let legacy = defaults.string(forKey: CurrencySettingsKeys.legacy) {
            return AppCurrency.parse(legacy)
        }
        return .byn
    }

    /// Skip Watch push while restoring defaults in `init`.
    private var publishesWatchUpdates = false
    /// Skip KVS push while loading from disk / remote mirror.
    private var suppressMirrorPush = true

    /// Currency used for Home / Stats totals (converts each tx; does not mutate storage).
    @Published var displayCurrency: AppCurrency {
        didSet {
            UserDefaults.standard.set(displayCurrency.rawValue, forKey: Self.displayKey)
            if !suppressMirrorPush {
                UbiquitousSettingsMirror.pushUserDefaultsKey(Self.displayKey)
            }
            guard publishesWatchUpdates else { return }
            PhoneWatchSync.shared.pushSnapshot()
        }
    }

    /// Default currency stamped onto new manual / voice transactions.
    @Published var entryCurrency: AppCurrency {
        didSet {
            UserDefaults.standard.set(entryCurrency.rawValue, forKey: Self.entryKey)
            guard !suppressMirrorPush else { return }
            UbiquitousSettingsMirror.pushUserDefaultsKey(Self.entryKey)
        }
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
            if !suppressMirrorPush {
                UbiquitousSettingsMirror.pushUserDefaultsKey(SharedBareRubleCurrency.defaultsKey)
            }
            guard publishesWatchUpdates else { return }
            PhoneWatchSync.shared.pushSnapshot()
        }
    }

    private init() {
        // Assign every stored property before any instance method on self
        // (Swift rejects `applyFromUserDefaults()` until @Published vars are set).
        suppressMirrorPush = true
        let loaded = Self.loadFromUserDefaults()
        displayCurrency = loaded.display
        entryCurrency = loaded.entry
        bareRubleCurrency = loaded.bareRuble
        publishesWatchUpdates = true
        suppressMirrorPush = false

        NotificationCenter.default.addObserver(
            forName: .checkMoneyUbiquitousSettingsDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reloadMirroredFromUserDefaults()
            }
        }
    }

    /// Reload display / entry / bare-ruble after KVS pull.
    func reloadMirroredFromUserDefaults() {
        suppressMirrorPush = true
        let previousWatch = publishesWatchUpdates
        publishesWatchUpdates = false
        applyFromUserDefaults()
        publishesWatchUpdates = previousWatch
        suppressMirrorPush = false
        if publishesWatchUpdates {
            PhoneWatchSync.shared.pushSnapshot()
        }
    }

    private struct LoadedCurrencies {
        var display: AppCurrency
        var entry: AppCurrency
        var bareRuble: AppCurrency
    }

    /// Pure UserDefaults load — safe to call from `init` before `self` is ready.
    private static func loadFromUserDefaults(
        defaults: UserDefaults = .standard
    ) -> LoadedCurrencies {
        let display: AppCurrency
        if let value = defaults.string(forKey: CurrencySettingsKeys.display).flatMap(AppCurrency.init(rawValue:)) {
            display = value
        } else if let legacy = defaults.string(forKey: CurrencySettingsKeys.legacy).flatMap(AppCurrency.init(rawValue:)) {
            display = legacy
        } else {
            display = .byn
        }

        let entry: AppCurrency
        if let value = defaults.string(forKey: CurrencySettingsKeys.entry).flatMap(AppCurrency.init(rawValue:)) {
            entry = value
        } else if let legacy = defaults.string(forKey: CurrencySettingsKeys.legacy).flatMap(AppCurrency.init(rawValue:)) {
            entry = legacy
        } else {
            entry = .byn
        }

        let bareRuble: AppCurrency
        switch SharedBareRubleCurrency.current {
        case .rub: bareRuble = .rub
        case .byn: bareRuble = .byn
        }

        return LoadedCurrencies(display: display, entry: entry, bareRuble: bareRuble)
    }

    private func applyFromUserDefaults() {
        let loaded = Self.loadFromUserDefaults()
        displayCurrency = loaded.display
        entryCurrency = loaded.entry
        bareRubleCurrency = loaded.bareRuble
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
        UbiquitousSettingsMirror.pushUserDefaultsKey(SharedBareRubleCurrency.promptDoneKey)
    }

    func completeBareRublePrompt(selection: AppCurrency) {
        bareRubleCurrency = selection == .rub ? .rub : .byn
        SharedBareRubleCurrency.promptDone = true
        UbiquitousSettingsMirror.pushUserDefaultsKey(SharedBareRubleCurrency.promptDoneKey)
    }
}
