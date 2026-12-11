import Foundation

/// Stable seed keys + localized display names for built-in categories.
/// UI should prefer Localizable.strings (`category.seed.<id>`); this table is the
/// Shared/Watch/Widget fallback and the source of truth for migration aliases.
enum SharedCategoryLocalization {
    struct SeedNames: Sendable, Hashable {
        var ru: String
        var en: String
        var be: String
        /// Historical / short labels that still count as the same seed (not a user rename).
        var aliases: [String]
        var symbolName: String
    }

    /// Canonical seed ids (same as SwiftData business `id` for defaults).
    static let seedKeys: [String] = [
        "housing", "food", "transport", "health", "shopping", "entertainment",
        "subscriptions", "telecom", "beauty", "gifts", "pets", "education",
        "savings", "other-expense", "salary", "freelance", "other-income",
    ]

    static let catalog: [String: SeedNames] = [
        "housing": .init(
            ru: "Жилье", en: "Housing", be: "Жылле",
            aliases: ["жилье", "жильё", "housing", "жылле"],
            symbolName: "house.fill"
        ),
        "food": .init(
            ru: "Еда", en: "Food", be: "Ежа",
            aliases: ["еда", "food", "ежа", "продукты", "прадукты", "groceries", "grocery"],
            symbolName: "fork.knife"
        ),
        "transport": .init(
            ru: "Транспорт", en: "Transport", be: "Транспарт",
            aliases: ["транспорт", "transport", "транспарт"],
            symbolName: "car.fill"
        ),
        "health": .init(
            ru: "Здоровье", en: "Health", be: "Здароуе",
            aliases: ["здоровье", "здоровьё", "health", "здароуе", "здароўе"],
            symbolName: "heart.fill"
        ),
        "shopping": .init(
            ru: "Одежда", en: "Clothing", be: "Адзенне",
            aliases: [
                "одежда", "clothing", "clothes", "адзенне",
                "шопинг", "shopping", "покупки",
            ],
            symbolName: "tshirt.fill"
        ),
        "entertainment": .init(
            ru: "Развлечения", en: "Entertainment", be: "Забавы",
            aliases: ["развлечения", "entertainment", "забавы"],
            symbolName: "film.fill"
        ),
        "subscriptions": .init(
            ru: "Подписки", en: "Subscriptions", be: "Падпіскі",
            aliases: ["подписки", "subscriptions", "падпіскі", "подписка"],
            symbolName: "rectangle.stack.fill.badge.plus"
        ),
        "telecom": .init(
            ru: "Связь и техника", en: "Tech & Comms", be: "Сувязь і тэхніка",
            aliases: [
                "связь и техника", "tech & comms", "tech and comms",
                "сувязь і тэхніка", "связь", "tech", "техника",
            ],
            symbolName: "iphone"
        ),
        "beauty": .init(
            ru: "Красота", en: "Beauty", be: "Прыгажосць",
            aliases: ["красота", "beauty", "прыгажосць"],
            symbolName: "sparkles"
        ),
        "gifts": .init(
            ru: "Подарки", en: "Gifts", be: "Падарункі",
            aliases: ["подарки", "gifts", "падарункі", "подарок", "gift"],
            symbolName: "gift.fill"
        ),
        "pets": .init(
            ru: "Питомцы", en: "Pets", be: "Гадунцы",
            aliases: ["питомцы", "pets", "гадунцы", "питомец", "pet"],
            symbolName: "pawprint.fill"
        ),
        "education": .init(
            ru: "Образование", en: "Education", be: "Адукацыя",
            aliases: ["образование", "education", "адукацыя"],
            symbolName: "book.fill"
        ),
        "savings": .init(
            ru: "Накопления", en: "Savings", be: "Накапленні",
            aliases: ["накопления", "savings", "накапленні"],
            symbolName: "banknote.fill"
        ),
        "other-expense": .init(
            ru: "Другое", en: "Other", be: "Іншае",
            aliases: ["другое", "other", "іншае", "разное", "misc", "прочее"],
            symbolName: "circle.fill"
        ),
        "salary": .init(
            ru: "Зарплата", en: "Salary", be: "Заробак",
            aliases: ["зарплата", "salary", "зп", "заробак"],
            symbolName: "briefcase.fill"
        ),
        "freelance": .init(
            ru: "Фриланс", en: "Freelance", be: "Фрыланс",
            aliases: ["фриланс", "freelance", "фрыланс"],
            symbolName: "laptopcomputer"
        ),
        "other-income": .init(
            ru: "Прочий доход", en: "Other income", be: "Іншы даход",
            aliases: ["прочий доход", "other income", "іншы даход", "прочий", "income"],
            symbolName: "creditcard.fill"
        ),
    ]

    static func localizationKey(seedKey: String) -> String {
        "category.seed.\(seedKey)"
    }

    static func isSeedKey(_ key: String) -> Bool {
        catalog[key] != nil
    }

    /// Resolve UI language: `ru` / `be` / `en` (everything else → `en`).
    static func normalizeLanguageCode(_ raw: String?) -> String {
        let code = (raw ?? "en").lowercased()
        if code.hasPrefix("be") { return "be" }
        if code.hasPrefix("ru") { return "ru" }
        if code.hasPrefix("en") { return "en" }
        return "en"
    }

    static func name(seedKey: String, languageCode: String?) -> String? {
        guard let entry = catalog[seedKey] else { return nil }
        switch normalizeLanguageCode(languageCode) {
        case "ru": return entry.ru
        case "be": return entry.be
        default: return entry.en
        }
    }

    static func allKnownNames(for seedKey: String) -> Set<String> {
        guard let entry = catalog[seedKey] else { return [] }
        var names = Set(entry.aliases.map(normalizeLabel))
        names.insert(normalizeLabel(entry.ru))
        names.insert(normalizeLabel(entry.en))
        names.insert(normalizeLabel(entry.be))
        return names
    }

    /// True when stored RU/EN labels still look like the built-in seed (any known locale).
    static func matchesSeedLabels(seedKey: String, nameRu: String, nameEn: String) -> Bool {
        let known = allKnownNames(for: seedKey)
        guard !known.isEmpty else { return false }
        let ru = normalizeLabel(nameRu)
        let en = normalizeLabel(nameEn)
        let ruOk = ru.isEmpty || known.contains(ru)
        let enOk = en.isEmpty || known.contains(en)
        return ruOk && enOk && (!ru.isEmpty || !en.isEmpty)
    }

    /// Match a free-form label (+ optional symbol) to a seed key.
    static func resolveSeedKey(
        id: String?,
        nameRu: String,
        nameEn: String,
        symbolName: String = ""
    ) -> String? {
        if let id, isSeedKey(id) { return id }

        let candidates = [nameRu, nameEn].map(normalizeLabel).filter { !$0.isEmpty }
        for (key, entry) in catalog {
            let known = allKnownNames(for: key)
            if candidates.contains(where: { known.contains($0) }) {
                if symbolName.isEmpty || symbolName == entry.symbolName || symbolCompatible(symbolName, entry.symbolName) {
                    return key
                }
            }
        }

        // Symbol-only fallback for orphaned seed rows with blank/garbage names.
        if !symbolName.isEmpty {
            let hits = catalog.filter { $0.value.symbolName == symbolName }
            if hits.count == 1 { return hits.first?.key }
        }
        return nil
    }

    static func normalizeLabel(_ raw: String) -> String {
        var s = raw.lowercased()
        s = s.replacingOccurrences(of: "ё", with: "е")
        s = s.replacingOccurrences(of: "ў", with: "у")
        s = s.replacingOccurrences(of: "&", with: " and ")
        let mapped = s.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(mapped)
            .split(separator: " ")
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func symbolCompatible(_ a: String, _ b: String) -> Bool {
        // Older installs used banknote for salary; SeedData now uses briefcase.fill.
        let aliases: [Set<String>] = [
            ["banknote", "briefcase.fill", "banknote.fill"],
        ]
        for group in aliases where group.contains(a) && group.contains(b) {
            return true
        }
        return false
    }
}
