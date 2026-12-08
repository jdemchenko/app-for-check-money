import Foundation

/// Single source of truth for money amount strings across app, widgets, Watch, intents,
/// notifications, and exports.
///
/// - **UI** (`format` / `uiSymbol`): BYN uses the bundled U+E000 glyph — always render with
///   `BynText` / `BynCurrencySymbol.attributed`.
/// - **System-safe** (`plainFormat` / `plainSymbol`): BYN → `"Br"` for Lock Screen accessories,
///   notifications, Siri dialogs, CSV, VoiceOver labels, and any surface that cannot load
///   CheckMoneyBYN.ttf (avoids tofu / `.notdef`).
enum CurrencyAmountFormat {
    /// ISO-like codes we support (`BYN`, `RUB`, …). Case-insensitive.
    static func normalizeCode(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// Compact UI symbol. BYN is U+E000 (requires `BynText`).
    static func uiSymbol(code: String) -> String {
        switch normalizeCode(code) {
        case "BYN": return BynCurrencySymbol.character
        case "RUB": return "₽"
        case "USD": return "$"
        case "EUR": return "€"
        case "GBP": return "£"
        default: return normalizeCode(code)
        }
    }

    /// Plain / system-font-safe symbol. BYN never emits PUA.
    static func plainSymbol(code: String) -> String {
        switch normalizeCode(code) {
        case "BYN": return BynCurrencySymbol.plainText
        default: return uiSymbol(code: code)
        }
    }

    /// If `symbol` is the BYN PUA glyph, replace with `"Br"` for system-safe surfaces.
    static func systemSafeSymbol(_ symbol: String) -> String {
        symbol == BynCurrencySymbol.character ? BynCurrencySymbol.plainText : symbol
    }

    /// Replace every U+E000 in `string` with `"Br"` (accessibility, dialogs, exports).
    static func plainifying(_ string: String) -> String {
        string.replacingOccurrences(of: BynCurrencySymbol.character, with: BynCurrencySymbol.plainText)
    }

    /// On-screen amount (BYN → U+E000). Pair with `BynText`.
    static func format(_ value: Double, code: String) -> String {
        let number = formattedNumber(value)
        switch normalizeCode(code) {
        case "BYN": return "\(number) \(BynCurrencySymbol.character)"
        case "RUB": return "\(number) ₽"
        case "USD": return "$\(number)"
        case "EUR": return "\(number) €"
        case "GBP": return "£\(number)"
        default: return "\(number) \(normalizeCode(code))"
        }
    }

    /// Notifications / Siri / CSV / Lock Screen accessories / VoiceOver.
    static func plainFormat(_ value: Double, code: String) -> String {
        let number = formattedNumber(value)
        switch normalizeCode(code) {
        case "BYN": return "\(number) \(BynCurrencySymbol.plainText)"
        case "RUB": return "\(number) ₽"
        case "USD": return "$\(number)"
        case "EUR": return "\(number) €"
        case "GBP": return "£\(number)"
        default: return "\(number) \(normalizeCode(code))"
        }
    }

    /// Widget label: optional spend minus, optional system-safe BYN.
    static func widgetLabel(
        symbol: String,
        value: Double,
        spendMinus: Bool = false,
        systemSafe: Bool = false
    ) -> String {
        let sym = systemSafe ? systemSafeSymbol(symbol) : symbol
        let number = formattedNumber(value < 0 ? abs(value) : value)
        let minusPrefix: String = {
            if spendMinus { return "−" }
            if value < 0 { return "−" }
            return ""
        }()
        return "\(minusPrefix)\(sym) \(number)"
    }

    /// Native Picker / Menu / segmented label (`Br · BYN`) — never PUA.
    static func pickerLabel(code: String) -> String {
        "\(plainSymbol(code: code)) · \(normalizeCode(code))"
    }

    static func formattedNumber(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = value.truncatingRemainder(dividingBy: 1) == 0 ? 0 : 2
        formatter.maximumFractionDigits = 2
        formatter.locale = Locale.current
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    #if DEBUG
    /// Asserts plain / picker helpers never emit U+E000 (tofu risk outside `BynText`).
    static func runDebugSelfTest() {
        let codes = ["BYN", "RUB", "USD", "EUR", "GBP"]
        for code in codes {
            let plain = plainSymbol(code: code)
            precondition(
                !plain.contains(BynCurrencySymbol.character),
                "plainSymbol(\(code)) must not contain U+E000"
            )
            let amount = plainFormat(12.5, code: code)
            precondition(
                !amount.contains(BynCurrencySymbol.character),
                "plainFormat(\(code)) must not contain U+E000"
            )
            let picker = pickerLabel(code: code)
            precondition(
                !picker.contains(BynCurrencySymbol.character),
                "pickerLabel(\(code)) must not contain U+E000"
            )
            precondition(
                !systemSafeSymbol(uiSymbol(code: code)).contains(BynCurrencySymbol.character),
                "systemSafeSymbol(\(code)) must not contain U+E000"
            )
        }
        precondition(uiSymbol(code: "BYN") == BynCurrencySymbol.character)
        precondition(plainSymbol(code: "BYN") == BynCurrencySymbol.plainText)
        precondition(systemSafeSymbol(BynCurrencySymbol.character) == BynCurrencySymbol.plainText)
        precondition(plainifying("12 \(BynCurrencySymbol.character)") == "12 \(BynCurrencySymbol.plainText)")
    }
    #endif
}
