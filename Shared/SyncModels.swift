import Foundation

/// Lightweight currency codes mirrored from the phone app.
enum SharedCurrencyCode: String, Codable, CaseIterable, Identifiable {
    case byn, rub, usd, eur, gbp, pln, uah, cny, `try`, kzt
    var id: String { rawValue }

    static func fromStorageRaw(_ raw: String) -> SharedCurrencyCode? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }
        return SharedCurrencyCode(rawValue: trimmed)
    }

    /// Compact UI symbol (BYN: U+E000 on iPhone, `"Br"` on watchOS — see `BynCurrencySymbol`).
    var displaySymbol: String { CurrencyAmountFormat.uiSymbol(code: code) }

    /// Plain-text symbol for export / notifications (never PUA).
    var plainSymbol: String { CurrencyAmountFormat.plainSymbol(code: code) }

    var code: String { rawValue.uppercased() }
}

/// How bare spoken «руб» / «р» / «рублей» map when no BYN/RUB qualifier is present.
/// Lives in SyncModels so Watch widgets can decode `WatchSnapshot` without the voice stack.
enum SharedBareRubleCurrency: String, CaseIterable, Codable {
    case byn
    case rub

    /// Shared UserDefaults key read by `SharedVoiceParser` (phone + Watch after sync).
    static let defaultsKey = "app.currency.bareRuble"

    /// One-shot quiet prompt completion (phone Settings / onboarding).
    static let promptDoneKey = "app.currency.bareRuble.promptDone"

    static var current: SharedBareRubleCurrency {
        let raw = UserDefaults.standard.string(forKey: defaultsKey) ?? SharedBareRubleCurrency.byn.rawValue
        return SharedBareRubleCurrency(rawValue: raw) ?? .byn
    }

    static func set(_ value: SharedBareRubleCurrency) {
        UserDefaults.standard.set(value.rawValue, forKey: defaultsKey)
    }

    static var promptDone: Bool {
        get { UserDefaults.standard.bool(forKey: promptDoneKey) }
        set { UserDefaults.standard.set(newValue, forKey: promptDoneKey) }
    }

    /// Apply a value pushed from phone → Watch snapshot.
    static func applySynced(_ raw: String?) {
        guard let raw, let value = SharedBareRubleCurrency(rawValue: raw) else { return }
        set(value)
    }
}

/// Lightweight account name DTO for voice mention matching + Watch snapshot wallets.
struct SharedAccountDTO: Equatable, Codable, Hashable {
    let id: String
    let name: String
}

/// Lightweight goal name DTO for «на цель …» top-up matching.
struct SharedGoalDTO: Equatable, Codable, Hashable {
    let id: String
    let name: String
    let accountId: String
}

/// Compact weight table for local merchant / keyword → category learning.
/// Synced phone → Watch via `WatchSnapshot`; never leaves the device.
struct SharedLearnedCategoryWeights: Codable, Hashable {
    /// Stemmed token → categoryId → weight.
    var weights: [String: [String: Double]]

    static let empty = SharedLearnedCategoryWeights(weights: [:])

    var isEmpty: Bool { weights.isEmpty }
}

struct SharedCategoryDTO: Codable, Identifiable, Hashable {
    var id: String
    var nameRu: String
    var nameEn: String
    var kindRaw: String
    var symbolName: String
    var colorHex: String
    var sortOrder: Int
    /// Keyword bank for SharedVoiceParser (synced from phone SwiftData).
    var keywords: [String]

    init(
        id: String,
        nameRu: String,
        nameEn: String,
        kindRaw: String,
        symbolName: String,
        colorHex: String,
        sortOrder: Int,
        keywords: [String] = []
    ) {
        self.id = id
        self.nameRu = nameRu
        self.nameEn = nameEn
        self.kindRaw = kindRaw
        self.symbolName = symbolName
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.keywords = keywords
    }

    enum CodingKeys: String, CodingKey {
        case id, nameRu, nameEn, kindRaw, symbolName, colorHex, sortOrder, keywords
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        nameRu = try c.decode(String.self, forKey: .nameRu)
        nameEn = try c.decode(String.self, forKey: .nameEn)
        kindRaw = try c.decode(String.self, forKey: .kindRaw)
        symbolName = try c.decode(String.self, forKey: .symbolName)
        colorHex = try c.decode(String.self, forKey: .colorHex)
        sortOrder = try c.decode(Int.self, forKey: .sortOrder)
        keywords = try c.decodeIfPresent([String].self, forKey: .keywords) ?? []
    }

    func displayName(isRussian: Bool) -> String {
        displayName(languageCode: isRussian ? "ru" : "en")
    }

    /// Seed categories follow the device/app language; user-renamed keep stored labels.
    func displayName(languageCode: String) -> String {
        let lang = SharedCategoryLocalization.normalizeLanguageCode(languageCode)
        if SharedCategoryLocalization.isSeedKey(id),
           SharedCategoryLocalization.matchesSeedLabels(seedKey: id, nameRu: nameRu, nameEn: nameEn),
           let localized = SharedCategoryLocalization.name(seedKey: id, languageCode: lang) {
            return localized
        }
        switch lang {
        case "ru", "be":
            return nameRu.isEmpty ? nameEn : nameRu
        default:
            return nameEn.isEmpty ? nameRu : nameEn
        }
    }
}

struct SharedTransactionDTO: Codable, Identifiable, Hashable {
    var id: String
    var amount: Double
    var typeRaw: String
    var categoryId: String
    var note: String?
    var date: Date
    var createdAt: Date
    var sourceRaw: String
    var currencyRaw: String

    var isExpense: Bool { typeRaw == "expense" }

    var currency: SharedCurrencyCode {
        SharedCurrencyCode(rawValue: currencyRaw) ?? .byn
    }
}

/// Full glance payload pushed phone → watch.
struct WatchSnapshot: Codable, Hashable {
    var updatedAt: Date
    var displayCurrencyRaw: String
    var monthIncome: Double
    var monthExpense: Double
    var todayExpense: Double
    var categories: [SharedCategoryDTO]
    var recent: [SharedTransactionDTO]
    /// How Watch voice maps bare «руб»/«р» (synced from phone Settings).
    var bareRubleCurrencyRaw: String
    /// Local merchant/keyword → category weights (phone is source of truth).
    var learnedCategoryWeights: SharedLearnedCategoryWeights
    /// Active wallets for «с карты» / «наличными» / «со счета …» on Watch.
    var accounts: [SharedAccountDTO]
    /// Monthly budget master switch (phone Settings) — drives Watch daily-limit glance.
    var budgetEnabled: Bool
    /// Monthly spend ceiling in `budgetCurrencyRaw` (same semantics as phone Home).
    var budgetAmount: Double
    /// Month-to-date expenses counted toward the budget (budget currency).
    var budgetSpent: Double
    /// ISO-ish currency raw for budget amounts (`byn` / `usd` / …).
    var budgetCurrencyRaw: String
    /// Phone in-app UI language (`ru` / `be` / `en`) — Watch mirrors this, not the watchOS locale.
    var languageCode: String
    /// Today's expenses in budget currency (daily-limit math). Display `todayExpense` stays separate.
    var todayExpenseBudget: Double

    var displayCurrency: SharedCurrencyCode {
        SharedCurrencyCode(rawValue: displayCurrencyRaw) ?? .byn
    }

    var budgetCurrency: SharedCurrencyCode {
        SharedCurrencyCode(rawValue: budgetCurrencyRaw) ?? displayCurrency
    }

    var balance: Double { monthIncome - monthExpense }

    /// Cold-start / never-synced marker (`empty` uses `.distantPast`).
    var hasSyncedData: Bool { updatedAt > .distantPast }

    static var empty: WatchSnapshot {
        WatchSnapshot(
            updatedAt: .distantPast,
            displayCurrencyRaw: SharedCurrencyCode.byn.rawValue,
            monthIncome: 0,
            monthExpense: 0,
            todayExpense: 0,
            categories: SharedSeed.defaultExpenseCategories,
            recent: [],
            bareRubleCurrencyRaw: SharedBareRubleCurrency.byn.rawValue,
            learnedCategoryWeights: .empty,
            accounts: [
                SharedAccountDTO(id: "account-cash-byn", name: "Cash BYN")
            ],
            budgetEnabled: false,
            budgetAmount: 0,
            budgetSpent: 0,
            budgetCurrencyRaw: SharedCurrencyCode.byn.rawValue,
            languageCode: "ru",
            todayExpenseBudget: 0
        )
    }

    enum CodingKeys: String, CodingKey {
        case updatedAt, displayCurrencyRaw, monthIncome, monthExpense, todayExpense
        case categories, recent, bareRubleCurrencyRaw, learnedCategoryWeights, accounts
        case budgetEnabled, budgetAmount, budgetSpent, budgetCurrencyRaw, languageCode
        case todayExpenseBudget
    }

    init(
        updatedAt: Date,
        displayCurrencyRaw: String,
        monthIncome: Double,
        monthExpense: Double,
        todayExpense: Double,
        categories: [SharedCategoryDTO],
        recent: [SharedTransactionDTO],
        bareRubleCurrencyRaw: String = SharedBareRubleCurrency.byn.rawValue,
        learnedCategoryWeights: SharedLearnedCategoryWeights = .empty,
        accounts: [SharedAccountDTO] = [],
        budgetEnabled: Bool = false,
        budgetAmount: Double = 0,
        budgetSpent: Double = 0,
        budgetCurrencyRaw: String = SharedCurrencyCode.byn.rawValue,
        languageCode: String = "ru",
        todayExpenseBudget: Double = 0
    ) {
        self.updatedAt = updatedAt
        self.displayCurrencyRaw = displayCurrencyRaw
        self.monthIncome = monthIncome
        self.monthExpense = monthExpense
        self.todayExpense = todayExpense
        self.categories = categories
        self.recent = recent
        self.bareRubleCurrencyRaw = bareRubleCurrencyRaw
        self.learnedCategoryWeights = learnedCategoryWeights
        self.accounts = accounts
        self.budgetEnabled = budgetEnabled
        self.budgetAmount = budgetAmount
        self.budgetSpent = budgetSpent
        self.budgetCurrencyRaw = budgetCurrencyRaw
        self.languageCode = languageCode
        self.todayExpenseBudget = todayExpenseBudget
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        displayCurrencyRaw = try c.decode(String.self, forKey: .displayCurrencyRaw)
        monthIncome = try c.decode(Double.self, forKey: .monthIncome)
        monthExpense = try c.decode(Double.self, forKey: .monthExpense)
        todayExpense = try c.decode(Double.self, forKey: .todayExpense)
        categories = try c.decode([SharedCategoryDTO].self, forKey: .categories)
        recent = try c.decode([SharedTransactionDTO].self, forKey: .recent)
        bareRubleCurrencyRaw = try c.decodeIfPresent(String.self, forKey: .bareRubleCurrencyRaw)
            ?? SharedBareRubleCurrency.byn.rawValue
        learnedCategoryWeights = try c.decodeIfPresent(
            SharedLearnedCategoryWeights.self,
            forKey: .learnedCategoryWeights
        ) ?? .empty
        accounts = try c.decodeIfPresent([SharedAccountDTO].self, forKey: .accounts) ?? []
        budgetEnabled = try c.decodeIfPresent(Bool.self, forKey: .budgetEnabled) ?? false
        budgetAmount = try c.decodeIfPresent(Double.self, forKey: .budgetAmount) ?? 0
        budgetSpent = try c.decodeIfPresent(Double.self, forKey: .budgetSpent) ?? 0
        budgetCurrencyRaw = try c.decodeIfPresent(String.self, forKey: .budgetCurrencyRaw)
            ?? displayCurrencyRaw
        languageCode = try c.decodeIfPresent(String.self, forKey: .languageCode) ?? "ru"
        todayExpenseBudget = try c.decodeIfPresent(Double.self, forKey: .todayExpenseBudget)
            ?? todayExpense
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(displayCurrencyRaw, forKey: .displayCurrencyRaw)
        try c.encode(monthIncome, forKey: .monthIncome)
        try c.encode(monthExpense, forKey: .monthExpense)
        try c.encode(todayExpense, forKey: .todayExpense)
        try c.encode(categories, forKey: .categories)
        try c.encode(recent, forKey: .recent)
        try c.encode(bareRubleCurrencyRaw, forKey: .bareRubleCurrencyRaw)
        try c.encode(learnedCategoryWeights, forKey: .learnedCategoryWeights)
        try c.encode(accounts, forKey: .accounts)
        try c.encode(budgetEnabled, forKey: .budgetEnabled)
        try c.encode(budgetAmount, forKey: .budgetAmount)
        try c.encode(budgetSpent, forKey: .budgetSpent)
        try c.encode(budgetCurrencyRaw, forKey: .budgetCurrencyRaw)
        try c.encode(languageCode, forKey: .languageCode)
        try c.encode(todayExpenseBudget, forKey: .todayExpenseBudget)
    }
}

/// Transaction created on Watch, awaiting merge into phone SwiftData.
struct WatchPendingAdd: Codable, Identifiable, Hashable {
    var id: String
    var amount: Double
    var categoryId: String
    var note: String?
    var currencyRaw: String
    var typeRaw: String
    /// When the expense/income happened (speech day / day-part).
    var date: Date
    /// When Watch recorded the pending add.
    var createdAt: Date
    /// Empty → phone primary cash account on merge.
    var accountId: String
    /// Destination wallet when `typeRaw == "transfer"`. Empty → phone picks the other account.
    var toAccountId: String

    init(
        id: String = UUID().uuidString,
        amount: Double,
        categoryId: String,
        note: String? = nil,
        currencyRaw: String = SharedCurrencyCode.byn.rawValue,
        typeRaw: String = "expense",
        date: Date = .now,
        createdAt: Date = .now,
        accountId: String = "",
        toAccountId: String = ""
    ) {
        self.id = id
        self.amount = amount
        self.categoryId = categoryId
        self.note = note
        self.currencyRaw = currencyRaw
        self.typeRaw = typeRaw
        self.date = date
        self.createdAt = createdAt
        self.accountId = accountId
        self.toAccountId = toAccountId
    }

    enum CodingKeys: String, CodingKey {
        case id, amount, categoryId, note, currencyRaw, typeRaw, date, createdAt, accountId, toAccountId
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        amount = try c.decode(Double.self, forKey: .amount)
        categoryId = try c.decode(String.self, forKey: .categoryId)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        currencyRaw = try c.decode(String.self, forKey: .currencyRaw)
        typeRaw = try c.decodeIfPresent(String.self, forKey: .typeRaw) ?? "expense"
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        // Legacy payloads used createdAt as the transaction date.
        date = try c.decodeIfPresent(Date.self, forKey: .date) ?? createdAt
        accountId = try c.decodeIfPresent(String.self, forKey: .accountId) ?? ""
        toAccountId = try c.decodeIfPresent(String.self, forKey: .toAccountId) ?? ""
    }
}

enum SharedSeed {
    /// Minimal expense grid for Watch when snapshot is empty (with keyword bank for dictation).
    static let defaultExpenseCategories: [SharedCategoryDTO] = [
        .init(id: "food", nameRu: "Еда", nameEn: "Food", kindRaw: "expense", symbolName: "fork.knife", colorHex: "8E8E93", sortOrder: 0,
              keywords: [
                "еда", "еды", "еду", "food", "кофе", "coffee", "кофейн", "кофейню", "каффе",
                "кава", "каву", "kawa", "kawę", "kawe", "kaffee",
                "обед", "lunch", "ужин", "dinner", "завтрак", "breakfast",
                "ресторан", "restaurant", "кафе", "cafe", "продукт", "продукты", "продуктов", "grocery",
                "пицца", "pizza", "бургер", "burger", "картошк", "огурц", "гарнир",
                "доставка еды", "доставку еды", "доставка", "доставку", "доставк",
                "delivery", "food delivery", "food order", "заказ еды",
                "магазин", "покупк", "покупки", "пятерочка", "магнит", "евроопт", "соседи", "green", "простор",
              ]),
        .init(id: "transport", nameRu: "Транспорт", nameEn: "Transport", kindRaw: "expense", symbolName: "car.fill", colorHex: "8E8E93", sortOrder: 1,
              keywords: ["транспорт", "transport", "азс", "azs", "заправка", "бензин", "топливо", "gas", "fuel", "taxi", "такси", "метро", "metro", "автобус", "bus", "парковка", "parking", "проезд", "билет", "билеты", "ticket", "tickets", "uber", "каршеринг", "carshare", "carsharing", "яндекс го", "yandex go", "мотоцикл", "мотоциклы", "мотоцикла", "motorcycle", "motorbike"]),
        .init(id: "housing", nameRu: "Жилье", nameEn: "Housing", kindRaw: "expense", symbolName: "house.fill", colorHex: "8E8E93", sortOrder: 2,
              keywords: ["жилье", "housing", "аренда", "rent", "квартира", "apartment", "коммуналка", "utilities", "жкх"]),
        .init(id: "shopping", nameRu: "Одежда", nameEn: "Clothing", kindRaw: "expense", symbolName: "tshirt.fill", colorHex: "8E8E93", sortOrder: 3,
              keywords: ["одежда", "clothing", "clothes", "шопинг", "shopping", "wildberries", "wb", "ozon", "маркетплейс"]),
        .init(id: "entertainment", nameRu: "Развлечения", nameEn: "Entertainment", kindRaw: "expense", symbolName: "film.fill", colorHex: "8E8E93", sortOrder: 4,
              keywords: ["развлечения", "entertainment", "кино", "cinema", "кинотеатр"]),
        .init(id: "telecom", nameRu: "Связь", nameEn: "Tech", kindRaw: "expense", symbolName: "iphone", colorHex: "8E8E93", sortOrder: 5,
              keywords: ["связь", "телефон", "phone", "mobile", "интернет", "sim", "техник", "техника", "электроник", "мтс", "а1", "life"]),
        .init(id: "gifts", nameRu: "Подарки", nameEn: "Gifts", kindRaw: "both", symbolName: "gift.fill", colorHex: "8E8E93", sortOrder: 6,
              keywords: ["подарок", "подарки", "gift", "gifts"]),
        .init(id: "pets", nameRu: "Питомцы", nameEn: "Pets", kindRaw: "expense", symbolName: "pawprint.fill", colorHex: "AEAEB2", sortOrder: 7,
              keywords: ["питомцы", "pets", "корм", "ветклиника", "зоомагазин"]),
        .init(id: "education", nameRu: "Образование", nameEn: "Education", kindRaw: "expense", symbolName: "book.fill", colorHex: "AEAEB2", sortOrder: 8,
              keywords: ["образование", "education", "школа", "дети", "кружок", "репетитор"]),
        .init(id: "other-expense", nameRu: "Другое", nameEn: "Other", kindRaw: "expense", symbolName: "circle.fill", colorHex: "8E8E93", sortOrder: 9,
              keywords: ["другое", "other", "разное", "misc", "прочее", "чаевые"]),
        .init(id: "salary", nameRu: "Зарплата", nameEn: "Salary", kindRaw: "income", symbolName: "banknote", colorHex: "8E8E93", sortOrder: 10,
              keywords: ["зарплата", "salary", "зп", "оклад", "wage", "paycheck", "аванс"]),
    ]

    /// Deterministic catalog for `SharedVoiceParser.debugSelfCheck` (mirrors SeedData / JS selftest).
    /// Never use live SwiftData categories — device learning / CloudKit id drift breaks seed checks.
    static let voiceSelfCheckCategories: [SharedCategoryDTO] = {
        var byId = Dictionary(uniqueKeysWithValues: defaultExpenseCategories.map { ($0.id, $0) })
        let extras: [SharedCategoryDTO] = [
            .init(
                id: "health",
                nameRu: "Здоровье",
                nameEn: "Health",
                kindRaw: "expense",
                symbolName: "heart.fill",
                colorHex: "8E8E93",
                sortOrder: 11,
                keywords: ["здоровье", "health", "аптека", "pharmacy", "врач", "doctor"]
            ),
            .init(
                id: "subscriptions",
                nameRu: "Подписки",
                nameEn: "Subscriptions",
                kindRaw: "expense",
                symbolName: "rectangle.stack.fill.badge.plus",
                colorHex: "8E8E93",
                sortOrder: 12,
                keywords: [
                    "подписк", "подписка", "подписку", "subscription", "subscriptions",
                    "netflix", "spotify", "яндекс music", "yandex music", "apple music",
                ]
            ),
            .init(
                id: "beauty",
                nameRu: "Красота",
                nameEn: "Beauty",
                kindRaw: "expense",
                symbolName: "sparkles",
                colorHex: "AEAEB2",
                sortOrder: 13,
                keywords: [
                    "красота", "beauty", "косметика", "cosmetics", "салон", "salon",
                    "маникюр", "manicure", "стрижка", "haircut",
                ]
            ),
            .init(
                id: "savings",
                nameRu: "Накопления",
                nameEn: "Savings",
                kindRaw: "expense",
                symbolName: "banknote.fill",
                colorHex: "8E8E93",
                sortOrder: 14,
                keywords: ["накопления", "savings", "отложил", "копилк", "вклад", "deposit"]
            ),
        ]
        for extra in extras {
            byId[extra.id] = extra
        }
        return byId.values.sorted { $0.sortOrder < $1.sortOrder }
    }()
}

enum SharedMoneyFormat {
    /// UI amount string. BYN uses U+E000 on iPhone (`BynText`); `"Br"` on watchOS.
    static func currency(_ value: Double, code: SharedCurrencyCode) -> String {
        CurrencyAmountFormat.format(value, code: code.code)
    }

    /// Notifications / plain surfaces — BYN stays `"Br"`.
    static func plainCurrency(_ value: Double, code: SharedCurrencyCode) -> String {
        CurrencyAmountFormat.plainFormat(value, code: code.code)
    }
}
