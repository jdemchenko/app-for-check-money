import Foundation
import Security

/// One recent expense row for Home large (and paper medium category dots).
struct SharedWidgetRecentExpense: Codable, Hashable {
    var title: String
    var amount: Double
    /// RGB hex without `#` (e.g. `C47A4A`).
    var colorHex: String
    var symbolName: String
}

/// Codable payload shared between the iPhone app and the phone widget extension.
struct SharedWidgetSnapshot: Codable, Hashable {
    var updatedAt: Date
    var todayExpense: Double
    /// Sum of account balances in display currency (Home include-in-Home set, else all non-archived).
    var totalBalance: Double
    /// Month cashflow (income − expense) kept for large-widget secondary context / legacy decode.
    var monthBalance: Double
    var monthExpense: Double
    /// UI symbol (BYN may be U+E000). Home Screen widgets render via `BynText`.
    var currencySymbol: String
    /// ISO currency code for system-safe formatting (`BYN`, `USD`, …).
    var currencyCode: String
    var budgetEnabled: Bool
    var budgetAmount: Double
    var budgetSpent: Double
    /// Last N calendar days of expense totals (display currency), oldest → newest. Empty on legacy snapshots.
    var recentDailyExpenses: [Double]
    /// Newest first, up to 3 ordinary expenses for large-widget list.
    var recentExpenses: [SharedWidgetRecentExpense]
    /// App appearance raw value: `system` / `light` / `dark` (widget applies colors manually).
    var appearanceRaw: String
    /// App language raw value: `ru` / `en` / `be`.
    var languageCode: String
    /// App Lock sentinel — widgets show unlock copy instead of zero balances (NEW-P1-14).
    var isLocked: Bool

    var budgetProgress: Double {
        guard budgetEnabled, budgetAmount > 0 else { return 0 }
        return min(1, max(0, budgetSpent / budgetAmount))
    }

    static var empty: SharedWidgetSnapshot {
        .init(
            updatedAt: .now,
            todayExpense: 0,
            totalBalance: 0,
            monthBalance: 0,
            monthExpense: 0,
            currencySymbol: BynCurrencySymbol.character,
            currencyCode: "BYN",
            budgetEnabled: false,
            budgetAmount: 0,
            budgetSpent: 0,
            recentDailyExpenses: Array(repeating: 0, count: 7),
            recentExpenses: [],
            appearanceRaw: "system",
            languageCode: "ru",
            isLocked: false
        )
    }

    static var locked: SharedWidgetSnapshot {
        var snap = empty
        snap.isLocked = true
        return snap
    }

    init(
        updatedAt: Date,
        todayExpense: Double,
        totalBalance: Double,
        monthBalance: Double,
        monthExpense: Double,
        currencySymbol: String,
        currencyCode: String = "BYN",
        budgetEnabled: Bool,
        budgetAmount: Double,
        budgetSpent: Double,
        recentDailyExpenses: [Double] = [],
        recentExpenses: [SharedWidgetRecentExpense] = [],
        appearanceRaw: String = "system",
        languageCode: String = "ru",
        isLocked: Bool = false
    ) {
        self.updatedAt = updatedAt
        self.todayExpense = todayExpense
        self.totalBalance = totalBalance
        self.monthBalance = monthBalance
        self.monthExpense = monthExpense
        self.currencySymbol = currencySymbol
        self.currencyCode = currencyCode
        self.budgetEnabled = budgetEnabled
        self.budgetAmount = budgetAmount
        self.budgetSpent = budgetSpent
        self.recentDailyExpenses = recentDailyExpenses
        self.recentExpenses = recentExpenses
        self.appearanceRaw = appearanceRaw
        self.languageCode = languageCode
        self.isLocked = isLocked
    }

    enum CodingKeys: String, CodingKey {
        case updatedAt, todayExpense, totalBalance, monthBalance, monthExpense
        case currencySymbol, currencyCode, budgetEnabled, budgetAmount, budgetSpent
        case recentDailyExpenses, recentExpenses, appearanceRaw, languageCode, isLocked
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        todayExpense = try c.decode(Double.self, forKey: .todayExpense)
        monthBalance = try c.decode(Double.self, forKey: .monthBalance)
        // Legacy snapshots stored ledger total (or cashflow fallback) in `monthBalance`.
        totalBalance = try c.decodeIfPresent(Double.self, forKey: .totalBalance) ?? monthBalance
        monthExpense = try c.decode(Double.self, forKey: .monthExpense)
        currencySymbol = try c.decode(String.self, forKey: .currencySymbol)
        currencyCode = try c.decodeIfPresent(String.self, forKey: .currencyCode)
            ?? (currencySymbol == BynCurrencySymbol.character ? "BYN" : "BYN")
        budgetEnabled = try c.decode(Bool.self, forKey: .budgetEnabled)
        budgetAmount = try c.decode(Double.self, forKey: .budgetAmount)
        budgetSpent = try c.decode(Double.self, forKey: .budgetSpent)
        recentDailyExpenses = try c.decodeIfPresent([Double].self, forKey: .recentDailyExpenses) ?? []
        recentExpenses = try c.decodeIfPresent([SharedWidgetRecentExpense].self, forKey: .recentExpenses) ?? []
        appearanceRaw = try c.decodeIfPresent(String.self, forKey: .appearanceRaw) ?? "system"
        languageCode = try c.decodeIfPresent(String.self, forKey: .languageCode) ?? "ru"
        isLocked = try c.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(todayExpense, forKey: .todayExpense)
        try c.encode(totalBalance, forKey: .totalBalance)
        try c.encode(monthBalance, forKey: .monthBalance)
        try c.encode(monthExpense, forKey: .monthExpense)
        try c.encode(currencySymbol, forKey: .currencySymbol)
        try c.encode(currencyCode, forKey: .currencyCode)
        try c.encode(budgetEnabled, forKey: .budgetEnabled)
        try c.encode(budgetAmount, forKey: .budgetAmount)
        try c.encode(budgetSpent, forKey: .budgetSpent)
        try c.encode(recentDailyExpenses, forKey: .recentDailyExpenses)
        try c.encode(recentExpenses, forKey: .recentExpenses)
        try c.encode(appearanceRaw, forKey: .appearanceRaw)
        try c.encode(languageCode, forKey: .languageCode)
        try c.encode(isLocked, forKey: .isLocked)
    }
}

/// Accent colors for widget category chrome (seed defaults are gray in the ledger).
enum WidgetCategoryChrome {
    static func colorHex(forCategoryId id: String) -> String {
        switch id {
        case "food": return "C47A4A"
        case "transport": return "4A7EC4"
        case "shopping": return "8B6BB5"
        case "entertainment": return "C47A4A"
        case "housing": return "6AA3A3"
        case "health": return "E05A5A"
        case "telecom": return "4A7EC4"
        case "gifts": return "C47A9A"
        case "pets": return "4AA87A"
        case "education": return "4A7EC4"
        case "subscriptions": return "8B6BB5"
        case "beauty": return "C47A9A"
        case "savings": return "4AA87A"
        default: return "539999"
        }
    }

    static func symbolName(forCategoryId id: String) -> String {
        switch id {
        case "food": return "fork.knife"
        case "transport": return "car.fill"
        case "shopping": return "tshirt.fill"
        case "entertainment": return "film.fill"
        case "housing": return "house.fill"
        case "health": return "heart.fill"
        case "telecom": return "iphone"
        case "gifts": return "gift.fill"
        case "pets": return "pawprint.fill"
        case "education": return "book.fill"
        case "subscriptions": return "rectangle.stack.fill.badge.plus"
        case "beauty": return "sparkles"
        case "savings": return "banknote.fill"
        default: return "circle.fill"
        }
    }
}

/// Persists widget snapshot via **Keychain Sharing** (not App Groups).
/// Personal Team supports `keychain-access-groups`; App Groups do not.
///
/// Access group comes from Info.plist (`CheckMoneyKeychainAccessGroup`), expanded at
/// build time — no `SecStaticCode*` (unavailable under `APPLICATION_EXTENSION_API_ONLY`).
enum SharedWidgetSnapshotStore {
    private static let service = "com.jdemchenko.CheckMoney.widgetSnapshot"
    private static let account = "v1"
    private static let defaultsKey = "widget.snapshot.v1"
    private static let infoKey = "CheckMoneyKeychainAccessGroup"

    static func save(_ snapshot: SharedWidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        UserDefaults.standard.set(data, forKey: defaultsKey)
        keychainWrite(data)
    }

    static func load() -> SharedWidgetSnapshot? {
        if let data = keychainRead() ?? UserDefaults.standard.data(forKey: defaultsKey) {
            return try? JSONDecoder().decode(SharedWidgetSnapshot.self, from: data)
        }
        return nil
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        SecItemDelete(baseQuery() as CFDictionary)
    }

    /// App Lock: keep a locked sentinel so widgets show unlock copy, not fake zeros.
    static func publishLocked() {
        var snap = SharedWidgetSnapshot.locked
        if let previous = load() {
            snap.currencySymbol = previous.currencySymbol
            snap.currencyCode = previous.currencyCode
            snap.appearanceRaw = previous.appearanceRaw
            snap.languageCode = previous.languageCode
        }
        save(snap)
    }

    // MARK: - Keychain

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
            print("SharedWidgetSnapshotStore keychainWrite status=\(status)")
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

    /// Shared group from Info.plist build-setting expansion (app + widget must match).
    private static func sharedAccessGroup() -> String? {
        if let injected = Bundle.main.object(forInfoDictionaryKey: infoKey) as? String {
            let trimmed = injected.trimmingCharacters(in: .whitespacesAndNewlines)
            // Reject unexpanded build variables.
            if !trimmed.isEmpty, !trimmed.contains("$(") {
                return trimmed
            }
        }
        return nil
    }
}
