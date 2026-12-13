import Foundation

enum TextNormalizer {
    /// Lowercase, fold Belarusian speech → RU stems, ё→е, strip most punctuation, collapse whitespace.
    static func normalize(_ text: String) -> String {
        // Fold while і/ў are still present («купіў» → «купил», «пяць» → «пять»).
        var s = BelarusianVoiceSupport.foldSpeech(text)
        s = s.replacingOccurrences(of: "ё", with: "е")
        s = s.replacingOccurrences(of: "Ё", with: "е")
        // Leftover Belarusian / Ukrainian lookalikes → Russian stems for shared learning keys.
        s = s.replacingOccurrences(of: "і", with: "и")
        s = s.replacingOccurrences(of: "ў", with: "у")
        s = s.replacingOccurrences(of: "ґ", with: "г")
        // Ukrainian / typographic apostrophes inside words («пʼять» → «пять»), not word breaks.
        s = s.replacingOccurrences(
            of: #"[''`´ʼʹʻʼ’]"#,
            with: "",
            options: .regularExpression
        )
        // Protect decimal commas/dots (`3,5` / `7.40`) before punctuation → space.
        s = s.replacingOccurrences(
            of: #"(\d)[.,](\d{1,2})(?!\d)"#,
            with: "$1XDECX$2",
            options: .regularExpression
        )
        // Keep letters, digits, spaces
        s = s.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) || scalar == " " {
                return Character(scalar)
            }
            // Treat punctuation as space so "АЗС," still yields "азс"
            return " "
        }.reduce(into: "") { $0.append($1) }
        s = s.replacingOccurrences(
            of: #"(\d)xdecx(\d)"#,
            with: "$1.$2",
            options: [.regularExpression, .caseInsensitive]
        )
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Light stem for ru / be / en so «кофейню» / «coffees» share a learning key with «кофе» / «coffee».
    static func stemToken(_ raw: String) -> String {
        let token = normalize(raw)
        guard token.count >= 3 else { return token }

        // English plural / progressive (apply before Cyrillic so Latin tokens stay Latin).
        // Strip «es» only for sibilant/affricate plurals (boxes/watches/classes) —
        // never «coffees»→«coffe» (that broke category learning self-check).
        if token.unicodeScalars.allSatisfy({ $0.isASCII }) {
            if token.count > 5, token.hasSuffix("ing") { return String(token.dropLast(3)) }
            if token.count > 4, token.hasSuffix("ies") { return String(token.dropLast(3)) + "y" }
            if token.count > 4,
               token.hasSuffix("xes") || token.hasSuffix("zes")
                || token.hasSuffix("ches") || token.hasSuffix("shes")
                || token.hasSuffix("sses") {
                return String(token.dropLast(2))
            }
            if token.count > 3, token.hasSuffix("ed") { return String(token.dropLast(2)) }
            if token.count > 3, token.hasSuffix("s"), !token.hasSuffix("ss") {
                return String(token.dropLast())
            }
            return token
        }

        // Cyrillic (ru/be) — longest endings first.
        let endings = [
            "ами", "ями", "ого", "ему", "ому", "ыми", "ими",
            "ах", "ях", "ов", "ев", "ей", "ой", "ая", "яя", "ое", "ее", "ые", "ие",
            "ую", "юю", "ам", "ям", "ом", "ем", "ый", "ий", "ою", "ею",
            "у", "ю", "а", "я", "ы", "и", "е", "о", "ь",
        ]
        // Keep at least 4 chars so «кофе» / «taxi» stay intact as learning keys.
        for ending in endings where token.count - ending.count >= 4 && token.hasSuffix(ending) {
            return String(token.dropLast(ending.count))
        }
        return token
    }

    /// Tokens worth learning as merchant / keyword → category keys.
    /// Skips digits, stopwords, and very short / generic words.
    static func learnableTokens(in text: String, minLength: Int = 4) -> [String] {
        let normalized = normalize(text)
        guard !normalized.isEmpty else { return [] }

        var seen = Set<String>()
        var result: [String] = []
        for raw in normalized.split(separator: " ").map(String.init) {
            guard raw.count >= minLength else { continue }
            guard raw.rangeOfCharacter(from: .decimalDigits) == nil else { continue }
            let stem = stemToken(raw)
            guard stem.count >= minLength else { continue }
            guard !learningStopwords.contains(stem), !learningStopwords.contains(raw) else { continue }
            if seen.insert(stem).inserted {
                result.append(stem)
            }
        }
        return result
    }

    /// Common speech / currency / filler words that must never become learning keys.
    private static let learningStopwords: Set<String> = [
        // RU / BE glue
        "это", "будет", "было", "были", "меня", "мне", "мой", "моя", "мое", "мои",
        "свой", "своя", "свое", "свои", "туда", "сюда", "когда", "потом", "затем",
        "также", "еще", "сегодня", "вчера", "утром", "вечером", "пожалуйста",
        "итого", "около", "примерно", "порядка",
        // Verbs
        "потратил", "потратила", "потрачено", "оплатил", "оплатила", "купил", "купила",
        "заказал", "заказала", "получил", "получила", "закинул", "закинула",
        "пополнил", "пополнила", "добавь", "добавить", "напиши", "тратил", "тратить",
        // Currency / units
        "рубл", "рубль", "рубля", "рублей", "рублях", "рублями", "доллар", "доллара",
        "долларов", "евро", "фунт", "фунта", "фунтов", "бел", "белорусск", "российск",
        "русск", "byn", "rub", "usd", "eur", "gbp", "dollar", "dollars", "buck", "bucks", "ruble", "rubles",
        "pound", "pounds",
        // EN glue
        "this", "that", "with", "from", "have", "been", "were", "please", "about",
        "around", "approximately", "roughly", "spent", "spend", "paid", "pay",
        "bought", "buy", "order", "ordered", "got", "received", "earned", "every",
        "month", "week", "weekly", "monthly",
        // Too generic
        "сумма", "amount", "expense", "income", "расход", "доход", "категор",
        "category", "note", "заметка", "комментарий",
    ]
}
