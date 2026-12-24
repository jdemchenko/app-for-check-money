import Foundation
import SwiftData

enum SeedData {
    /// Fallback when a user-created category is deleted (expense txs).
    static let otherExpenseId = "other-expense"
    /// Fallback when a user-created category is deleted (income txs).
    static let otherIncomeId = "other-income"

    /// Deletes a **user-created** category (`isDefault == false`).
    /// Built-in seed categories are rejected (returns `nil`).
    /// Transactions that used the category are reassigned to «Другое» / Other
    /// (`other-expense`) or «Прочий доход» / Other income (`other-income`) by type.
    /// Matching recurring rules are reassigned the same way; category budgets are cleared.
    /// - Returns: number of transactions reassigned, or `nil` if delete was refused.
    @discardableResult
    static func deleteUserCategory(_ category: MoneyCategory, in context: ModelContext) -> Int? {
        guard !category.isDefault else { return nil }
        ensureDefaults(in: context)

        let catId = category.id
        let descriptor = FetchDescriptor<MoneyTransaction>(
            predicate: #Predicate<MoneyTransaction> { $0.categoryId == catId }
        )
        let txs = (try? context.fetch(descriptor)) ?? []
        for tx in txs {
            tx.categoryId = tx.type == .income ? otherIncomeId : otherExpenseId
        }
        let ruleDescriptor = FetchDescriptor<RecurringRule>(
            predicate: #Predicate<RecurringRule> { $0.categoryId == catId }
        )
        let rules = (try? context.fetch(ruleDescriptor)) ?? []
        for rule in rules {
            rule.categoryId = rule.type == .income ? otherIncomeId : otherExpenseId
        }
        context.delete(category)
        SharedCategoryLearning.clearCategory(catId)
        MerchantCategoryRules.clearCategory(catId)
        try? context.save()
        return txs.count
    }

    static func transactionCount(forCategoryId categoryId: String, in context: ModelContext) -> Int {
        let descriptor = FetchDescriptor<MoneyTransaction>(
            predicate: #Predicate<MoneyTransaction> { $0.categoryId == categoryId }
        )
        return (try? context.fetch(descriptor))?.count ?? 0
    }

    static func ensureDefaults(in context: ModelContext) {
        let descriptor = FetchDescriptor<MoneyCategory>()
        let existing = (try? context.fetch(descriptor)) ?? []
        if existing.isEmpty {
            for (index, item) in defaults.enumerated() {
                context.insert(makeCategory(from: item, sortOrder: index))
            }
        } else {
            migrateSeedCategoryMetadata(in: context)
            refreshDefaultKeywords(in: context)
        }
        ensureLedgerDefaults(in: context)
        // Collapse CloudKit duplicates from multi-device seed / recurring races.
        _ = LedgerDeduper.mergeDuplicates(in: context)
        try? context.save()
    }

    /// Stamps `seedKey` / `nameCustomized` on existing rows (CloudKit-safe optional fields).
    /// Matches by known business id, then by historical RU/EN/BE labels + symbol.
    /// Never rewrites transaction categoryId / learning keys.
    @discardableResult
    static func migrateSeedCategoryMetadata(in context: ModelContext) -> Int {
        let descriptor = FetchDescriptor<MoneyCategory>()
        let all = (try? context.fetch(descriptor)) ?? []
        var changed = 0
        for cat in all {
            let resolved = SharedCategoryLocalization.resolveSeedKey(
                id: cat.id,
                nameRu: cat.nameRu,
                nameEn: cat.nameEn,
                symbolName: cat.symbolName
            ) ?? (SharedCategoryLocalization.isSeedKey(cat.seedKey) ? cat.seedKey : nil)

            if let key = resolved {
                if cat.seedKey != key {
                    cat.seedKey = key
                    changed += 1
                }
                // Detect user rename vs known seed labels; never clear an existing true flag.
                let looksCustom = !SharedCategoryLocalization.matchesSeedLabels(
                    seedKey: key,
                    nameRu: cat.nameRu,
                    nameEn: cat.nameEn
                )
                if looksCustom, !cat.nameCustomized {
                    cat.nameCustomized = true
                    changed += 1
                }
                if cat.id == key, !cat.isDefault {
                    cat.isDefault = true
                    changed += 1
                }
            } else if !cat.seedKey.isEmpty, !SharedCategoryLocalization.isSeedKey(cat.seedKey) {
                cat.seedKey = ""
                changed += 1
            }
        }
        if changed > 0 {
            try? context.save()
        }
        return changed
    }

    /// Private space + default BYN cash account (idempotent).
    static func ensureLedgerDefaults(in context: ModelContext) {
        let spaces = (try? context.fetch(FetchDescriptor<MoneySpace>())) ?? []
        if spaces.first(where: { $0.id == SpaceIDs.privateDefault }) == nil {
            context.insert(MoneySpace(
                id: SpaceIDs.privateDefault,
                name: L10n.string("space.privateDefaultName"),
                kind: .privateSpace
            ))
        }

        var accounts = (try? context.fetch(FetchDescriptor<MoneyAccount>())) ?? []
        if accounts.first(where: { $0.id == AccountIDs.cashBYN }) == nil {
            // Second device: wait for CloudKit import before inserting a zero-balance cash
            // account that would race / export empties and confuse Home totals.
            if CloudKitSyncMonitor.shared.shouldDeferLedgerSeed {
                AccountCatalog.ensurePrimary(in: accounts)
                return
            }
            // New installs only — never rename an existing seeded account (user may have edited it).
            context.insert(MoneyAccount(
                id: AccountIDs.cashBYN,
                name: L10n.string("account.generalDefault"),
                currency: .byn,
                spaceId: SpaceIDs.privateDefault,
                sortOrder: 0,
                symbolName: "banknote",
                includeInHome: true,
                isPrimary: true
            ))
            accounts = (try? context.fetch(FetchDescriptor<MoneyAccount>())) ?? accounts
        } else if let cash = accounts.first(where: { $0.id == AccountIDs.cashBYN }) {
            // Lightweight upgrade: seeded cash stays on Home until the user changes it.
            // Do not rewrite `cash.name` — existing installs keep «Наличные BYN» / custom names.
            if accounts.allSatisfy({ !$0.includeInHome }) {
                cash.includeInHome = true
            }
        }

        AccountCatalog.ensurePrimary(in: accounts)

        // Stamp legacy txs missing accountId onto primary (seeded cash by default).
        let primaryId = AccountCatalog.primaryId(in: accounts)
        let txs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        for tx in txs where tx.accountId.isEmpty {
            tx.accountId = primaryId
            if tx.spaceId.isEmpty { tx.spaceId = SpaceIDs.privateDefault }
        }

        migrateLegacyGoalProgressToPiggy(in: context, accounts: accounts)
    }

    /// One-shot: old goals treated progress as the full linked-account balance.
    /// Seed a History top-up + opening bump so progress and Home totals do not jump.
    private static func migrateLegacyGoalProgressToPiggy(
        in context: ModelContext,
        accounts: [MoneyAccount]
    ) {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: AccountLedger.goalPiggyMigrationFlagKey) else { return }
        defer { defaults.set(true, forKey: AccountLedger.goalPiggyMigrationFlagKey) }

        let goals = (try? context.fetch(FetchDescriptor<MoneyGoal>())) ?? []
        guard !goals.isEmpty else { return }
        let txs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        let seeds = AccountLedger.planGoalPiggyMigration(
            goals: goals,
            accounts: accounts,
            transactions: txs
        )
        guard !seeds.isEmpty else { return }
        _ = AccountLedger.applyGoalPiggyMigration(
            seeds: seeds,
            goals: goals,
            accounts: accounts
        ) { tx in
            context.insert(tx)
        }
        try? context.save()
    }

    /// Updates keywords / symbols for seeded defaults without wiping custom categories
    /// or user-renamed seed display names.
    static func refreshDefaultKeywords(in context: ModelContext) {
        let descriptor = FetchDescriptor<MoneyCategory>()
        let existing = (try? context.fetch(descriptor)) ?? []
        // First-wins: CloudKit may briefly hold duplicate business ids.
        var byId: [String: MoneyCategory] = [:]
        for cat in existing {
            if byId[cat.id] == nil {
                byId[cat.id] = cat
            }
        }

        for (index, item) in defaults.enumerated() {
            if let cat = byId[item.id] {
                if !cat.nameCustomized {
                    // Keep canonical stored labels for voice/matchers; UI uses Localizable.
                    cat.nameRu = item.nameRu
                    cat.nameEn = item.nameEn
                }
                // Preserve user edits to kind / keywords / color / symbol.
                if !cat.presentationCustomized {
                    cat.kind = item.kind
                    cat.keywords = item.keywords
                    cat.colorHex = item.colorHex
                    cat.symbolName = item.symbolName
                }
                cat.isDefault = true
                cat.seedKey = item.id
                cat.sortOrder = index
            } else {
                let created = makeCategory(from: item, sortOrder: index)
                context.insert(created)
                byId[item.id] = created
            }
        }
        try? context.save()
    }

    static func restoreDefaults(in context: ModelContext) {
        let descriptor = FetchDescriptor<MoneyCategory>()
        let all = (try? context.fetch(descriptor)) ?? []
        let keepIds = Set(defaults.map(\.id))
        for cat in all where cat.isDefault {
            context.delete(cat)
        }
        // Drop orphaned defaults no longer in the DeepSeek-aligned set (e.g. old shopping-only installs keep id).
        _ = keepIds
        for (index, item) in defaults.enumerated() {
            context.insert(makeCategory(from: item, sortOrder: index))
        }
        try? context.save()
        // Collapse CloudKit / multi-device duplicates after delete+reinsert.
        _ = LedgerDeduper.mergeDuplicates(in: context)
        try? context.save()
    }

    /// Seed presentation snapshot for edit-save detection (kind / keywords / color / symbol).
    static func seedPresentation(for id: String) -> (kind: CategoryKind, keywords: [String], colorHex: String, symbolName: String)? {
        guard let item = defaults.first(where: { $0.id == id }) else { return nil }
        return (item.kind, item.keywords, item.colorHex, item.symbolName)
    }

    private static func makeCategory(from item: DefaultCategory, sortOrder: Int) -> MoneyCategory {
        MoneyCategory(
            id: item.id,
            nameRu: item.nameRu,
            nameEn: item.nameEn,
            kind: item.kind,
            keywords: item.keywords,
            colorHex: item.colorHex,
            symbolName: item.symbolName,
            isDefault: true,
            sortOrder: sortOrder,
            seedKey: item.id,
            nameCustomized: false
        )
    }

    /// Synonym bank used for seeding defaults and for manual-category keyword suggestions.
    struct SynonymBank: Sendable {
        let id: String
        let nameRu: String
        let nameEn: String
        let kind: CategoryKind
        let keywords: [String]
        let colorHex: String
        let symbolName: String
    }

    static var synonymBanks: [SynonymBank] { defaults }

    private typealias DefaultCategory = SynonymBank

    /// DeepSeek-aligned expense grid (+ Beauty) and income helpers.
    /// Keyword lists mirrored by `scripts/voice-selftest.mjs`.
    private static let defaults: [DefaultCategory] = [
        .init(
            id: "housing",
            nameRu: "Жилье",
            nameEn: "Housing",
            kind: .expense,
            keywords: [
                "жилье", "housing", "аренда", "rent", "квартира",
                "apartment", "коммуналка", "utilities", "свет", "electricity",
                "вода", "water", "ипотека", "mortgage", "жкх", "газ",
                "интернет дома", "квартплата",
            ],
            colorHex: "8E8E93",
            symbolName: "house.fill"
        ),
        .init(
            id: "food",
            nameRu: "Еда",
            nameEn: "Food",
            kind: .expense,
            keywords: [
                "еда", "еды", "еду", "едой", "food",
                "кофе", "coffee", "кофейн", "кофейня", "кофейню", "каффе",
                "кава", "каву", "kawa", "kawę", "kawe", "kaffee",
                "обед", "lunch", "ужин", "dinner",
                "завтрак", "breakfast", "ресторан", "restaurant", "кафе", "cafe",
                "продукт", "продукты", "продуктов", "grocery", "groceries", "пицца", "pizza",
                "бургер", "burger", "снек", "snack", "столовая", "супермаркет",
                "supermarket", "макдональдс", "mcdonalds", "картошк", "огурц",
                "хлеб", "хлеба", "хлебу", "bread",
                "молоко", "молока", "milk", "малако",
                "гарнир", "доставка еды", "доставку еды",
                "delivery", "food delivery", "food order", "заказ еды",
                "магазин", "покупк",
                "поесть", "поел", "поела", "пообедал", "пообедала", "поужинал", "поужинала",
                "пятерочка", "магнит", "евроопт", "соседи", "green", "простор",
                "кафе", "ресторан", "доставка",
            ],
            colorHex: "8E8E93",
            symbolName: "fork.knife"
        ),
        .init(
            id: "transport",
            nameRu: "Транспорт",
            nameEn: "Transport",
            kind: .expense,
            keywords: [
                "транспорт", "transport", "такси", "taxi", "метро", "metro", "subway",
                "автобус", "bus", "бензин", "gas", "fuel", "топливо", "заправка",
                "заправил", "заправила", "заправ", "машину", "машина",
                "азс", "azs", "gas station", "petrol", "diesel", "дизель",
                "uber", "яндекс такси", "яндекс го", "яндекс go", "yandex go", "yandex taxi",
                "парковка", "parking", "поезд", "train",
                "трамвай", "tram", "самокат", "scooter", "каршеринг", "carshare", "carsharing",
                "проезд", "fare",
                "билет", "билеты", "билета", "ticket", "tickets",
                "мотоцикл", "мотоциклы", "мотоцикла", "motorcycle", "motorbike",
            ],
            colorHex: "8E8E93",
            symbolName: "car.fill"
        ),
        .init(
            id: "health",
            nameRu: "Здоровье",
            nameEn: "Health",
            kind: .expense,
            keywords: [
                "здоровье", "health", "аптека", "pharmacy", "врач", "doctor",
                "медицина", "medicine", "спорт", "gym", "фитнес", "fitness",
                "таблетки", "больница", "hospital", "стоматолог", "dentist",
            ],
            colorHex: "8E8E93",
            symbolName: "heart.fill"
        ),
        // Kept id `shopping` so existing installs refresh in place → Одежда.
        .init(
            id: "shopping",
            nameRu: "Одежда",
            nameEn: "Clothing",
            kind: .expense,
            keywords: [
                "одежда", "clothing", "clothes", "обувь", "shoes", "куртка",
                "джинсы", "магазин одежды", "wildberries", "wb", "ozon",
                "вайлдберриз", "вайлдбериз", "озон", "маркетплейс", "маркетплейсы",
                "вещи", "покупки одежды", "шопинг", "покупки",
            ],
            colorHex: "8E8E93",
            symbolName: "tshirt.fill"
        ),
        .init(
            id: "entertainment",
            nameRu: "Развлечения",
            nameEn: "Entertainment",
            kind: .expense,
            keywords: [
                "развлечения", "entertainment", "кино", "кинотеатр", "cinema",
                "movie", "movies", "театр", "theater", "theatre", "игры", "games",
                "концерт", "concert", "клуб", "club", "бар", "bar", "bowling", "хобби",
            ],
            colorHex: "8E8E93",
            symbolName: "film.fill"
        ),
        .init(
            id: "subscriptions",
            nameRu: "Подписки",
            nameEn: "Subscriptions",
            kind: .expense,
            keywords: [
                "подписк", "подписка", "подписку", "подписки", "subscription", "subscriptions",
                "программа", "программу", "программе",
                "netflix", "spotify",
                "яндекс music", "yandex music", "яндекс музык", "яндекс plus", "яндекс плюс",
                "yandex plus", "apple music",
                "эпл мьюзик", "эппл мьюзик", "эпл music",
                "youtube premium", "youtube music", "ютюб премиум", "ютуб премиум",
            ],
            colorHex: "8E8E93",
            symbolName: "rectangle.stack.fill.badge.plus"
        ),
        .init(
            id: "telecom",
            nameRu: "Связь и техника",
            nameEn: "Tech & Comms",
            kind: .expense,
            keywords: [
                "связь", "телефон", "phone", "мобильн", "mobile", "тариф",
                "интернет", "wifi", "роутер", "техник", "техника", "электроник",
                "гаджет", "gadget",
                "закинул на телефон", "пополнил телефон", "sim", "сим",
                "apple", "samsung", "ноутбук", "laptop", "наушники",
                "мтс", "а1", "life", "лайф",
            ],
            colorHex: "8E8E93",
            symbolName: "iphone"
        ),
        .init(
            id: "beauty",
            nameRu: "Красота",
            nameEn: "Beauty",
            kind: .expense,
            keywords: [
                "красота", "beauty", "косметика", "cosmetics", "макияж", "makeup",
                "помада", "lipstick", "крем", "cream", "шампунь", "shampoo",
                "маникюр", "manicure", "педикюр", "pedicure", "салон", "salon",
                "парикмахер", "hairdresser", "стрижка", "haircut", "парфюм",
                "perfume", "духи", "ногти", "nails", "spa", "барбер", "барбершоп",
            ],
            colorHex: "AEAEB2",
            symbolName: "sparkles"
        ),
        .init(
            id: "gifts",
            nameRu: "Подарки",
            nameEn: "Gifts",
            kind: .both,
            keywords: [
                "подарок", "gift", "подарки", "gifts", "день рождения", "birthday",
            ],
            colorHex: "8E8E93",
            symbolName: "gift.fill"
        ),
        .init(
            id: "pets",
            nameRu: "Питомцы",
            nameEn: "Pets",
            kind: .expense,
            keywords: [
                "питомцы", "питомец", "pets", "pet", "кот", "кошка", "собака",
                "корм", "ветклиника", "вет", "зоомагазин", "гадуны",
            ],
            colorHex: "AEAEB2",
            symbolName: "pawprint.fill"
        ),
        .init(
            id: "education",
            nameRu: "Образование",
            nameEn: "Education",
            kind: .expense,
            keywords: [
                "образование", "education", "школа", "school", "дети", "kids",
                "кружок", "репетитор", "tutor", "детский сад", "университет", "курс",
            ],
            colorHex: "AEAEB2",
            symbolName: "book.fill"
        ),
        .init(
            id: "savings",
            nameRu: "Накопления",
            nameEn: "Savings",
            kind: .expense,
            keywords: [
                "накопления", "savings", "отложил", "отложить", "копилк",
                "вклад", "deposit", "кредит", "credit", "ипотечный платеж",
            ],
            colorHex: "8E8E93",
            symbolName: "banknote.fill"
        ),
        .init(
            id: "other-expense",
            nameRu: "Другое",
            nameEn: "Other",
            kind: .expense,
            keywords: [
                "другое", "other", "разное", "misc", "прочее",
                "игрушк", "toys", "toy", "цвет", "flowers", "flower",
                "чаевые", "tip", "tips",
            ],
            colorHex: "8E8E93",
            symbolName: "circle.fill"
        ),
        .init(
            id: "salary",
            nameRu: "Зарплата",
            nameEn: "Salary",
            kind: .income,
            keywords: [
                "зарплата", "зарплату", "зарплаты", "зарплатой", "salary", "зп",
                "оклад", "wage", "paycheck", "аванс", "payroll",
            ],
            colorHex: "8E8E93",
            symbolName: "briefcase.fill"
        ),
        .init(
            id: "freelance",
            nameRu: "Фриланс",
            nameEn: "Freelance",
            kind: .income,
            keywords: [
                "фриланс", "freelance", "проект", "project", "клиент", "client",
                "заказчик", "contract",
            ],
            colorHex: "8E8E93",
            symbolName: "laptopcomputer"
        ),
        .init(
            id: "other-income",
            nameRu: "Прочий доход",
            nameEn: "Other income",
            kind: .income,
            keywords: [
                // Keep «перевод»/transfer out — bank transfers must not silent-autosave as income.
                "доход", "income", "возврат", "refund",
            ],
            colorHex: "8E8E93",
            symbolName: "creditcard.fill"
        ),
    ]
}
