import WidgetKit
import SwiftUI
import AppIntents

struct CheckMoneyProvider: TimelineProvider {
    func placeholder(in context: Context) -> CheckMoneyEntry {
        CheckMoneyEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (CheckMoneyEntry) -> Void) {
        completion(CheckMoneyEntry(date: .now, snapshot: loadSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CheckMoneyEntry>) -> Void) {
        let entry = CheckMoneyEntry(date: .now, snapshot: loadSnapshot())
        completion(Timeline(entries: [entry], policy: reloadPolicy()))
    }

    func snapshot(in context: Context) async -> CheckMoneyEntry {
        CheckMoneyEntry(date: .now, snapshot: loadSnapshot())
    }

    func timeline(in context: Context) async -> Timeline<CheckMoneyEntry> {
        let entry = CheckMoneyEntry(date: .now, snapshot: loadSnapshot())
        return Timeline(entries: [entry], policy: reloadPolicy())
    }

    private func reloadPolicy(now: Date = .now, calendar: Calendar = .current) -> TimelineReloadPolicy {
        let soon = calendar.date(byAdding: .minute, value: 15, to: now) ?? now
        let startOfTomorrow = calendar.startOfDay(
            for: calendar.date(byAdding: .day, value: 1, to: now) ?? now
        )
        return .after(min(soon, startOfTomorrow))
    }

    private func loadSnapshot() -> SharedWidgetSnapshot {
        var snap = SharedWidgetSnapshotStore.load() ?? .empty
        // Overnight without app open: zero "today" until the next ledger publish.
        if !Calendar.current.isDateInToday(snap.updatedAt) {
            snap.todayExpense = 0
        }
        return snap
    }
}

struct CheckMoneyEntry: TimelineEntry {
    let date: Date
    let snapshot: SharedWidgetSnapshot
}

private extension SharedWidgetSnapshot {
    static var placeholder: SharedWidgetSnapshot {
        .init(
            updatedAt: .now,
            todayExpense: 42,
            totalBalance: 1_250.50,
            monthBalance: 140,
            monthExpense: 180,
            currencySymbol: BynCurrencySymbol.character,
            currencyCode: "BYN",
            budgetEnabled: true,
            budgetAmount: 1000,
            budgetSpent: 420,
            recentDailyExpenses: [12, 28, 8, 45, 22, 35, 42],
            appearanceRaw: "system",
            languageCode: "ru"
        )
    }
}

// MARK: - Home theme (manual Light/Dark from snapshot; System follows environment)

private struct WidgetPalette {
    let canvas: Color
    let primary: Color
    let secondary: Color
    let tertiary: Color
    let accent: Color
    let buttonFill: Color
    let buttonStroke: Color

    static func resolve(appearanceRaw: String, systemScheme: ColorScheme) -> WidgetPalette {
        let dark: Bool = {
            switch appearanceRaw {
            case "light": return false
            case "dark": return true
            default: return systemScheme == .dark
            }
        }()
        // Brand teal #539999 — same as AppTheme.accent / AccentColor / mic.
        let accent = Color(red: 83 / 255, green: 153 / 255, blue: 153 / 255)
        if dark {
            return WidgetPalette(
                canvas: Color(red: 0.11, green: 0.13, blue: 0.14),
                primary: Color(red: 0.93, green: 0.95, blue: 0.94),
                secondary: Color(red: 0.72, green: 0.78, blue: 0.76),
                tertiary: Color(red: 0.52, green: 0.58, blue: 0.56),
                accent: accent,
                buttonFill: Color.white.opacity(0.10),
                buttonStroke: Color.white.opacity(0.14)
            )
        }
        return WidgetPalette(
            canvas: Color(red: 0.96, green: 0.97, blue: 0.96),
            primary: Color(red: 0.14, green: 0.18, blue: 0.17),
            secondary: Color(red: 0.35, green: 0.42, blue: 0.40),
            tertiary: Color(red: 0.52, green: 0.58, blue: 0.56),
            accent: accent,
            buttonFill: Color.white.opacity(0.55),
            buttonStroke: Color.black.opacity(0.06)
        )
    }
}

private enum WidgetCopy {
    /// Preferred UI language: phone in-app language from widget snapshot, else system.
    static var preferredLanguage: String {
        if let code = SharedWidgetSnapshotStore.load()?.languageCode {
            let short = code.lowercased()
            if short.hasPrefix("be") { return "be" }
            if short.hasPrefix("ru") { return "ru" }
            if short.hasPrefix("en") { return "en" }
        }
        let code = Locale.preferredLanguages.first?.lowercased() ?? "en"
        if code.hasPrefix("be") { return "be" }
        if code.hasPrefix("ru") { return "ru" }
        return "en"
    }

    static func appName(_ lang: String) -> String {
        _ = lang
        return "CheckMoney"
    }

    static func balance(_ lang: String) -> String {
        switch lang {
        case "en": return "Balance"
        case "be": return "Баланс"
        default: return "Баланс"
        }
    }

    static func thisMonth(_ lang: String) -> String {
        switch lang {
        case "en": return "This month"
        case "be": return "У гэтым месяцы"
        default: return "В этом месяце"
        }
    }

    /// Primary CTA: Control Center, Lock mic, Home widget button.
    static func voice(_ lang: String) -> String {
        switch lang {
        case "en": return "Record expense"
        case "be": return "Запісаць выдатак"
        default: return "Записать расход"
        }
    }

    static func voiceShort(_ lang: String) -> String {
        switch lang {
        case "en": return "Record"
        case "be": return "Запіс"
        default: return "Запись"
        }
    }

    static func voiceControlDescription(_ lang: String) -> String {
        switch lang {
        case "en": return "Open CheckMoney and start voice expense entry"
        case "be": return "Адкрыць CheckMoney і пачаць галасавы ўвод выдатку"
        default: return "Открыть CheckMoney и начать голосовой ввод расхода"
        }
    }

    static func homeWidgetDescription(_ lang: String) -> String {
        switch lang {
        case "en": return "Balance with Record expense and text actions"
        case "be": return "Баланс з кнопкамі «Запісаць выдатак» і тэкст"
        default: return "Баланс с кнопками «Записать расход» и текст"
        }
    }

    static func lockMicDescription(_ lang: String) -> String {
        switch lang {
        case "en": return "Mic on Lock Screen - unlocks then opens voice entry"
        case "be": return "Мікрафон на экране блакіроўкі - пасля разблакіроўкі галасавы ўвод"
        default: return "Микрофон на экране блокировки - после разблокировки голосовой ввод"
        }
    }

    static func lockBalanceDescription(_ lang: String) -> String {
        switch lang {
        case "en": return "Total balance on Lock Screen"
        case "be": return "Агульны баланс на экране блакіроўкі"
        default: return "Общий баланс на экране блокировки"
        }
    }

    static func text(_ lang: String) -> String {
        switch lang {
        case "en": return "Text"
        case "be": return "Тэкст"
        default: return "Текст"
        }
    }

    static func today(_ lang: String) -> String {
        switch lang {
        case "en": return "Today"
        case "be": return "Сёння"
        default: return "Сегодня"
        }
    }

    static func lastSevenDays(_ lang: String) -> String {
        switch lang {
        case "en": return "7 days"
        case "be": return "7 дзён"
        default: return "7 дней"
        }
    }
}

private enum WidgetFormat {
    static func balanceLabel(symbol: String, value: Double, systemSafe: Bool = false) -> String {
        CurrencyAmountFormat.widgetLabel(
            symbol: symbol,
            value: value,
            spendMinus: false,
            systemSafe: systemSafe
        )
    }

    static func spendLabel(symbol: String, value: Double, systemSafe: Bool = false) -> String {
        CurrencyAmountFormat.widgetLabel(
            symbol: symbol,
            value: value,
            spendMinus: true,
            systemSafe: systemSafe
        )
    }
}

// MARK: - Home Screen views

struct CheckMoneyWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var systemScheme
    var entry: CheckMoneyEntry

    private var palette: WidgetPalette {
        WidgetPalette.resolve(appearanceRaw: entry.snapshot.appearanceRaw, systemScheme: systemScheme)
    }

    private var lang: String { entry.snapshot.languageCode }

    var body: some View {
        Group {
            switch family {
            case .systemLarge:
                largeLayout
            case .systemMedium:
                homeMediumLayout
            case .accessoryCircular:
                accessoryCircular
            case .accessoryRectangular:
                accessoryRectangular
            case .accessoryInline:
                accessoryInline
            default:
                homeSmallLayout
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(for: .widget) {
            switch family {
            case .accessoryCircular, .accessoryRectangular, .accessoryInline:
                Color.clear
            default:
                palette.canvas
            }
        }
    }

    // MARK: Small — title / amount / buttons (no logo)

    private var homeSmallLayout: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(WidgetCopy.balance(lang))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(palette.tertiary)
                .textCase(.uppercase)
                .tracking(0.3)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 2)
            balanceAmount(size: 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            labeledSpend(title: WidgetCopy.today(lang), value: entry.snapshot.todayExpense)
            Spacer(minLength: 2)
            actionRow(showLabels: false)
        }
    }

    // MARK: Medium

    private var homeMediumLayout: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(WidgetCopy.balance(lang))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.tertiary)
                .textCase(.uppercase)
                .tracking(0.4)
                .lineLimit(1)
            Spacer(minLength: 4)
            balanceAmount(size: 32)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 14) {
                labeledSpend(title: WidgetCopy.today(lang), value: entry.snapshot.todayExpense)
                labeledSpend(title: WidgetCopy.thisMonth(lang), value: entry.snapshot.monthExpense)
            }
            Spacer(minLength: 4)
            actionRow(showLabels: true)
        }
    }

    // MARK: Large

    private var largeLayout: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text(WidgetCopy.appName(lang))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.accent.opacity(0.9))

                Text(WidgetCopy.balance(lang))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(palette.tertiary)
                    .textCase(.uppercase)

                BynText(
                    WidgetFormat.balanceLabel(
                        symbol: entry.snapshot.currencySymbol,
                        value: entry.snapshot.totalBalance
                    ),
                    size: 34,
                    weight: .semibold,
                    design: .rounded,
                    monospacedDigit: true
                )
                .foregroundStyle(palette.primary)
                .minimumScaleFactor(0.65)
                .lineLimit(1)
                .privacySensitive()

                VStack(alignment: .leading, spacing: 4) {
                    labeledSpend(title: WidgetCopy.thisMonth(lang), value: entry.snapshot.monthExpense)
                    labeledSpend(title: WidgetCopy.today(lang), value: entry.snapshot.todayExpense)
                }

                actionRow(showLabels: false)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            weekBars
                .frame(width: 118)
        }
    }

    // MARK: Lock Screen accessories (system rendering / accent)

    private var accessoryCircular: some View {
        Button(intent: WidgetOpenVoiceIntent()) {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "mic.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .widgetAccentable()
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(WidgetCopy.voice(lang))
    }

    private var accessoryRectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(WidgetCopy.balance(lang))
                .font(.caption2.weight(.semibold))
                .widgetAccentable()
            // Lock Screen may not load CheckMoneyBYN — use system-safe "Br" for BYN.
            Text(
                WidgetFormat.balanceLabel(
                    symbol: entry.snapshot.currencySymbol,
                    value: entry.snapshot.totalBalance,
                    systemSafe: true
                )
            )
            .font(.headline.weight(.semibold).monospacedDigit())
            .privacySensitive()
            .minimumScaleFactor(0.7)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityLabel(WidgetCopy.balance(lang))
        .accessibilityValue(
            CurrencyAmountFormat.plainFormat(
                entry.snapshot.totalBalance,
                code: entry.snapshot.currencyCode
            )
        )
    }

    private var accessoryInline: some View {
        Text(
            WidgetFormat.balanceLabel(
                symbol: entry.snapshot.currencySymbol,
                value: entry.snapshot.totalBalance,
                systemSafe: true
            )
        )
        .font(.caption.weight(.semibold).monospacedDigit())
        .privacySensitive()
        .accessibilityLabel(WidgetCopy.balance(lang))
        .accessibilityValue(
            CurrencyAmountFormat.plainFormat(
                entry.snapshot.totalBalance,
                code: entry.snapshot.currencyCode
            )
        )
    }

    private func balanceAmount(size: CGFloat) -> some View {
        ViewThatFits(in: .horizontal) {
            BynText(
                WidgetFormat.balanceLabel(
                    symbol: entry.snapshot.currencySymbol,
                    value: entry.snapshot.totalBalance
                ),
                size: size,
                weight: .semibold,
                design: .rounded,
                monospacedDigit: true
            )
            BynText(
                WidgetFormat.balanceLabel(
                    symbol: entry.snapshot.currencySymbol,
                    value: entry.snapshot.totalBalance
                ),
                size: max(16, size - 6),
                weight: .semibold,
                design: .rounded,
                monospacedDigit: true
            )
        }
        .foregroundStyle(palette.primary)
        .contentTransition(.numericText(value: entry.snapshot.totalBalance))
        .minimumScaleFactor(0.55)
        .lineLimit(1)
        .privacySensitive()
        .accessibilityLabel(WidgetCopy.balance(lang))
        .accessibilityValue(
            CurrencyAmountFormat.plainFormat(
                entry.snapshot.totalBalance,
                code: entry.snapshot.currencyCode
            )
        )
    }

    private func actionRow(showLabels: Bool) -> some View {
        HStack(spacing: 8) {
            actionButton(
                intent: WidgetOpenVoiceIntent(),
                systemImage: "mic.fill",
                title: showLabels ? WidgetCopy.voiceShort(lang) : WidgetCopy.voice(lang),
                accessibilityTitle: WidgetCopy.voice(lang),
                accessibilityHint: WidgetCopy.voiceControlDescription(lang),
                showLabel: showLabels
            )
            actionButton(
                intent: WidgetOpenTextIntent(),
                systemImage: "keyboard",
                title: WidgetCopy.text(lang),
                accessibilityTitle: WidgetCopy.text(lang),
                accessibilityHint: WidgetCopy.homeWidgetDescription(lang),
                showLabel: showLabels
            )
            Spacer(minLength: 0)
        }
    }

    private func actionButton<I: AppIntent>(
        intent: I,
        systemImage: String,
        title: String,
        accessibilityTitle: String,
        accessibilityHint: String,
        showLabel: Bool
    ) -> some View {
        Button(intent: intent) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .semibold))
                if showLabel {
                    Text(title)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .foregroundStyle(palette.primary)
            .frame(minWidth: 44, minHeight: 36)
            .padding(.horizontal, showLabel ? 10 : 0)
            .background {
                Capsule(style: .continuous)
                    .fill(palette.buttonFill)
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(palette.buttonStroke, lineWidth: 1)
                    }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityHint(accessibilityHint)
    }

    private func labeledSpend(title: String, value: Double) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(palette.tertiary)
            BynText(
                WidgetFormat.spendLabel(symbol: entry.snapshot.currencySymbol, value: value),
                style: .caption,
                weight: .medium,
                monospacedDigit: true
            )
            .foregroundStyle(palette.secondary)
            .contentTransition(.numericText(value: value))
            .privacySensitive()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(
            CurrencyAmountFormat.plainFormat(value, code: entry.snapshot.currencyCode)
        )
    }

    private var weekBars: some View {
        let days = paddedDays(entry.snapshot.recentDailyExpenses, count: 7)
        let maxValue = max(days.max() ?? 0, 1)
        let weekTotal = days.reduce(0, +)

        return VStack(alignment: .trailing, spacing: 8) {
            Text(WidgetCopy.lastSevenDays(lang))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(palette.secondary)
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, value in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(palette.accent.opacity(index == days.count - 1 ? 0.72 : 0.28))
                        .frame(
                            width: 10,
                            height: max(4, CGFloat(value / maxValue) * 72)
                        )
                }
            }
            .frame(height: 76, alignment: .bottom)
            BynText(
                WidgetFormat.spendLabel(symbol: entry.snapshot.currencySymbol, value: weekTotal),
                style: .caption,
                weight: .semibold,
                monospacedDigit: true
            )
            .foregroundStyle(palette.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
    }

    private func paddedDays(_ values: [Double], count: Int) -> [Double] {
        if values.count >= count {
            return Array(values.suffix(count))
        }
        return Array(repeating: 0, count: count - values.count) + values
    }
}

// MARK: - Widgets

struct CheckMoneyPhoneWidgets: Widget {
    let kind = "CheckMoneyPhoneWidgets"
    private var lang: String { WidgetCopy.preferredLanguage }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CheckMoneyProvider()) { entry in
            CheckMoneyWidgetView(entry: entry)
        }
        .configurationDisplayName("CheckMoney")
        .description(WidgetCopy.homeWidgetDescription(lang))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

/// Lock Screen / StandBy circular mic — opens app into voice mode after unlock.
struct CheckMoneyLockMicWidget: Widget {
    let kind = "CheckMoneyLockMicWidget"
    private var lang: String { WidgetCopy.preferredLanguage }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CheckMoneyProvider()) { entry in
            CheckMoneyWidgetView(entry: entry)
                .widgetAccentable()
        }
        .configurationDisplayName(WidgetCopy.voice(lang))
        .description(WidgetCopy.lockMicDescription(lang))
        .supportedFamilies([.accessoryCircular])
    }
}

/// Lock Screen rectangular / inline total balance (privacySensitive).
struct CheckMoneyLockSpendWidget: Widget {
    let kind = "CheckMoneyLockSpendWidget"
    private var lang: String { WidgetCopy.preferredLanguage }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CheckMoneyProvider()) { entry in
            CheckMoneyWidgetView(entry: entry)
                .widgetAccentable()
        }
        .configurationDisplayName(WidgetCopy.balance(lang))
        .description(WidgetCopy.lockBalanceDescription(lang))
        .supportedFamilies([.accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Control Center (iOS 18+; project deployment is 18.0)
// Also assignable to Action Button via Settings → Action Button → Controls.

struct CheckMoneyVoiceControl: ControlWidget {
    static let kind = "com.jdemchenko.CheckMoney.voiceControl"
    private var lang: String { WidgetCopy.preferredLanguage }

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: WidgetOpenVoiceIntent()) {
                Label(WidgetCopy.voice(lang), systemImage: "mic.fill")
            }
        }
        .displayName(LocalizedStringResource(stringLiteral: WidgetCopy.voice(lang)))
        .description(LocalizedStringResource(stringLiteral: WidgetCopy.voiceControlDescription(lang)))
    }
}

@main
struct CheckMoneyPhoneWidgetsBundle: WidgetBundle {
    init() {
        BynCurrencySymbol.registerFontIfNeeded()
    }

    var body: some Widget {
        CheckMoneyPhoneWidgets()
        CheckMoneyLockMicWidget()
        CheckMoneyLockSpendWidget()
        CheckMoneyVoiceControl()
        BudgetLimitLiveActivity()
    }
}
