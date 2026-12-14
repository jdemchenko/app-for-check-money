import Foundation
import Security

/// Compact Watch face / Smart Stack payload shared Watch app <-> Watch widgets.
/// Full `WatchSnapshot` stays in the Watch app Documents cache; widgets only need glance fields.
/// Keychain Sharing (Personal Team-safe) - same pattern as phone `SharedWidgetSnapshotStore`.
struct SharedWatchGlanceSnapshot: Codable, Hashable {
    var updatedAt: Date
    var todayExpense: Double
    var monthIncome: Double
    var monthExpense: Double
    var displayCurrencyRaw: String
    var budgetEnabled: Bool
    var budgetAmount: Double
    var budgetSpent: Double
    var budgetCurrencyRaw: String
    /// `true` after at least one phone sync or local Watch save wrote the glance store.
    var isSeeded: Bool
    /// Today's expenses in budget currency (for daily-limit math). Legacy glances omit this.
    var todayExpenseBudget: Double
    /// Phone in-app UI language mirrored for complications (same as WatchSnapshot.languageCode).
    var languageCode: String

    var displayCurrency: SharedCurrencyCode {
        SharedCurrencyCode(rawValue: displayCurrencyRaw) ?? .byn
    }

    var budgetCurrency: SharedCurrencyCode {
        SharedCurrencyCode(rawValue: budgetCurrencyRaw) ?? displayCurrency
    }

    var balance: Double { monthIncome - monthExpense }

    static var empty: SharedWatchGlanceSnapshot {
        SharedWatchGlanceSnapshot(
            updatedAt: .distantPast,
            todayExpense: 0,
            monthIncome: 0,
            monthExpense: 0,
            displayCurrencyRaw: SharedCurrencyCode.byn.rawValue,
            budgetEnabled: false,
            budgetAmount: 0,
            budgetSpent: 0,
            budgetCurrencyRaw: SharedCurrencyCode.byn.rawValue,
            isSeeded: false,
            todayExpenseBudget: 0,
            languageCode: "ru"
        )
    }

    init(
        updatedAt: Date,
        todayExpense: Double,
        monthIncome: Double,
        monthExpense: Double,
        displayCurrencyRaw: String,
        budgetEnabled: Bool,
        budgetAmount: Double,
        budgetSpent: Double,
        budgetCurrencyRaw: String,
        isSeeded: Bool,
        todayExpenseBudget: Double,
        languageCode: String = "ru"
    ) {
        self.updatedAt = updatedAt
        self.todayExpense = todayExpense
        self.monthIncome = monthIncome
        self.monthExpense = monthExpense
        self.displayCurrencyRaw = displayCurrencyRaw
        self.budgetEnabled = budgetEnabled
        self.budgetAmount = budgetAmount
        self.budgetSpent = budgetSpent
        self.budgetCurrencyRaw = budgetCurrencyRaw
        self.isSeeded = isSeeded
        self.todayExpenseBudget = todayExpenseBudget
        self.languageCode = languageCode
    }

    init(from snapshot: WatchSnapshot, seeded: Bool = true) {
        updatedAt = snapshot.updatedAt
        todayExpense = snapshot.todayExpense
        monthIncome = snapshot.monthIncome
        monthExpense = snapshot.monthExpense
        displayCurrencyRaw = snapshot.displayCurrencyRaw
        budgetEnabled = snapshot.budgetEnabled
        budgetAmount = snapshot.budgetAmount
        budgetSpent = snapshot.budgetSpent
        budgetCurrencyRaw = snapshot.budgetCurrencyRaw
        isSeeded = seeded
        todayExpenseBudget = snapshot.todayExpenseBudget
        languageCode = snapshot.languageCode
    }

    enum CodingKeys: String, CodingKey {
        case updatedAt, todayExpense, monthIncome, monthExpense, displayCurrencyRaw
        case budgetEnabled, budgetAmount, budgetSpent, budgetCurrencyRaw, isSeeded
        case todayExpenseBudget, languageCode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        todayExpense = try c.decode(Double.self, forKey: .todayExpense)
        monthIncome = try c.decode(Double.self, forKey: .monthIncome)
        monthExpense = try c.decode(Double.self, forKey: .monthExpense)
        displayCurrencyRaw = try c.decode(String.self, forKey: .displayCurrencyRaw)
        budgetEnabled = try c.decode(Bool.self, forKey: .budgetEnabled)
        budgetAmount = try c.decode(Double.self, forKey: .budgetAmount)
        budgetSpent = try c.decode(Double.self, forKey: .budgetSpent)
        budgetCurrencyRaw = try c.decode(String.self, forKey: .budgetCurrencyRaw)
        isSeeded = try c.decodeIfPresent(Bool.self, forKey: .isSeeded) ?? true
        // Legacy glances had no budget-currency today spend - fall back to display today.
        todayExpenseBudget = try c.decodeIfPresent(Double.self, forKey: .todayExpenseBudget)
            ?? todayExpense
        languageCode = try c.decodeIfPresent(String.self, forKey: .languageCode) ?? "ru"
    }

    /// When the glance was written on a previous calendar day, zero "today" until the next sync.
    func dayAdjusted(now: Date = .now, calendar: Calendar = .current) -> SharedWatchGlanceSnapshot {
        guard isSeeded, !calendar.isDate(updatedAt, inSameDayAs: now) else { return self }
        var copy = self
        copy.todayExpense = 0
        copy.todayExpenseBudget = 0
        return copy
    }
}

enum SharedWatchGlanceStore {
    private static let service = "com.jdemchenko.CheckMoney.watchGlance"
    private static let account = "v1"
    private static let defaultsKey = "watch.glance.snapshot.v1"
    private static let infoKey = "CheckMoneyKeychainAccessGroup"

    static func save(_ snapshot: SharedWatchGlanceSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        UserDefaults.standard.set(data, forKey: defaultsKey)
        keychainWrite(data)
    }

    static func load() -> SharedWatchGlanceSnapshot? {
        if let data = keychainRead() ?? UserDefaults.standard.data(forKey: defaultsKey) {
            return try? JSONDecoder().decode(SharedWatchGlanceSnapshot.self, from: data)
        }
        return nil
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        SecItemDelete(baseQuery() as CFDictionary)
    }

    private static func keychainWrite(_ data: Data) {
        let query = baseQuery()
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        var status = SecItemAdd(add as CFDictionary, nil)
        if status == errSecDuplicateItem {
            SecItemDelete(query as CFDictionary)
            status = SecItemAdd(add as CFDictionary, nil)
        }
        #if DEBUG
        if status != errSecSuccess {
            print("SharedWatchGlanceStore keychainWrite status=\(status)")
        }
        #endif
    }

    private static func keychainRead() -> Data? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return data
    }

    private static func baseQuery() -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let group = sharedAccessGroup() {
            query[kSecAttrAccessGroup as String] = group
        }
        return query
    }

    private static func sharedAccessGroup() -> String? {
        if let injected = Bundle.main.object(forInfoDictionaryKey: infoKey) as? String {
            let trimmed = injected.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !trimmed.contains("$(") {
                return trimmed
            }
        }
        return nil
    }
}
