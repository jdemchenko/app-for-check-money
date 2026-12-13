import Foundation

/// Single source of truth for money amount strings across app, widgets, Watch, intents,
/// notifications, and exports.
///
/// - **UI** (`format` / `uiSymbol`): on iPhone / Home Screen widgets, BYN uses the bundled
///   U+E000 glyph — always render with `BynText` / `BynCurrencySymbol.attributed`.
/// - **watchOS**: BYN always uses plain `"Br"`. Custom `CheckMoneyBYN.ttf` + attributed
///   `Font.custom` runs are unreliable on Watch and previously produced `.notdef` tofu (□?),
///   including voice confirm rows that rendered amounts with plain `Text`. Same class of
///   failure as Lock Screen accessories.
/// - **System-safe** (`plainFormat` / `plainSymbol`): BYN → `"Br"` for Lock Screen accessories,
///   notifications, Siri dialogs, CSV, VoiceOver labels, and any surface that cannot load
///   CheckMoneyBYN.ttf (avoids tofu / `.notdef`).
///
/// Other currencies (₽ $ € £) are standard Unicode and render with system fonts on Watch.
enum CurrencyAmountFormat {
    /// ISO-like codes we support (`BYN`, `RUB`, …). Case-insensitive.
    static func normalizeCode(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// Whether this process should emit the BYN PUA graphic sign.
    /// `false` on watchOS — use `"Br"` everywhere (app + complications).
    static var prefersGraphicBynSymbol: Bool {
        #if os(watchOS)
        return false
        #else
        return true
        #endif
    }

    private static var bynUISymbol: String {
        prefersGraphicBynSymbol ? BynCurrencySymbol.character : BynCurrencySymbol.plainText
    }

    /// Compact UI symbol. BYN is U+E000 on iPhone (requires `BynText`); `"Br"` on watchOS.
    static func uiSymbol(code: String) -> String {
        switch normalizeCode(code) {
        case "BYN": return bynUISymbol
        case "RUB": return "₽"
        case "USD": return "$"
        case "EUR": return "€"
        case "GBP": return "£"
        case "PLN": return "zł"
        case "UAH": return "₴"
        case "CNY": return "¥"
        case "TRY": return "₺"
        case "KZT": return "₸"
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

    /// On-screen amount (BYN → U+E000 on iPhone, `"Br"` on watchOS). Pair iPhone with `BynText`.
    static func format(_ value: Double, code: String) -> String {
        let number = formattedNumber(value)
        switch normalizeCode(code) {
        case "BYN": return "\(number) \(bynUISymbol)"
        case "RUB": return "\(number) ₽"
        case "USD": return "$\(number)"
        case "EUR": return "\(number) €"
        case "GBP": return "£\(number)"
        case "PLN": return "\(number) zł"
        case "UAH": return "\(number) ₴"
        case "CNY": return "¥\(number)"
        case "TRY": return "\(number) ₺"
        case "KZT": return "\(number) ₸"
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
        case "PLN": return "\(number) zł"
        case "UAH": return "\(number) ₴"
        case "CNY": return "¥\(number)"
        case "TRY": return "\(number) ₺"
        case "KZT": return "\(number) ₸"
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

    /// Prefer the in-app language (`settings.language`) over the system locale so
    /// number grouping/decimals follow Profile → Language (ru / be / en).
    static var appLocale: Locale {
        switch UserDefaults.standard.string(forKey: "settings.language") {
        case "ru": return Locale(identifier: "ru_BY")
        case "be": return Locale(identifier: "be_BY")
        case "en": return Locale(identifier: "en_GB")
        default: return .autoupdatingCurrent
        }
    }

    static func formattedNumber(_ value: Double) -> String {
        let whole = value.truncatingRemainder(dividingBy: 1) == 0
        return NumberFormatCache.decimal(minimumFractionDigits: whole ? 0 : 2, locale: appLocale)
            .string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// Percent label with the same decimal separator as amounts (ru → comma).
    static func percent(_ share: Double, fractionDigits: Int = 1) -> String {
        let pct = (share * 1000).rounded() / 10
        if pct.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(pct))%"
        }
        let formatter = NumberFormatCache.percentDecimal(
            fractionDigits: fractionDigits,
            locale: appLocale
        )
        let number = formatter.string(from: NSNumber(value: pct)) ?? String(format: "%.\(fractionDigits)f", pct)
        return number + "%"
    }

    #if DEBUG
    /// Asserts plain / picker helpers never emit U+E000 (tofu risk outside `BynText`).
    static func runDebugSelfTest() {
        let codes = ["BYN", "RUB", "USD", "EUR", "GBP", "PLN", "UAH", "CNY", "TRY", "KZT"]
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
        #if os(watchOS)
        precondition(uiSymbol(code: "BYN") == BynCurrencySymbol.plainText)
        precondition(format(12, code: "BYN").contains(BynCurrencySymbol.plainText))
        precondition(!format(12, code: "BYN").contains(BynCurrencySymbol.character))
        #else
        precondition(uiSymbol(code: "BYN") == BynCurrencySymbol.character)
        #endif
        precondition(plainSymbol(code: "BYN") == BynCurrencySymbol.plainText)
        precondition(systemSafeSymbol(BynCurrencySymbol.character) == BynCurrencySymbol.plainText)
        precondition(plainifying("12 \(BynCurrencySymbol.character)") == "12 \(BynCurrencySymbol.plainText)")
    }
    #endif
}

/// `NumberFormatter` is costly to build and amounts are formatted many times per frame of
/// Home / History; formatters are reused per locale. `string(from:)` is thread-safe once
/// configuration is done, and configuration only happens under the lock.
enum NumberFormatCache {
    private static let lock = NSLock()
    private static var localeId = ""
    private static var decimals: [Int: NumberFormatter] = [:]
    private static var percentDecimals: [Int: NumberFormatter] = [:]

    static func decimal(minimumFractionDigits: Int, locale: Locale) -> NumberFormatter {
        lock.lock()
        defer { lock.unlock() }
        if locale.identifier != localeId {
            localeId = locale.identifier
            decimals.removeAll()
            percentDecimals.removeAll()
        }
        if let cached = decimals[minimumFractionDigits] { return cached }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = minimumFractionDigits
        formatter.maximumFractionDigits = 2
        formatter.locale = locale
        decimals[minimumFractionDigits] = formatter
        return formatter
    }

    static func percentDecimal(fractionDigits: Int, locale: Locale) -> NumberFormatter {
        lock.lock()
        defer { lock.unlock() }
        if locale.identifier != localeId {
            localeId = locale.identifier
            decimals.removeAll()
            percentDecimals.removeAll()
        }
        if let cached = percentDecimals[fractionDigits] { return cached }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = fractionDigits
        formatter.maximumFractionDigits = fractionDigits
        formatter.locale = locale
        percentDecimals[fractionDigits] = formatter
        return formatter
    }
}
