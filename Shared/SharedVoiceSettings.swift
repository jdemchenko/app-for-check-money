import Foundation

// SharedBareRubleCurrency lives in SyncModels.swift (Watch widgets decode snapshots
// without compiling the voice / lexicon stack).

// MARK: - Voice lexicon (data, not NLP logic)

/// Locale-tagged gazetteer. Editable JSON: `Shared/Lexicon/voice_lexicon.json`
/// (repo source of truth). Runtime uses the **embedded** copy below so phone and
/// WatchKit share the same lexicon without App Groups or a JSON Resources membership.
enum VoiceLexicon {
    struct Payload: Codable {
        var version: Int
        var paymentMethods: [PaymentMethod]
        var dayParts: [DayPart]
        var multiConjunctions: [String: [String]]
        var relativeDays: [RelativeDay]
        var costVerbs: [String: [String]]
        var slangAmounts: [SlangAmount]
        var speechFillers: [String: [String]]
        var ignorePhrases: [String: [String]]
        var tipAliases: [String: [String]]
        var semanticCategoryAliases: [SemanticAlias]
    }

    struct SemanticAlias: Codable {
        var preferredCategoryIds: [String]
        var aliases: [String: [String]]
    }

    struct PaymentMethod: Codable {
        var id: String
        var aliases: [String: [String]]
    }

    struct DayPart: Codable {
        var id: String
        var aliases: [String: [String]]
    }

    struct RelativeDay: Codable {
        var offset: Int
        var aliases: [String: [String]]
    }

    struct SlangAmount: Codable {
        var value: Double
        var aliases: [String: [String]]
    }

    /// Keep in sync with `Shared/Lexicon/voice_lexicon.json`.
    private static let embeddedJSON = #"""
    {
      "version": 1,
      "paymentMethods": [
        {
          "id": "cash",
          "aliases": {
            "ru": ["наличными", "наличные", "наличкой", "наличка", "кэшем", "налик", "с наличных"],
            "en": ["cash", "in cash"],
            "be": ["наличыми", "наличныя", "наличкай"]
          }
        },
        {
          "id": "card",
          "aliases": {
            "ru": ["с карты", "картой", "карта", "с кредитки", "кредитка", "с дебетовой", "дебетовая", "с основного счета"],
            "en": ["by card", "card", "credit card", "debit card"],
            "be": ["з карты", "картай", "з крэдыткі"]
          }
        }
      ],
      "dayParts": [
        { "id": "morning", "aliases": { "ru": ["утром", "с утра"], "en": ["in the morning", "morning"], "be": ["раніцай"] } },
        { "id": "afternoon", "aliases": { "ru": ["днем", "днём"], "en": ["in the afternoon", "afternoon", "at noon"], "be": ["днём"] } },
        { "id": "evening", "aliases": { "ru": ["вечером", "к вечеру"], "en": ["in the evening", "evening"], "be": ["вечарам"] } },
        { "id": "night", "aliases": { "ru": ["ночью"], "en": ["at night", "night"], "be": ["ноччу"] } }
      ],
      "multiConjunctions": {
        "ru": ["и", "плюс", "также", "еще", "ещё"],
        "en": ["and", "plus"],
        "be": ["і", "плюс"]
      },
      "relativeDays": [
        { "offset": -3, "aliases": { "ru": ["три дня назад"], "en": ["three days ago"], "be": ["тры дні таму"] } },
        { "offset": -7, "aliases": { "ru": ["неделю назад", "на прошлой неделе"], "en": ["a week ago", "last week"], "be": ["тыдзень таму"] } },
        { "offset": -30, "aliases": { "ru": ["месяц назад"], "en": ["a month ago"], "be": ["месяц таму"] } }
      ],
      "costVerbs": {
        "ru": ["ушло", "ушли", "стоило", "стоил", "стоили", "стоит"],
        "en": ["cost", "costs"],
        "be": ["пайшло", "каштавала"]
      },
      "slangAmounts": [
        { "value": 2, "aliases": { "ru": ["двушка", "двойка"], "en": ["a couple bucks"], "be": ["двушка"] } },
        { "value": 5, "aliases": { "ru": ["пятак", "пятерка"], "en": ["fiver"], "be": ["пятак"] } },
        { "value": 10, "aliases": { "ru": ["десятка"], "en": ["tenner"], "be": ["десятка"] } },
        { "value": 25, "aliases": { "ru": ["четвертак"], "en": [], "be": [] } },
        { "value": 50, "aliases": { "ru": ["полтинник"], "en": [], "be": ["паўціннік"] } },
        { "value": 100, "aliases": { "ru": ["сотка", "сотня"], "en": ["a hundred"], "be": ["сотка"] } },
        { "value": 1000, "aliases": { "ru": ["тыща", "косарь", "штука", "тысяча"], "en": ["grand"], "be": ["тышча"] } }
      ],
      "speechFillers": {
        "ru": ["ну", "короче", "типа", "эээ", "эм", "слушай", "привет", "так", "вот", "как бы", "в общем", "короче говоря"],
        "en": ["um", "uh", "like", "you know", "so"],
        "be": ["ну", "карацей", "тыпу"]
      },
      "ignorePhrases": {
        "ru": ["сдачу не брал", "сдачу не брала", "без сдачи", "сдачи не надо", "округли"],
        "en": ["keep the change", "no change"],
        "be": ["рэшту не браў"]
      },
      "tipAliases": {
        "ru": ["чаевые", "чаевых", "на чай", "типс"],
        "en": ["tip", "tips", "gratuity"],
        "be": ["чайвыя"]
      },
      "semanticCategoryAliases": [
        {
          "preferredCategoryIds": ["food"],
          "aliases": {
            "ru": ["кафе", "кава", "евроопт", "соседи", "green", "простор", "пятерочка", "магнит", "доставка"],
            "en": ["cafe", "coffee shop", "groceries"],
            "be": ["кава", "каву", "кавы", "прадукты", "прадуктаў", "ежа", "хлеб", "малако", "малака"]
          }
        },
        {
          "preferredCategoryIds": ["shopping"],
          "aliases": {
            "ru": ["маркетплейс", "маркетплейсы", "вайлдберриз", "вайлдбериз", "вб", "озон", "покупки"],
            "en": ["marketplace", "wildberries", "ozon"],
            "be": ["маркетплейс"]
          }
        },
        {
          "preferredCategoryIds": ["housing"],
          "aliases": {
            "ru": ["жкх", "коммуналка", "коммунальные"],
            "en": ["utilities"],
            "be": ["жкг"]
          }
        },
        {
          "preferredCategoryIds": ["telecom"],
          "aliases": {
            "ru": ["мтс", "а1", "life", "лайф", "связь"],
            "en": ["mobile plan", "carrier"],
            "be": ["мтс", "а1"]
          }
        },
        {
          "preferredCategoryIds": ["transport"],
          "aliases": {
            "ru": ["яндекс го", "яндекс go", "yandex go", "каршеринг"],
            "en": ["yandex go", "rideshare"],
            "be": ["яндекс го", "праезд", "аўтобус", "таксі"]
          }
        },
        {
          "preferredCategoryIds": ["pets"],
          "aliases": {
            "ru": ["питомцы", "корм для кота", "корм для собаки", "ветклиника", "зоомагазин"],
            "en": ["pets", "pet food", "vet"],
            "be": ["гадуны"]
          }
        },
        {
          "preferredCategoryIds": ["education"],
          "aliases": {
            "ru": ["дети", "школа", "кружок", "образование", "репетитор", "детский сад"],
            "en": ["kids", "school", "education", "tutor"],
            "be": ["дзеці", "школа"]
          }
        },
        {
          "preferredCategoryIds": ["food", "other-expense"],
          "aliases": {
            "ru": ["чаевые", "на чай"],
            "en": ["tip", "tips"],
            "be": ["чайвыя"]
          }
        }
      ]
    }
    """#

    static let shared: Payload = {
        let data = Data(embeddedJSON.utf8)
        do {
            return try JSONDecoder().decode(Payload.self, from: data)
        } catch {
            assertionFailure("VoiceLexicon decode failed: \(error)")
            return Payload(
                version: 0,
                paymentMethods: [],
                dayParts: [],
                multiConjunctions: [:],
                relativeDays: [],
                costVerbs: [:],
                slangAmounts: [],
                speechFillers: [:],
                ignorePhrases: [:],
                tipAliases: [:],
                semanticCategoryAliases: []
            )
        }
    }()

    static var paymentAliasMap: [String: String] {
        var map: [String: String] = [:]
        for method in shared.paymentMethods {
            for aliases in method.aliases.values {
                for alias in aliases {
                    let key = TextNormalizer.normalize(alias)
                    if !key.isEmpty { map[key] = method.id }
                }
            }
        }
        return map
    }

    static func dayPartId(in text: String) -> String? {
        let normalized = " " + TextNormalizer.normalize(text) + " "
        guard normalized.count > 2 else { return nil }
        // Longer aliases first so «с утра» beats «утра».
        var best: (id: String, len: Int)?
        for part in shared.dayParts {
            for aliases in part.aliases.values {
                for alias in aliases {
                    let a = TextNormalizer.normalize(alias)
                    guard a.count >= 3 else { continue }
                    if normalized.contains(" " + a + " ") || normalized.contains(" " + a)
                        || normalized.contains(a + " ") {
                        if best == nil || a.count > best!.len {
                            best = (part.id, a.count)
                        }
                    }
                }
            }
        }
        return best?.id
    }

    /// «день назад» / «два дня назад» / «3 дней назад» — N is a day count, never money.
    private static let daysAgoSpelled: [String: Int] = [
        "один": 1, "одна": 1, "два": 2, "две": 2, "три": 3, "четыре": 4,
        "пять": 5, "шесть": 6, "семь": 7, "восемь": 8, "девять": 9, "десять": 10,
        "одиннадцать": 11, "двенадцать": 12, "тринадцать": 13, "четырнадцать": 14,
        "пятнадцать": 15, "шестнадцать": 16, "семнадцать": 17, "восемнадцать": 18,
        "девятнадцать": 19, "двадцать": 20,
    ]

    static let daysAgoCountAlt: String = (
        ["\\d{1,2}"] + daysAgoSpelled.keys.sorted { $0.count > $1.count }
    ).joined(separator: "|")

    /// Shared «N дня/дней назад» / «день назад» pattern (parser split + amount strip).
    static let daysAgoPattern =
        #"(?:день\s+назад|(?:"# + daysAgoCountAlt + #")\s+(?:день|дня|дней)\s+назад)"#

    private static let daysAgoRegex = try! NSRegularExpression(
        pattern: #"(?i)(?<![0-9A-Za-zА-Яа-яЁёіў])"# + daysAgoPattern
            + #"(?![0-9A-Za-zА-Яа-яЁёіў])"#,
        options: []
    )

    private static func daysAgoCount(from match: String) -> Int? {
        let normalized = TextNormalizer.normalize(match)
        if normalized.hasPrefix("день назад") { return 1 }
        let tokens = normalized.split(separator: " ").map(String.init)
        guard let first = tokens.first else { return nil }
        if let digits = Int(first), (1...31).contains(digits) { return digits }
        if let spelled = daysAgoSpelled[first] { return spelled }
        return nil
    }

    static func relativeDayOffset(in text: String) -> Int? {
        let normalized = TextNormalizer.normalize(text)
        var best: (offset: Int, len: Int, location: Int)?
        for row in shared.relativeDays {
            for aliases in row.aliases.values {
                for alias in aliases {
                    let a = TextNormalizer.normalize(alias)
                    guard !a.isEmpty, let range = normalized.range(of: a) else { continue }
                    let location = normalized.distance(from: normalized.startIndex, to: range.lowerBound)
                    if best == nil
                        || location < best!.location
                        || (location == best!.location && a.count > best!.len) {
                        best = (row.offset, a.count, location)
                    }
                }
            }
        }
        let range = NSRange(text.startIndex..., in: text)
        if let match = daysAgoRegex.firstMatch(in: text, options: [], range: range),
           let swift = Range(match.range, in: text),
           let count = daysAgoCount(from: String(text[swift])) {
            let location = text.distance(from: text.startIndex, to: swift.lowerBound)
            if best == nil || location < best!.location {
                best = (-count, match.range.length, location)
            }
        }
        return best?.offset
    }

    static func containsCostVerb(in text: String) -> Bool {
        let normalized = TextNormalizer.normalize(text)
        for aliases in shared.costVerbs.values {
            for alias in aliases {
                let a = TextNormalizer.normalize(alias)
                if !a.isEmpty, normalized.contains(a) { return true }
            }
        }
        return false
    }

    /// Standalone slang amount token → value (полтинник → 50).
    static func slangAmount(in text: String) -> Double? {
        let normalized = TextNormalizer.normalize(text)
        let tokens = Set(normalized.split(separator: " ").map(String.init))
        var best: Double?
        for row in shared.slangAmounts {
            for aliases in row.aliases.values {
                for alias in aliases {
                    let a = TextNormalizer.normalize(alias)
                    guard !a.isEmpty else { continue }
                    if tokens.contains(a) || normalized == a {
                        if best == nil || row.value > best! { best = row.value }
                    }
                }
            }
        }
        return best
    }

    static func stripIgnorePhrases(_ text: String) -> String {
        var working = text
        for aliases in shared.ignorePhrases.values {
            for phrase in aliases.sorted(by: { $0.count > $1.count }) {
                let escaped = NSRegularExpression.escapedPattern(for: phrase)
                working = working.replacingOccurrences(
                    of: #"(?i)(?<![0-9A-Za-zА-Яа-яЁёіў])\#(escaped)(?![0-9A-Za-zА-Яа-яЁёіў])"#,
                    with: " ",
                    options: .regularExpression
                )
            }
        }
        return working.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Remove «три дня назад» / «два дня назад» / «3 дня назад» before amount parse.
    static func stripRelativeDayPhrases(_ text: String) -> String {
        var working = text
        var phrases: [String] = []
        for row in shared.relativeDays {
            for aliases in row.aliases.values {
                phrases.append(contentsOf: aliases)
            }
        }
        for phrase in phrases.sorted(by: { $0.count > $1.count }) {
            let escaped = NSRegularExpression.escapedPattern(for: phrase)
            working = working.replacingOccurrences(
                of: #"(?i)(?<![0-9A-Za-zА-Яа-яЁёіў])\#(escaped)(?![0-9A-Za-zА-Яа-яЁёіў])"#,
                with: " ",
                options: .regularExpression
            )
        }
        let full = NSRange(working.startIndex..., in: working)
        working = daysAgoRegex.stringByReplacingMatches(
            in: working, options: [], range: full, withTemplate: " "
        )
        return working.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func stripSpeechFillers(_ text: String) -> String {
        var working = text
        var fillers: [String] = []
        for aliases in shared.speechFillers.values {
            fillers.append(contentsOf: aliases)
        }
        for phrase in fillers.sorted(by: { $0.count > $1.count }) {
            let escaped = NSRegularExpression.escapedPattern(for: phrase)
            working = working.replacingOccurrences(
                of: #"(?i)(?<![0-9A-Za-zА-Яа-яЁёіў])\#(escaped)(?![0-9A-Za-zА-Яа-яЁёіў])"#,
                with: " ",
                options: .regularExpression
            )
        }
        return working.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func containsTipAlias(in text: String) -> Bool {
        let normalized = TextNormalizer.normalize(text)
        for aliases in shared.tipAliases.values {
            for alias in aliases {
                let a = TextNormalizer.normalize(alias)
                if !a.isEmpty, normalized.contains(a) { return true }
            }
        }
        return false
    }

    /// Detect cash/card payment cue; returns lexicon id.
    static func paymentMethodId(in text: String) -> String? {
        let normalized = TextNormalizer.normalize(text)
        // Longer aliases first.
        let pairs = paymentAliasMap.sorted { $0.key.count > $1.key.count }
        for (alias, id) in pairs {
            if normalized == alias || normalized.contains(" \(alias) ")
                || normalized.hasPrefix(alias + " ")
                || normalized.hasSuffix(" " + alias)
                || normalized.contains(alias) && alias.count >= 5 {
                return id
            }
        }
        return nil
    }

    /// Map phrase tokens to an **existing** category id (never invents ids).
    /// Prefers the first preferredCategoryIds entry that is present in `categories`.
    static func semanticCategoryId(
        in text: String,
        categories: [SharedCategoryDTO],
        preferredTypeRaw: String? = nil
    ) -> String? {
        let allowed = Set(categories.map(\.id))
        let typed: Set<String> = {
            guard let preferredTypeRaw else { return allowed }
            return Set(categories.filter { $0.matchesType(preferredTypeRaw) }.map(\.id))
        }()
        let normalized = TextNormalizer.normalize(text)
        guard !normalized.isEmpty else { return nil }

        var best: (id: String, len: Int)?
        for row in shared.semanticCategoryAliases {
            let existingPreferred = row.preferredCategoryIds.filter { typed.contains($0) || allowed.contains($0) }
            let pick = existingPreferred.first { typed.contains($0) } ?? existingPreferred.first
            guard let categoryId = pick, allowed.contains(categoryId) else { continue }
            if let preferredTypeRaw,
               let cat = categories.first(where: { $0.id == categoryId }),
               !cat.matchesType(preferredTypeRaw) {
                continue
            }
            for aliases in row.aliases.values {
                for alias in aliases {
                    let a = TextNormalizer.normalize(alias)
                    guard a.count >= 2 else { continue }
                    if normalized == a
                        || normalized.contains(" " + a + " ")
                        || normalized.hasPrefix(a + " ")
                        || normalized.hasSuffix(" " + a)
                        || (a.count >= 4 && normalized.contains(a)) {
                        if best == nil || a.count > best!.len {
                            best = (categoryId, a.count)
                        }
                    }
                }
            }
        }
        return best?.id
    }
}
