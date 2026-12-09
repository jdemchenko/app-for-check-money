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
        if text.contains("₽") || lower.contains("rub") || lower.contains("rur")
            || lower.contains("руб") || lower.contains("рф") {
            return "rub"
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
