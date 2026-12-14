import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Shared entry

struct WatchGlanceEntry: TimelineEntry {
    let date: Date
    let todayExpense: Double
    let todayExpenseBudget: Double
    let balance: Double
    let currency: SharedCurrencyCode
    let budgetEnabled: Bool
    let budgetAmount: Double
    let budgetSpent: Double
    let budgetCurrency: SharedCurrencyCode
    let isSeeded: Bool

    var dailyRemaining: Double? {
        WatchDailyLimit.remainingToday(
            budgetEnabled: budgetEnabled,
            budgetAmount: budgetAmount,
            todayExpense: todayExpenseBudget
        )
    }

    var dailyAllotment: Double {
        WatchDailyLimit.dailyAllotment(budgetAmount: budgetAmount)
    }

    var todayProgress: Double {
        WatchDailyLimit.todayProgress(
            budgetEnabled: budgetEnabled,
            budgetAmount: budgetAmount,
            todayExpense: todayExpenseBudget
        )
    }

    static func fromGlance(_ glance: SharedWatchGlanceSnapshot) -> WatchGlanceEntry {
        let adjusted = glance.dayAdjusted()
        return WatchGlanceEntry(
            date: .now,
            todayExpense: adjusted.todayExpense,
            todayExpenseBudget: adjusted.todayExpenseBudget,
            balance: adjusted.balance,
            currency: adjusted.displayCurrency,
            budgetEnabled: adjusted.budgetEnabled,
            budgetAmount: adjusted.budgetAmount,
            budgetSpent: adjusted.budgetSpent,
            budgetCurrency: adjusted.budgetCurrency,
            isSeeded: adjusted.isSeeded
        )
    }

    static var placeholder: WatchGlanceEntry {
        WatchGlanceEntry(
            date: .now,
            todayExpense: 42,
            todayExpenseBudget: 42,
            balance: 180,
            currency: .byn,
            budgetEnabled: true,
            budgetAmount: 930,
            budgetSpent: 210,
            budgetCurrency: .byn,
            isSeeded: true
        )
    }

    static var emptyUnseeded: WatchGlanceEntry {
        WatchGlanceEntry(
            date: .now,
            todayExpense: 0,
            todayExpenseBudget: 0,
            balance: 0,
            currency: .byn,
            budgetEnabled: false,
            budgetAmount: 0,
            budgetSpent: 0,
            budgetCurrency: .byn,
            isSeeded: false
        )
    }
}

enum WatchWidgetCopy {
    static func today(_ code: String) -> String {
        if code.hasPrefix("en") { return "Today" }
        if code.hasPrefix("be") { return "Сёння" }
        return "Сегодня"
    }

    static func remaining(_ code: String) -> String {
        if code.hasPrefix("en") { return "Left today" }
        if code.hasPrefix("be") { return "Рэшта" }
        return "Остаток"
    }

    static func remainingDay(_ code: String) -> String {
        if code.hasPrefix("en") { return "Day left" }
        if code.hasPrefix("be") { return "Рэшта дня" }
        return "Остаток дня"
    }

    static func spent(_ code: String) -> String {
        if code.hasPrefix("en") { return "Spent" }
        if code.hasPrefix("be") { return "Патрачана" }
        return "Потрачено"
    }

    static func dictate(_ code: String) -> String {
        if code.hasPrefix("en") { return "Dictate" }
        if code.hasPrefix("be") { return "Дыктоўка" }
        return "Диктовка"
    }

    static func limitOff(_ code: String) -> String {
        if code.hasPrefix("en") { return "No limit" }
        if code.hasPrefix("be") { return "Без ліміту" }
        return "Без лимита"
    }

    static func waitingPhone(_ code: String) -> String {
        if code.hasPrefix("en") { return "Open iPhone" }
        if code.hasPrefix("be") { return "Адкрыйце iPhone" }
        return "Откройте iPhone"
    }

    static var lang: String {
        if let glance = SharedWatchGlanceStore.load(), !glance.languageCode.isEmpty {
            return glance.languageCode
        }
        if let synced = UserDefaults.standard.string(forKey: "watch.ui.languageCode"),
           !synced.isEmpty {
            return synced
        }
        if let code = LocalSyncStore.readSnapshot()?.languageCode, !code.isEmpty {
            return code
        }
        return Locale.current.language.languageCode?.identifier ?? "ru"
    }
}

private enum WatchWidgetFormat {
    static func shortAmount(_ value: Double) -> String {
        let absValue = abs(value)
        if absValue >= 1000 {
            return String(format: "%.1fk", value / 1000)
        }
        if value == floor(value) {
            return String(Int(value))
        }
        return String(format: "%.0f", value)
    }
}

private enum WatchWidgetTimeline {
    static func policy(from now: Date = .now, calendar: Calendar = .current) -> TimelineReloadPolicy {
        let soon = calendar.date(byAdding: .minute, value: 15, to: now) ?? now
        let startOfTomorrow = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        let next = min(soon, startOfTomorrow)
        return .after(next)
    }
}

private struct WatchGlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchGlanceEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping (WatchGlanceEntry) -> Void) {
        completion(makeEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchGlanceEntry>) -> Void) {
        let entry = makeEntry()
        completion(Timeline(entries: [entry], policy: WatchWidgetTimeline.policy()))
    }

    func snapshot(in context: Context) async -> WatchGlanceEntry { makeEntry() }

    func timeline(in context: Context) async -> Timeline<WatchGlanceEntry> {
        let entry = makeEntry()
        return Timeline(entries: [entry], policy: WatchWidgetTimeline.policy())
    }

    private func makeEntry() -> WatchGlanceEntry {
        if let glance = SharedWatchGlanceStore.load() {
            return WatchGlanceEntry.fromGlance(glance)
        }
        if let snap = LocalSyncStore.readSnapshot() {
            return WatchGlanceEntry.fromGlance(SharedWatchGlanceSnapshot(from: snap, seeded: true))
        }
        return .emptyUnseeded
    }
}

/// Lightweight ring — no glow / gradients (accessory monochrome / vibrant).
private struct WatchAccessoryRing: View {
    let progress: Double
    var lineWidth: CGFloat = 3.5

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.14), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(min(1, max(0, progress))))
                .stroke(Color.primary.opacity(0.85), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
        }
    }
}

private struct WatchWaveMarks: View {
    private let heights: [CGFloat] = [5, 10, 16, 12, 18, 11, 8, 14, 9]

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(Array(heights.enumerated()), id: \.offset) { _, h in
                Capsule()
                    .fill(Color.primary.opacity(0.75))
                    .frame(width: 2, height: h * 0.7)
                    .widgetAccentable()
            }
        }
    }
}

// MARK: - Today spend

struct TodaySpendWidgetView: View {
    var entry: WatchGlanceEntry
    @Environment(\.widgetFamily) private var family

    private var lang: String { WatchWidgetCopy.lang }

    var body: some View {
        if !entry.isSeeded {
            waitingView
        } else {
            switch family {
            case .accessoryInline:
                BynText(
                    "−\(SharedMoneyFormat.currency(entry.todayExpense, code: entry.currency))",
                    style: .body
                )
                .privacySensitive()
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    if entry.budgetEnabled, entry.dailyAllotment > 0 {
                        WatchAccessoryRing(
                            progress: min(1, max(0, entry.todayExpenseBudget / entry.dailyAllotment))
                        )
                        .padding(4)
                    }
                    VStack(spacing: 1) {
                        Text("↓")
                            .font(.caption2.weight(.semibold))
                            .widgetAccentable()
                        Text(WatchWidgetFormat.shortAmount(entry.todayExpense))
                            .font(.caption.weight(.bold).monospacedDigit())
                            .minimumScaleFactor(0.5)
                            .privacySensitive()
                    }
                }
            default:
                VStack(alignment: .leading, spacing: 3) {
                    Text(WatchWidgetCopy.today(lang))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                        .tracking(0.4)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .widgetAccentable()
                    BynText(
                        "−\(SharedMoneyFormat.currency(entry.todayExpense, code: entry.currency))",
                        style: .headline,
                        weight: .bold,
                        monospacedDigit: true
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .privacySensitive()
                    BynText(
                        SharedMoneyFormat.currency(entry.balance, code: entry.currency),
                        style: .caption2
                    )
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .privacySensitive()
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(WatchWidgetCopy.spent(lang))
                .accessibilityValue(
                    CurrencyAmountFormat.plainFormat(entry.todayExpense, code: entry.currency.code)
                )
            }
        }
    }

    private var waitingView: some View {
        Group {
            switch family {
            case .accessoryInline:
                Text(WatchWidgetCopy.waitingPhone(lang))
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "iphone")
                        .font(.system(size: 16, weight: .semibold))
                        .widgetAccentable()
                }
            default:
                VStack(alignment: .leading, spacing: 4) {
                    Text(WatchWidgetCopy.waitingPhone(lang))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
            }
        }
        .accessibilityLabel(WatchWidgetCopy.waitingPhone(lang))
    }
}

struct TodaySpendWidget: Widget {
    let kind = "TodaySpendWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WatchGlanceProvider()) { entry in
            TodaySpendWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(
            LocalizedStringResource("watch.widget.today.name", defaultValue: "Today spend")
        )
        .description(
            LocalizedStringResource(
                "watch.widget.today.description",
                defaultValue: "Today’s expenses from CheckMoney."
            )
        )
        .supportedFamilies([.accessoryCircular, .accessoryInline, .accessoryRectangular])
    }
}

// MARK: - Daily remaining

struct DailyRemainingWidgetView: View {
    var entry: WatchGlanceEntry
    @Environment(\.widgetFamily) private var family

    private var lang: String { WatchWidgetCopy.lang }

    private var amount: Double {
        entry.dailyRemaining ?? entry.balance
    }

    private var amountCurrency: SharedCurrencyCode {
        entry.dailyRemaining != nil ? entry.budgetCurrency : entry.currency
    }

    private var label: String {
        if !entry.isSeeded { return WatchWidgetCopy.waitingPhone(lang) }
        if entry.dailyRemaining != nil {
            return WatchWidgetCopy.remaining(lang)
        }
        return WatchWidgetCopy.limitOff(lang)
    }

    private var dayLabel: String {
        if entry.dailyRemaining != nil {
            return WatchWidgetCopy.remainingDay(lang)
        }
        return label
    }

    var body: some View {
        if !entry.isSeeded {
            Group {
                switch family {
                case .accessoryInline:
                    Text(WatchWidgetCopy.waitingPhone(lang))
                case .accessoryCircular:
                    ZStack {
                        AccessoryWidgetBackground()
                        Image(systemName: "iphone")
                            .font(.system(size: 16, weight: .semibold))
                            .widgetAccentable()
                    }
                default:
                    Text(WatchWidgetCopy.waitingPhone(lang))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
            }
            .accessibilityLabel(WatchWidgetCopy.waitingPhone(lang))
        } else {
            switch family {
            case .accessoryInline:
                BynText(
                    SharedMoneyFormat.currency(amount, code: amountCurrency),
                    style: .body,
                    monospacedDigit: true
                )
                .privacySensitive()
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    WatchAccessoryRing(progress: entry.budgetEnabled ? entry.todayProgress : 0)
                        .padding(4)
                    Text(WatchWidgetFormat.shortAmount(amount))
                        .font(.caption.weight(.bold).monospacedDigit())
                        .minimumScaleFactor(0.5)
                        .privacySensitive()
                }
                .accessibilityLabel(label)
                .accessibilityValue(
                    CurrencyAmountFormat.plainFormat(amount, code: amountCurrency.code)
                )
            default:
                VStack(alignment: .leading, spacing: 3) {
                    Text(dayLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                        .tracking(0.4)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .widgetAccentable()
                    BynText(
                        SharedMoneyFormat.currency(amount, code: amountCurrency),
                        style: .headline,
                        weight: .bold,
                        monospacedDigit: true
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .privacySensitive()
                    ProgressView(value: entry.budgetEnabled ? max(0, 1 - entry.todayProgress) : 0)
                        .tint(.primary)
                    BynText(
                        "−\(SharedMoneyFormat.currency(entry.todayExpense, code: entry.currency))",
                        style: .caption2
                    )
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .privacySensitive()
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(label)
                .accessibilityValue(
                    CurrencyAmountFormat.plainFormat(amount, code: amountCurrency.code)
                )
            }
        }
    }
}

struct DailyRemainingWidget: Widget {
    let kind = "DailyRemainingWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WatchGlanceProvider()) { entry in
            DailyRemainingWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(
            LocalizedStringResource("watch.widget.remaining.name", defaultValue: "Daily remaining")
        )
        .description(
            LocalizedStringResource(
                "watch.widget.remaining.description",
                defaultValue: "Soft daily limit left from the month budget."
            )
        )
        .supportedFamilies([.accessoryCircular, .accessoryInline, .accessoryRectangular])
    }
}

// MARK: - Dictate shortcut

struct DictateComplicationView: View {
    @Environment(\.widgetFamily) private var family
    private var lang: String { WatchWidgetCopy.lang }

    var body: some View {
        Button(intent: WatchOpenDictateIntent()) {
            switch family {
            case .accessoryRectangular:
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(Color.primary.opacity(0.12))
                            .frame(width: 34, height: 34)
                        Image(systemName: "mic.fill")
                            .font(.body.weight(.semibold))
                            .widgetAccentable()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(WatchWidgetCopy.dictate(lang))
                            .font(.headline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        WatchWaveMarks()
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            case .accessoryInline:
                Label(WatchWidgetCopy.dictate(lang), systemImage: "mic.fill")
            default:
                ZStack {
                    AccessoryWidgetBackground()
                    WatchWaveMarks()
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(WatchWidgetCopy.dictate(lang))
    }
}

private struct DictatePlaceholderProvider: TimelineProvider {
    struct Entry: TimelineEntry { let date: Date }
    func placeholder(in context: Context) -> Entry { Entry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(date: .now)], policy: .never))
    }
}

struct DictateComplicationWidget: Widget {
    let kind = "DictateComplicationWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DictatePlaceholderProvider()) { _ in
            DictateComplicationView()
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(
            LocalizedStringResource("watch.widget.dictate.name", defaultValue: "Dictate")
        )
        .description(
            LocalizedStringResource(
                "watch.widget.dictate.description",
                defaultValue: "Start voice expense entry on Apple Watch."
            )
        )
        .supportedFamilies([.accessoryCircular, .accessoryInline, .accessoryRectangular])
    }
}

// MARK: - Bundle

@main
struct CheckMoneyWatchWidgets: WidgetBundle {
    init() {
        BynCurrencySymbol.registerFontIfNeeded()
    }

    var body: some Widget {
        TodaySpendWidget()
        DailyRemainingWidget()
        DictateComplicationWidget()
    }
}
