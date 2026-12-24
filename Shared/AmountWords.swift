import Foundation

/// Parses numeric and spelled Russian/English amounts, including «X рублей Y копеек»
/// and hybrid speech forms like «тыща 200» → 1200.
enum AmountWords {
    private static let ones: [String: Int] = [
        "ноль": 0, "один": 1, "одна": 1, "два": 2, "две": 2, "три": 3, "четыре": 4,
        "пять": 5, "шесть": 6, "семь": 7, "восемь": 8, "девять": 9,
        "десять": 10, "одиннадцать": 11, "двенадцать": 12, "тринадцать": 13,
        "четырнадцать": 14, "пятнадцать": 15, "шестнадцать": 16, "семнадцать": 17,
        "восемнадцать": 18, "девятнадцать": 19,
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
        "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15,
        "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19,
        // PL / DE basic ones (UK «пʼять» → «пять» after apostrophe strip in TextNormalizer)
        "pięć": 5, "piec": 5,
        "fünf": 5, "funf": 5,
    ]

    private static let tens: [String: Int] = [
        "двадцать": 20, "тридцать": 30, "сорок": 40, "пятьдесят": 50,
        "шестьдесят": 60, "семьдесят": 70, "восемьдесят": 80, "девяносто": 90,
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50,
        "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90,
        // PL / DE
        "dziesięć": 10, "dziesiec": 10,
        "zehn": 10,
    ]

    private static let hundreds: [String: Int] = [
        "сто": 100, "двести": 200, "триста": 300, "четыреста": 400,
        "пятьсот": 500, "шестьсот": 600, "семьсот": 700, "восемьсот": 800,
        "девятьсот": 900,
        "hundred": 100,
    ]

    /// «тысяча» and speech shortenings («тыща», «тыс») + accusative «тысячу».
    private static let thousandWords: Set<String> = [
        "тысяча", "тысячи", "тысяч", "тысячу", "тыща", "тыщи", "тыщу", "тыс",
        "thousand", "thousands",
    ]

    /// Fractional «с половиной» / half.
    private static let halfWords: Set<String> = [
        "половиной", "половина", "половины", "половину", "половин",
        "half",
    ]

    /// Tens words that mean “.50” after a single-digit whole (два пятьдесят / two fifty).
    private static let fractionalFifty: Set<String> = [
        "пятьдесят", "fifty",
    ]

    private static let millionWords: Set<String> = [
        "миллион", "миллиона", "миллионов", "million", "millions",
    ]

    /// «полтора» / «полторы» → 1.5 (or ×1000 / ×1_000_000 with a scale word).
    private static let oneAndHalfWords: Set<String> = [
        "полтора", "полторы", "полутора",
    ]

    /// All tokens that can appear inside a spelled amount (for note stripping).
    static var spelledTokens: Set<String> {
        var set = Set(ones.keys)
        set.formUnion(tens.keys)
        set.formUnion(hundreds.keys)
        set.formUnion(thousandWords)
        set.formUnion(halfWords)
        set.formUnion(millionWords)
        set.formUnion(oneAndHalfWords)
        set.formUnion([
            "полтораста",
            "итого", "total",
            "с", "со", "and", "a",
        ])
        return set
    }

    /// Drop clock times so «в 14:30 кофе 5» / «в два часа» / «at 2pm» do not become the amount.
    static func stripClockTimes(from text: String) -> String {
        var working = text
        let patterns = [
            #"(?i)(?:в|во|at)\s+\d{1,2}\s*[:.]\s*\d{2}(?:\s*(?:утра|вечера|дня|ночи|am|pm))?"#,
            #"(?i)(?:в|во|at)\s+\d{1,2}\s+\d{2}(?:\s*(?:утра|вечера|дня|ночи|am|pm))?"#,
            #"(?i)(?:в|во|at)\s+\d{1,2}\s*(?:утра|вечера|дня|ночи|am|pm)"#,
            #"(?i)at\s+\d{1,2}\s*(?:am|pm)"#,
            #"(?i)\d{1,2}\s*(?:am|pm)"#,
            #"(?i)(?:в|во)\s+(?:\d{1,2}|один|одна|два|две|три|четыре|пять|шесть|семь|восемь|девять|десять|одиннадцать|двенадцать)\s+час(?:а|ов)?"#,
            #"(?i)(?:в|во)\s+\d{1,2}\s*(?:утра|вечера)"#,
        ]
        for pattern in patterns {
            working = working.replacingOccurrences(
                of: pattern,
                with: " ",
                options: .regularExpression
            )
        }
        return working
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Best-effort amount from free-form speech/text.
    static func parse(from text: String) -> Double? {
        let normalized = stripClockTimes(from: TextNormalizer.normalize(text))
        guard !normalized.isEmpty else { return nil }

        // «итого 7 рублей 40 копеек» / «7 руб 40 коп» / «50 копеек» / spelled kopecks.
        // Must win before parseSpelled so «сорок» in «семь рублей сорок копеек» is not 40.
        if let withKopeks = parseRublesAndKopeks(normalized) {
            return withKopeks
        }

        // Spelled / hybrid («тыща 200» → 1200, «два пятьдесят» → 2.50) before bare digits.
        if let spelled = parseSpelled(normalized) {
            return spelled
        }

        if let digits = parseDigitAmount(normalized) {
            return digits
        }

        return nil
    }

    /// Removes spelled number words so notes keep only the description.
    static func stripSpelled(from text: String) -> String {
        var working = text
        for token in spelledTokens.sorted(by: { $0.count > $1.count }) {
            let escaped = NSRegularExpression.escapedPattern(for: token)
            let pattern = #"(?i)(?<![0-9A-Za-zА-Яа-яЁё])\#(escaped)(?![0-9A-Za-zА-Яа-яЁё])"#
            working = working.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        return working
    }

    private static func parseRublesAndKopeks(_ text: String) -> Double? {
        let range = NSRange(text.startIndex..., in: text)

        // Bare / trailing kopecks only: «50 копеек», «хлеб 50 копеек» → 0.50
        // Must run before the compound pattern so «50» is not split into 5+0.
        if let bare = try? NSRegularExpression(
            pattern: #"(?<![0-9.,])(\d{1,2})\s*(?:копе(?:ек|йки|йка)|коп\.?|cents?|капеек)"#,
            options: [.caseInsensitive]
        ),
           let match = bare.firstMatch(in: text, options: [], range: range),
           let r1 = Range(match.range(at: 1), in: text) {
            // Reject if a ruble unit sits between another whole amount and these kopecks.
            let prefix = String(text[..<r1.lowerBound])
            let hasRubleUnit = prefix.range(
                of: #"руб(?:л(?:ей|я|ь|и)?)?|rubles?|byn|br"#,
                options: [.regularExpression, .caseInsensitive]
            ) != nil
            if !hasRubleUnit {
                let kop = Double(text[r1]) ?? 0
                if kop > 0 { return (kop / 100 * 100).rounded() / 100 }
            }
        }

        // Whole + kopecks with a required currency unit (never optional — avoids «50 копеек»→5).
        // Always /100 for the kopecks group (including single digit «5 копеек» after rubles).
        let compoundPatterns = [
            #"(\d+)\s*(?:руб(?:л(?:ей|я|ь|и)?)?|rubles?|byn|br)\s+(\d{1,2})\s*(?:копе(?:ек|йки|йка)|коп\.?|cents?|капеек)"#,
            #"итого\s+(\d+)[.,](\d{1,2})"#,
            #"итого\s+(\d+)\s+(\d{1,2})\s*(?:копе(?:ек|йки|йка)|коп\.?)?"#,
        ]
        for pattern in compoundPatterns {
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            guard let match = re.firstMatch(in: text, options: [], range: range),
                  match.numberOfRanges >= 3,
                  let r1 = Range(match.range(at: 1), in: text) else { continue }
            let whole = Double(text[r1]) ?? 0
            var frac = 0.0
            if let r2 = Range(match.range(at: 2), in: text), !text[r2].isEmpty {
                frac = (Double(text[r2]) ?? 0) / 100
            }
            let value = whole + frac
            if value > 0 { return (value * 100).rounded() / 100 }
        }

        // Spelled «семь рублей сорок копеек» / «пятьдесят копеек».
        if let spelled = parseSpelledRublesAndKopeks(text) {
            return spelled
        }
        return nil
    }

    /// Spelled kopecks / rubles+kopecks on already-normalized text.
    private static func parseSpelledRublesAndKopeks(_ text: String) -> Double? {
        let tokens = text
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ")
            .map(String.init)
        guard !tokens.isEmpty else { return nil }

        func spelledValue(in slice: ArraySlice<String>) -> Int? {
            var value = 0
            var chunk = 0
            var saw = false
            for t in slice {
                if thousandWords.contains(t) {
                    let base = chunk == 0 ? 1 : chunk
                    value += base * 1000
                    chunk = 0
                    saw = true
                    continue
                }
                if t == "hundred", chunk > 0, chunk < 100 {
                    chunk *= 100
                    saw = true
                    continue
                }
                if let h = hundreds[t] { chunk += h; saw = true; continue }
                if let ten = tens[t] { chunk += ten; saw = true; continue }
                if let one = ones[t] { chunk += one; saw = true; continue }
                if ["и", "and"].contains(t), saw { continue }
                return nil
            }
            guard saw else { return nil }
            return value + chunk
        }

        let kopIdx = tokens.firstIndex {
            ["копеек", "копейки", "копейка", "коп", "cents", "cent", "капеек"].contains($0)
        }
        guard let kopIdx, kopIdx > 0 else { return nil }

        // Find optional «рублей» before kopecks.
        let rubleWords: Set<String> = [
            "рубль", "рубля", "рублей", "руб", "ruble", "rubles", "byn", "br",
        ]
        if let rubIdx = tokens[..<kopIdx].lastIndex(where: { rubleWords.contains($0) }),
           rubIdx > 0 {
            let whole = spelledValue(in: tokens[0..<rubIdx])
            let frac = spelledValue(in: tokens[(rubIdx + 1)..<kopIdx])
            if let whole, let frac, whole > 0 || frac > 0 {
                let value = Double(whole) + Double(frac) / 100
                if value > 0 { return (value * 100).rounded() / 100 }
            }
        }

        // Bare spelled kopecks: «пятьдесят копеек».
        if let frac = spelledValue(in: tokens[0..<kopIdx]), frac > 0, frac < 100 {
            return (Double(frac) / 100 * 100).rounded() / 100
        }
        return nil
    }

    private static func parseDigitAmount(_ text: String) -> Double? {
        var cleaned = text.replacingOccurrences(
            of: #"(\d)\s+(\d{3})\b"#,
            with: "$1$2",
            options: .regularExpression
        )
        cleaned = cleaned.replacingOccurrences(of: ",", with: ".")
        let patterns = [
            #"(?:итого\s+)?(\d+(?:\.\d{1,2})?)\s*(?:₽|\$|€|£|руб(?:л(?:ей|я|ь|и)?)?|rubles?|rub|р\.?|byn|br|dollars?|bucks?|usd|eur|gbp|доллар(?:ов|а|ы)?|фунт(?:ов|а|ы)?|pounds?|копе(?:ек|йки)?)"#,
            #"(?:₽|\$|€|£|руб(?:л(?:ей|я|ь|и)?)?|rubles?|rub|р\.?|byn|br|dollars?|bucks?|usd|eur|gbp|доллар(?:ов|а|ы)?|фунт(?:ов|а|ы)?|pounds?)\s*(\d+(?:\.\d{1,2})?)"#,
            #"(\d+\.\d{1,2})"#,
            #"(\d{1,7})"#,
        ]
        for pattern in patterns {
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(cleaned.startIndex..., in: cleaned)
            if let match = re.firstMatch(in: cleaned, options: [], range: range),
               match.numberOfRanges >= 2,
               let r = Range(match.range(at: 1), in: cleaned),
               let value = Double(cleaned[r]), value > 0 {
                return (value * 100).rounded() / 100
            }
        }
        return nil
    }

    /// Spelled amounts + hybrid «тыща 200» / «две тысячи 50» / «два пятьдесят» / «с половиной».
    private static func parseSpelled(_ text: String) -> Double? {
        let tokens = text
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ")
            .map(String.init)

        var best: Double?
        var i = 0
        while i < tokens.count {
            var value = 0.0
            var chunk = 0
            var frac = 0.0
            var consumed = 0
            var j = i
            var sawNumber = false
            var sawThousand = false
            /// Last integer added to `chunk` was a single-digit ones word (for «два пятьдесят»).
            var lastWasSmallOnes = false

            while j < tokens.count {
                let t = tokens[j]

                // «с половиной» / «and a half» / bare «half» / «половин*»
                if halfWords.contains(t), sawNumber {
                    frac = 0.5
                    lastWasSmallOnes = false
                    consumed += 1
                    j += 1
                    continue
                }
                if (t == "с" || t == "со"), j + 1 < tokens.count, halfWords.contains(tokens[j + 1]), sawNumber {
                    frac = 0.5
                    lastWasSmallOnes = false
                    consumed += 2
                    j += 2
                    continue
                }
                if t == "and", j + 1 < tokens.count {
                    let n1 = tokens[j + 1]
                    if halfWords.contains(n1), sawNumber {
                        frac = 0.5
                        lastWasSmallOnes = false
                        consumed += 2
                        j += 2
                        continue
                    }
                    if n1 == "a", j + 2 < tokens.count, halfWords.contains(tokens[j + 2]), sawNumber {
                        frac = 0.5
                        lastWasSmallOnes = false
                        consumed += 3
                        j += 3
                        continue
                    }
                }

                if oneAndHalfWords.contains(t) {
                    var scaled = 1.5
                    var extra = 1
                    if j + 1 < tokens.count, thousandWords.contains(tokens[j + 1]) {
                        scaled = 1500
                        extra = 2
                        sawThousand = true
                    } else if j + 1 < tokens.count, millionWords.contains(tokens[j + 1]) {
                        scaled = 1_500_000
                        extra = 2
                    }
                    value += scaled
                    sawNumber = true
                    lastWasSmallOnes = false
                    consumed += extra
                    j += extra
                    continue
                }
                if t == "полтораста" {
                    chunk += 150
                    sawNumber = true
                    lastWasSmallOnes = false
                    consumed += 1
                    j += 1
                    continue
                }

                if millionWords.contains(t) {
                    let base = (value + Double(chunk)) == 0 ? 1.0 : (value + Double(chunk))
                    value = base * 1_000_000
                    chunk = 0
                    sawNumber = true
                    lastWasSmallOnes = false
                    consumed += 1
                    j += 1
                    continue
                }

                if thousandWords.contains(t) {
                    let base = chunk == 0 ? 1 : chunk
                    value += Double(base * 1000)
                    chunk = 0
                    sawNumber = true
                    sawThousand = true
                    lastWasSmallOnes = false
                    consumed += 1
                    j += 1
                    continue
                }

                // Digits after (or inside) a number phrase: «тыща 200», «две тысячи 50»
                if let digit = Int(t), t.unicodeScalars.allSatisfy({ CharacterSet.decimalDigits.contains($0) }) {
                    if sawNumber {
                        chunk += digit
                        lastWasSmallOnes = false
                        consumed += 1
                        j += 1
                        continue
                    }
                    break
                }

                // English «one hundred» → 100 (multiplier), not 1+100.
                if t == "hundred" {
                    if chunk > 0, chunk < 100 {
                        chunk *= 100
                    } else if let h = hundreds[t] {
                        chunk += h
                    }
                    sawNumber = true
                    lastWasSmallOnes = false
                    consumed += 1
                    j += 1
                    continue
                }

                if let h = hundreds[t] {
                    chunk += h
                    sawNumber = true
                    lastWasSmallOnes = false
                    consumed += 1
                    j += 1
                    continue
                }
                if let ten = tens[t] {
                    // «два пятьдесят» / «two fifty» → 2.50 (not 52).
                    if fractionalFifty.contains(t), lastWasSmallOnes, chunk > 0, chunk < 10 {
                        frac = 0.50
                        lastWasSmallOnes = false
                        consumed += 1
                        j += 1
                        continue
                    }
                    chunk += ten
                    sawNumber = true
                    lastWasSmallOnes = false
                    consumed += 1
                    j += 1
                    continue
                }
                if let one = ones[t] {
                    chunk += one
                    sawNumber = true
                    lastWasSmallOnes = one > 0 && one < 10
                    consumed += 1
                    j += 1
                    continue
                }
                if ["и", "and"].contains(t), sawNumber {
                    consumed += 1
                    j += 1
                    continue
                }
                break
            }

            if sawNumber {
                value += Double(chunk) + frac
                if value > 0 {
                    let rounded = (value * 100).rounded() / 100
                    if sawThousand || best == nil || rounded > (best ?? 0) {
                        best = max(best ?? 0, rounded)
                    }
                }
                i += max(consumed, 1)
            } else {
                i += 1
            }
        }
        return best
    }
}
