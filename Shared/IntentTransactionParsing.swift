import Foundation

/// Parses Wallet / Shortcuts Transaction fields for `RecordExpenseIntent`.
///
/// Shortcuts often stringifies Transaction «Amount» as currency text
/// (`"17,00 Br"`, `"$3.00"`, `"3,50 €"`) rather than a bare Double.
/// A Double App Intent parameter cannot bind that value, so Shortcuts shows
/// `requestValueDialog` ("What amount?") even when the automation mapped Amount.
enum IntentTransactionParsing {
    /// Amount + optional currency hint from one Shortcuts / Wallet token.
    struct ParsedAmount: Equatable {
        var value: Double
        var currencyHint: String?
    }

    /// Accepts plain numbers, locale decimals, and currency-formatted Wallet strings.
    static func parseAmount(_ raw: String) -> ParsedAmount? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let currencyHint = detectCurrencyCode(in: trimmed)

        if let direct = parseNumericLiteral(trimmed) {
            return ParsedAmount(value: round2(direct), currencyHint: currencyHint)
        }

        // Strip currency letters / symbols, keep digits, separators, minus.
        var cleaned = trimmed
        cleaned = cleaned.replacingOccurrences(of: "\u{00a0}", with: " ")
        cleaned = cleaned.replacingOccurrences(of: "\u{202f}", with: " ")
        if let regex = try? NSRegularExpression(
            pattern: #"(?i)(?:BYN|BYR|USD|EUR|GBP|RUB|RUR|Br\b|бел(?:\.?\s*руб)?|руб(?:л(?:ей|я|ь)?)?|р\.?|dollars?|euros?|pounds?|фунт(?:ов|а|ы)?)"#,
            options: []
        ) {
            let range = NSRange(cleaned.startIndex..., in: cleaned)
            cleaned = regex.stringByReplacingMatches(in: cleaned, options: [], range: range, withTemplate: " ")
        }
        for symbol in ["$", "€", "£", "₽", "¥"] {
            cleaned = cleaned.replacingOccurrences(of: symbol, with: " ")
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)

        if let value = parseNumericLiteral(cleaned) {
            return ParsedAmount(value: round2(value), currencyHint: currencyHint)
        }
        return nil
    }

    /// ISO-ish code or Wallet symbol → lowercase intent case id (`byn`, `usd`, …).
    static func detectCurrencyCode(in raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()

        if lower.contains("byn") || lower.contains("byr") || lower.contains("бел") {
            return "byn"
        }
        // Plain "Br" / "BR" as Belarusian ruble label (Wallet / CheckMoney).
        if let br = try? NSRegularExpression(pattern: #"(?i)(?<![a-z])br(?![a-z])"#),
           br.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text)) != nil {
            return "byn"
        }
        // Explicit RF / ₽ / RUB → rub. Bare «руб»/«р» follow Settings (usually BYN).
        if text.contains("₽") || lower.contains("rur") || lower.contains("рф")
            || lower.contains("российск") || lower.contains("русск") {
            return "rub"
        }
        if lower.contains("rub") {
            // Word "ruble(s)" without Belarusian qualifier → rub; bare ISO "rub" too.
            if lower.contains("ruble") || lower.range(of: #"(?<![a-z])rub(?![a-z])"#, options: .regularExpression) != nil {
                return "rub"
            }
        }
        if lower.contains("руб") {
            return SharedBareRubleCurrency.current.rawValue == "rub" ? "rub" : "byn"
        }
        if text.contains("$") || lower.contains("usd") || lower.contains("dollar") {
            return "usd"
        }
        if text.contains("€") || lower.contains("eur") || lower.contains("euro") {
            return "eur"
        }
        if text.contains("£") || lower.contains("gbp") || lower.contains("pound") || lower.contains("фунт") {
            return "gbp"
        }

        // Bare ISO token.
        let token = lower.trimmingCharacters(in: .whitespacesAndNewlines)
        switch token {
        case "byn", "br": return "byn"
        case "rub", "rur", "р", "руб": return "rub"
        case "usd", "$": return "usd"
        case "eur", "€": return "eur"
        case "gbp", "£": return "gbp"
        default: return nil
        }
    }

    /// Normalize Shortcuts / Wallet currency field (`BYN`, `byn`, `Br`, empty).
    static func normalizeCurrencyCode(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let detected = detectCurrencyCode(in: trimmed) {
            return detected
        }
        let code = trimmed.lowercased()
        switch code {
        case "byn", "rub", "usd", "eur", "gbp": return code
        default: return nil
        }
    }

    // MARK: - Merchant / card / date

    /// Currency slot got Transaction text instead of a code: anything longer than a code/symbol,
    /// or a short word that is not a currency (`Алми`, `Mila`). Empty → false.
    static func currencyFieldHoldsText(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.count > 4 { return true }
        return normalizeCurrencyCode(trimmed) == nil
    }

    /// Merchant text plus card text recovered from Shortcuts fields that may sit in the wrong slots.
    struct ResolvedParty: Equatable {
        var merchant: String
        var card: String
    }

    /// Wallet card / pass display names (`Mastercard Virtual`, `Visa •• 1234`) are never merchants.
    static func looksLikeCardLabel(_ raw: String, cardField: String = "", accountNames: [String] = []) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        let norm = foldForCompare(text)
        let cardNorm = foldForCompare(cardField)
        if !cardNorm.isEmpty, norm == cardNorm { return true }
        if accountNames.contains(where: { !foldForCompare($0).isEmpty && foldForCompare($0) == norm }) {
            return true
        }
        let pattern = #"(?i)(?<![\p{L}])(mastercard|master card|visa|maestro|belcard|белкарт|amex|american express|unionpay|union pay|apple card|apple cash|virtual card|виртуальн\p{L}*)(?![\p{L}])|•{2,}|\*{2,}|(?<![\p{L}])card(?![\p{L}])|(?<![\p{L}])(карта|карточка|картка)(?![\p{L}])"#
        if let re = try? NSRegularExpression(pattern: pattern),
           re.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text)) != nil {
            return true
        }
        return false
    }

    /// Picks the merchant from `merchant`, else from text that landed in another slot
    /// (whole Transaction in Currency). Card labels found in Merchant move to `card`.
    static func resolveParty(
        merchant: String,
        misplaced: [String],
        card: String,
        accountNames: [String] = []
    ) -> ResolvedParty {
        var cardOut = card.trimmingCharacters(in: .whitespacesAndNewlines)
        let merchantTrim = merchant.trimmingCharacters(in: .whitespacesAndNewlines)

        if let clean = merchantCandidate(merchantTrim, cardField: cardOut, accountNames: accountNames) {
            return ResolvedParty(merchant: clean, card: cardOut)
        }
        if !merchantTrim.isEmpty, cardOut.isEmpty,
           looksLikeCardLabel(merchantTrim, accountNames: accountNames) {
            cardOut = merchantTrim
        }
        for raw in misplaced {
            if let clean = merchantCandidate(raw, cardField: cardOut, accountNames: accountNames) {
                return ResolvedParty(merchant: clean, card: cardOut)
            }
        }
        return ResolvedParty(merchant: "", card: cardOut)
    }

    /// Transaction date when plausible; otherwise `now` (future or older than 60 days).
    static func resolveDate(_ date: Date?, now: Date = Date()) -> Date {
        guard let date else { return now }
        if date > now.addingTimeInterval(10 * 60) { return now }
        if date < now.addingTimeInterval(-60 * 24 * 60 * 60) { return now }
        return date
    }

    /// Category used when merchant text matches nothing: «Other», never an arbitrary first row.
    static let fallbackExpenseCategoryId = "other-expense"

    /// Seeded category for groceries (named «Еда» / Food; keywords include «продукты»).
    static let groceryFallbackCategoryId = "food"

    /// User category names that mean groceries; preferred over `food` when present.
    static let groceryCategoryNames: Set<String> = [
        "продукты", "прадукты", "groceries", "grocery", "супермаркет", "supermarket",
    ]

    /// Grocery chains (BY / RU / EU / US), normalized: lowercase, «ё» → «е», latin and cyrillic.
    /// Matched as whole words; trailing digits allowed (`EVROOPT123`, `Green•45`).
    static let groceryChains: [String] = [
        "евроопт", "evroopt", "euroopt", "eurooopt", "е доставка", "edostavka", "e dostavka",
        "гиппо", "hippo", "gippo", "соседи", "sosedi", "алми", "almi", "санта", "santa",
        "белмаркет", "belmarket", "виталюр", "vitalur", "vitalyur", "копеечка", "kopeechka",
        "грин", "green", "простор", "prostor", "радзивилловский", "радзівілаўскі",
        "radzivillovskiy", "radzivillovsky", "radzivilovsky", "корона", "korona",
        "табрис", "tabris", "мила", "mila", "рублевский", "rublevskiy", "rublevsky",
        "доброном", "dobronom", "белкоопсоюз", "belkoopsoyuz", "mart inn", "март инн",
        "магнит", "magnit", "пятерочка", "pyaterochka", "5ka", "перекресток", "perekrestok",
        "лента", "lenta", "ашан", "auchan", "ashan", "дикси", "dixy", "вкусвилл", "vkusvill",
        "глобус", "globus", "spar", "спар", "eurospar", "евроспар", "lidl", "лидл",
        "aldi", "альди", "carrefour", "карфур", "walmart", "tesco", "kaufland", "rewe",
        "edeka", "netto", "penny", "billa", "biedronka", "maxima", "максима", "rimi",
        "costco", "kroger", "whole foods", "trader joe", "sainsbury", "asda", "albert heijn",
    ]

    /// Wallet merchant text is a known grocery chain (ignores case, «ё», «•», `*`, punctuation).
    static func isGroceryMerchant(_ raw: String) -> Bool {
        let text = normalizeMerchant(raw)
        guard !text.isEmpty else { return false }
        for chain in groceryChains {
            let escaped = NSRegularExpression.escapedPattern(for: chain)
            let pattern = "(?<![\\p{L}\\p{N}])" + escaped + "(?![\\p{L}])"
            if let re = try? NSRegularExpression(pattern: pattern),
               re.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text)) != nil {
                return true
            }
        }
        return false
    }

    /// Grocery category id among `(id, display names)`: user «Продукты» / Groceries, else `food`.
    static func groceryCategoryId(in categories: [(id: String, names: [String])]) -> String? {
        if let named = categories.first(where: { cat in
            cat.names.contains { groceryCategoryNames.contains(normalizeMerchant($0)) }
        }) {
            return named.id
        }
        return categories.first { $0.id == groceryFallbackCategoryId }?.id
    }

    static func normalizeMerchant(_ raw: String) -> String {
        var s = raw.lowercased()
        s = s.replacingOccurrences(of: "ё", with: "е")
        let mapped = s.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(mapped)
            .split(separator: " ")
            .joined(separator: " ")
    }

    private static func merchantCandidate(_ raw: String, cardField: String, accountNames: [String]) -> String? {
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for line in lines {
            if looksLikeCardLabel(line, cardField: cardField, accountNames: accountNames) { continue }
            if normalizeCurrencyCode(line) != nil, letterCount(line) <= 3 { continue }
            if parseAmount(line) != nil, letterCount(stripCurrencyWords(line)) < 2 { continue }
            if letterCount(line) < 2 { continue }
            return line
        }
        return nil
    }

    private static func letterCount(_ s: String) -> Int {
        s.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
    }

    private static func stripCurrencyWords(_ s: String) -> String {
        guard let re = try? NSRegularExpression(
            pattern: #"(?i)(BYN|BYR|USD|EUR|GBP|RUB|RUR|Br\b|бел\.?|руб\.?|р\.)"#
        ) else { return s }
        return re.stringByReplacingMatches(
            in: s, options: [], range: NSRange(s.startIndex..., in: s), withTemplate: ""
        )
    }

    private static func foldForCompare(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    // MARK: - Number helpers

    private static func round2(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    /// Parses `3.00`, `3,00`, `1 234,56`, `1,234.56`, `17`.
    private static func parseNumericLiteral(_ raw: String) -> Double? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        s = s.replacingOccurrences(of: "\u{00a0}", with: "")
        s = s.replacingOccurrences(of: "\u{202f}", with: "")
        s = s.replacingOccurrences(of: " ", with: "")

        // Keep digits, separators, leading minus.
        let allowed = Set("0123456789.,-")
        s = String(s.filter { allowed.contains($0) })
        guard !s.isEmpty, s != "-", s != "." , s != "," else { return nil }

        let hasComma = s.contains(",")
        let hasDot = s.contains(".")
        if hasComma && hasDot {
            // Last separator is decimal; earlier are thousands.
            if let lastComma = s.lastIndex(of: ","), let lastDot = s.lastIndex(of: ".") {
                if lastComma > lastDot {
                    s = s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
                } else {
                    s = s.replacingOccurrences(of: ",", with: "")
                }
            }
        } else if hasComma {
            // `17,00` or `1.234` style — treat comma as decimal when 1–2 digits follow.
            if let re = try? NSRegularExpression(pattern: #"^-?\d+,\d{1,2}$"#),
               re.firstMatch(in: s, options: [], range: NSRange(s.startIndex..., in: s)) != nil {
                s = s.replacingOccurrences(of: ",", with: ".")
            } else if s.filter({ $0 == "," }).count == 1 {
                s = s.replacingOccurrences(of: ",", with: ".")
            } else {
                s = s.replacingOccurrences(of: ",", with: "")
            }
        }

        guard let value = Double(s), value.isFinite, value > 0 else { return nil }
        return value
    }
}
