import Foundation
import SwiftData
import Combine

/// Which currencies appear in chip pickers / account menus.
/// Defaults: BYN, RUB, USD, EUR. User adds extras in Settings; ledger in-use codes stay visible.
@MainActor
final class EnabledCurrencies: ObservableObject {
    static let shared = EnabledCurrencies()

    static let userDefaultsKey = "app.currency.extraEnabled"
    private static let ledgerMigrationKey = "app.currency.extraEnabled.ledgerMigrated"

    /// Always visible without opening Settings.
    static let pickerDefaults: [AppCurrency] = [.byn, .rub, .usd, .eur]

    /// Supported in pickers when user enables them (not in the default chip row).
    static var additionalSupported: [AppCurrency] {
        AppCurrency.allCases.filter { !pickerDefaults.contains($0) }
    }

    @Published private(set) var extraEnabled: Set<AppCurrency> {
        didSet {
            guard publishesChanges else { return }
            persistExtras()
        }
    }

  /// Currencies present in SwiftData / budget prefs — always stay in pickers.
    @Published private(set) var ledgerPinned: Set<AppCurrency> = []

    private var publishesChanges = false

    private init() {
        extraEnabled = Self.loadExtras()
        publishesChanges = true
        NotificationCenter.default.addObserver(
            forName: .checkMoneyUbiquitousSettingsDidChange,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                Self.applyMirroredExtras()
            }
        }
    }

    var pickerCurrencies: [AppCurrency] {
        let visible = Set(Self.pickerDefaults).union(extraEnabled).union(ledgerPinned)
        return AppCurrency.allCases.filter { visible.contains($0) }
    }

    func isInLedger(_ code: AppCurrency) -> Bool {
        ledgerPinned.contains(code)
    }

    func canRemoveFromExtras(_ code: AppCurrency) -> Bool {
        extraEnabled.contains(code) && !ledgerPinned.contains(code)
    }

    func enableExtra(_ code: AppCurrency) {
        guard Self.additionalSupported.contains(code) else { return }
        extraEnabled.insert(code)
    }

    func disableExtra(_ code: AppCurrency) {
        guard canRemoveFromExtras(code) else { return }
        extraEnabled.remove(code)
    }

    /// One-shot: seed extras from existing ledger; refresh pinned set on every launch.
    func refreshFromLedger(context: ModelContext) {
        let inUse = Self.currenciesInUse(context: context, settings: AppSettingsStore.shared)
        ledgerPinned = inUse.subtracting(Set(Self.pickerDefaults))

        if !UserDefaults.standard.bool(forKey: Self.ledgerMigrationKey) {
            let legacyExtras = inUse.subtracting(Set(Self.pickerDefaults))
            if !legacyExtras.isEmpty {
                publishesChanges = false
                extraEnabled.formUnion(legacyExtras)
                publishesChanges = true
                persistExtras()
            }
            UserDefaults.standard.set(true, forKey: Self.ledgerMigrationKey)
        }
    }

    // MARK: - Persistence

    private static func loadExtras() -> Set<AppCurrency> {
        guard let list = UserDefaults.standard.stringArray(forKey: userDefaultsKey) else { return [] }
        return Set(list.compactMap(AppCurrency.init(rawValue:)))
    }

    private func persistExtras() {
        let sorted = extraEnabled.sorted { $0.sortIndex < $1.sortIndex }
        let raw = sorted.map(\.rawValue)
        UserDefaults.standard.set(raw, forKey: Self.userDefaultsKey)
        UbiquitousSettingsMirror.pushUserDefaultsKey(Self.userDefaultsKey)
    }

    static func applyMirroredExtras() {
        let loaded = loadExtras()
        if loaded != shared.extraEnabled {
            shared.extraEnabled = loaded
        }
    }

    // MARK: - Ledger scan

  /// Reads stored ISO-ish raw codes without coercing unknown strings to BYN.
    static func currencyFromStoredRaw(_ raw: String) -> AppCurrency? {
        AppCurrency.fromStorageRaw(raw)
    }

    static func currenciesInUse(context: ModelContext, settings: AppSettingsStore) -> Set<AppCurrency> {
        var used = Set<AppCurrency>()

        func ingest(_ raw: String) {
            guard let code = currencyFromStoredRaw(raw) else { return }
            used.insert(code)
        }

        if let txs = try? context.fetch(FetchDescriptor<MoneyTransaction>()) {
            for tx in txs { ingest(tx.currencyRaw) }
        }
        if let accounts = try? context.fetch(FetchDescriptor<MoneyAccount>()) {
            for account in accounts { ingest(account.currencyRaw) }
        }
        if let goals = try? context.fetch(FetchDescriptor<MoneyGoal>()) {
            for goal in goals { ingest(goal.currencyRaw) }
        }
        if let debts = try? context.fetch(FetchDescriptor<MoneyDebt>()) {
            for debt in debts { ingest(debt.currencyRaw) }
        }
        if let rules = try? context.fetch(FetchDescriptor<RecurringRule>()) {
            for rule in rules { ingest(rule.currencyRaw) }
        }

        ingest(settings.budgetCurrency.rawValue)
        ingest(CurrencySettings.readDisplayCurrency().rawValue)
        ingest(CurrencySettings.readEntryCurrency().rawValue)

        return used
    }
}

private extension AppCurrency {
    var sortIndex: Int {
        AppCurrency.allCases.firstIndex(of: self) ?? 0
    }
}